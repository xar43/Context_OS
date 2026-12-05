import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// Clean immutable HTTP response wrapper used for testability without real network sockets.
class RelayHttpResponse {
  final int statusCode;
  final String body;

  const RelayHttpResponse({required this.statusCode, this.body = ''});
}

typedef RelayHttpTransport = Future<RelayHttpResponse> Function({
  required String method,
  required Uri uri,
  Map<String, String> headers,
  String? body,
});

/// Outcome from zero-signup cloud alert delivery alongside carrier SIM SMS.
class RelayDispatchResult {
  final bool sent;
  final String channel; // 'ntfy', 'webhook', 'none', 'error'
  final String detail;

  const RelayDispatchResult({
    required this.sent,
    required this.channel,
    required this.detail,
  });
}

/// Zero-signup HTTPS alert publisher (ntfy.sh instant Guardian push link + optional webhook).
class GuardianRelayService {
  final RelayHttpTransport? _customTransport;

  const GuardianRelayService({RelayHttpTransport? transport})
    : _customTransport = transport;

  static const Duration _timeout = Duration(seconds: 8);
  static const String _topicAlphabet = 'abcdefghjkmnpqrstuvwxyz23456789';

  /// Generates a hard-to-guess private ntfy.sh channel slug for zero-account live SOS alerts.
  static String generatePrivateTopic([Random? random]) {
    final rng = random ?? Random.secure();
    final suffix = List.generate(
      10,
      (_) => _topicAlphabet[rng.nextInt(_topicAlphabet.length)],
    ).join();
    return 'contextos-$suffix';
  }

  /// Sanitizes user/stored topic strings into a safe lowercase URL path segment.
  static String sanitizeTopic(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '');
  }

  /// Public web/app subscription link that guardians open once to receive 0-tap SOS alerts.
  static String liveChannelUrl(String topic) {
    final clean = sanitizeTopic(topic);
    return clean.isEmpty ? '' : 'https://ntfy.sh/$clean';
  }

  /// Normalizes saved numbers to international digits without '+' (defaults 10-digit local to +91).
  static String formatInternationalDigits(String rawPhone) {
    final trimmed = rawPhone.trim();
    final hasExplicitPlus = trimmed.startsWith('+');
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';

    if (hasExplicitPlus) return digits;
    if (digits.length == 11 && digits.startsWith('0')) {
      return '91${digits.substring(1)}';
    }
    if (digits.length == 10) {
      return '91$digits';
    }
    return digits;
  }

  /// Validates an optional HTTPS/HTTP custom SMS webhook endpoint.
  static Uri? parseValidWebhookUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    final scheme = parsed.scheme.toLowerCase();
    if ((scheme != 'https' && scheme != 'http') || parsed.host.isEmpty) {
      return null;
    }
    return parsed;
  }

  /// Publishes an urgent 0-tap push notification to the Guardian's private ntfy.sh link (and webhook if set).
  Future<RelayDispatchResult> sendAlert({
    required String ntfyTopic,
    required String phone,
    required String message,
    required String reason,
    double? latitude,
    double? longitude,
    String webhookUrl = '',
  }) async {
    final cleanTopic = sanitizeTopic(ntfyTopic);
    final hookUri = parseValidWebhookUri(webhookUrl);

    if (cleanTopic.isEmpty && hookUri == null) {
      return const RelayDispatchResult(
        sent: false,
        channel: 'none',
        detail: 'No live alert channel initialized',
      );
    }

    final mapsUrl = (latitude != null && longitude != null)
        ? 'https://maps.google.com/?q=${latitude.toStringAsFixed(5)},${longitude.toStringAsFixed(5)}'
        : null;

    String? lastError;

    // 1) Zero-signup ntfy.sh JSON push (avoids comma-splitting bug in Actions header with ?q=lat,lon)
    if (cleanTopic.isNotEmpty) {
      try {
        final uri = Uri.https('ntfy.sh', '/');
        final bodyText = phone.isNotEmpty
            ? '$message\nGuardian: $phone'
            : message;
        final mapsActions = mapsUrl == null
            ? null
            : [
                {'action': 'view', 'label': 'Open Google Maps', 'url': mapsUrl},
              ];
        final jsonPayload = <String, Object?>{
          'topic': cleanTopic,
          'title': 'ContextOS SOS Alert',
          'message': bodyText,
          'priority': 5,
          'tags': const ['rotating_light', 'warning'],
          'click': ?mapsUrl,
          'actions': ?mapsActions,
        };

        final res = await _execute(
          method: 'POST',
          uri: uri,
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
          body: jsonEncode(jsonPayload),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          return RelayDispatchResult(
            sent: true,
            channel: 'ntfy',
            detail: 'Live Alert pushed to $cleanTopic',
          );
        }
        debugPrint(
          '[ContextOS-Relay] ntfy HTTP ${res.statusCode}: ${res.body}',
        );
        lastError = 'Live channel HTTP ${res.statusCode}';
      } catch (e) {
        debugPrint('[ContextOS-Relay] ntfy exception: $e');
        lastError = _describeTransportError('Live Alert', e);
      }
    }

    // 2) Optional JSON SMS Webhook fallback if configured
    if (hookUri != null) {
      try {
        final payload = jsonEncode({
          'phone': phone,
          'internationalDigits': formatInternationalDigits(phone),
          'message': message,
          'reason': reason,
          'latitude': latitude,
          'longitude': longitude,
          'mapsUrl': mapsUrl,
          'timestampMs': DateTime.now().millisecondsSinceEpoch,
        });

        final res = await _execute(
          method: 'POST',
          uri: hookUri,
          headers: const {'Content-Type': 'application/json'},
          body: payload,
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          return RelayDispatchResult(
            sent: true,
            channel: 'webhook',
            detail: 'Webhook HTTP ${res.statusCode} accepted',
          );
        }
        lastError = 'Webhook HTTP ${res.statusCode}';
      } catch (e) {
        lastError = _describeTransportError('Webhook relay', e);
      }
    }

    return RelayDispatchResult(
      sent: false,
      channel: 'error',
      detail: lastError ?? 'Live alert delivery failed',
    );
  }

  Future<RelayHttpResponse> _execute({
    required String method,
    required Uri uri,
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final override = _customTransport;
    if (override != null) {
      return override(method: method, uri: uri, headers: headers, body: body);
    }

    // Avoid 2-40ms test stalls while still retrying transient cellular/IPv6 drops once on real sockets
    try {
      return await _executeOnce(
        method: method,
        uri: uri,
        headers: headers,
        body: body,
      );
    } on SocketException {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      return _executeOnce(method: method, uri: uri, headers: headers, body: body);
    } on TimeoutException {
      return _executeOnce(method: method, uri: uri, headers: headers, body: body);
    }
  }

  Future<RelayHttpResponse> _executeOnce({
    required String method,
    required Uri uri,
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final request = await client.openUrl(method, uri).timeout(_timeout);
      headers.forEach(request.headers.set);
      if (body != null) {
        request.add(utf8.encode(body));
      }
      final response = await request.close().timeout(_timeout);
      final responseBody = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      return RelayHttpResponse(
        statusCode: response.statusCode,
        body: responseBody,
      );
    } finally {
      client.close(force: true);
    }
  }

  String _describeTransportError(String prefix, Object err) {
    if (err is TimeoutException) return '$prefix timed out (8s)';
    if (err is SocketException) return '$prefix offline / DNS unreachable';
    return '$prefix error: $err';
  }
}
