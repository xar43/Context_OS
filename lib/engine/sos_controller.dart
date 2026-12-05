import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/foundation.dart';

import '../services/guardian_relay_service.dart';
import '../services/native_context_service.dart';

// Women Safety SOS Shield ke 3 lifecycle phases
enum SosPhase { idle, countdown, activeStealth }

/// Explicit popup status event surfaced right when SOS SIM/Live message dispatch completes.
class SosDispatchPopupEvent {
  final int id;
  final bool delivered;
  final String title;
  final String detail;
  final String combinedStatus;

  const SosDispatchPopupEvent({
    required this.id,
    required this.delivered,
    required this.title,
    required this.detail,
    required this.combinedStatus,
  });
}

// Persistent local SOS incident log entry (GPS coordinates aur dialed helpline ke sath)
class SosIncident {
  final String id;
  final String reason;
  final String helplineNumber;
  final double? latitude;
  final double? longitude;
  final String smsStatus; // 'auto_sent', 'permission_required', 'failed', 'none'
  final int timestampMs;

  const SosIncident({
    required this.id,
    required this.reason,
    required this.helplineNumber,
    this.latitude,
    this.longitude,
    this.smsStatus = 'none',
    required this.timestampMs,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'reason': reason,
    'helplineNumber': helplineNumber,
    'latitude': latitude,
    'longitude': longitude,
    'smsStatus': smsStatus,
    'timestampMs': timestampMs,
  };

  factory SosIncident.fromJson(Map<String, dynamic> json) {
    return SosIncident(
      id: (json['id'] as String?) ?? '',
      reason: (json['reason'] as String?) ?? 'Distress SOS',
      helplineNumber: (json['helplineNumber'] as String?) ?? '1091',
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      smsStatus: (json['smsStatus'] as String?) ?? 'none',
      timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
    );
  }
}

// 5-second haptic false-alarm guard, Stealth Black mode, 1091/112 dialer aur local SOS log manager
class SosController extends ChangeNotifier {
  final NativeContextService _native;
  final GuardianRelayService relay;

  SosController(
    this._native, {
    this.relay = const GuardianRelayService(),
  });

  SosPhase _phase = SosPhase.idle;
  int _secondsRemaining = 5;
  String _helplineNumber =
      '1091'; // Default India Women Helpline (112 par switch ho sakta hai)
  String _activeReason = '';
  Timer? _countdownTimer;
  DateTime? _cooldownUntil;
  // Persistent SOS incident log & Trusted Guardian ke liye lazy SharedPreferencesAsync (test-safe)
  static const String _incidentsKey = 'context_os_sos_incidents_v1';
  static const String _guardianKey = 'context_os_guardian_contact_v1';
  static const String _ntfyTopicPref = 'context_os_guardian_ntfy_topic_v1';
  static const String _webhookUrlPref = 'context_os_guardian_webhook_v1';
  static const String _autoOpenComposerPref =
      'context_os_guardian_auto_composer_v1';
  SharedPreferencesAsync? _prefsCache;
  SharedPreferencesAsync get _prefs => _prefsCache ??= SharedPreferencesAsync();
  final List<SosIncident> _incidents = [];
  String _guardianContact = '';
  String _ntfyTopic = '';
  String _webhookUrl = '';
  bool _autoOpenComposerOnBlock = true;
  bool _smsPermissionGranted = false;
  bool _smsDeniedAttempt = false;
  bool _lastSmsOsBlocked = false;
  String _lastSmsFeedback = '';
  SosDispatchPopupEvent? _activePopup;
  bool _loaded = false;
  double? _lastLat;
  double? _lastLon;

  List<SosIncident> get incidents => List.unmodifiable(_incidents);

  SosPhase get phase => _phase;
  int get secondsRemaining => _secondsRemaining;
  String get helplineNumber => _helplineNumber;
  String get guardianContact => _guardianContact;
  String get ntfyTopic {
    if (_ntfyTopic.isEmpty) {
      _ntfyTopic = GuardianRelayService.generatePrivateTopic();
    }
    return _ntfyTopic;
  }

  String get liveAlertUrl => GuardianRelayService.liveChannelUrl(ntfyTopic);
  String get webhookUrl => _webhookUrl;
  bool get autoOpenComposerOnBlock => _autoOpenComposerOnBlock;
  bool get hasGuardianContact => _guardianContact.isNotEmpty;
  bool get hasCloudRelay =>
      ntfyTopic.isNotEmpty ||
      GuardianRelayService.parseValidWebhookUri(_webhookUrl) != null;
  bool get smsPermissionGranted => _smsPermissionGranted;
  bool get smsDeniedAttempt => _smsDeniedAttempt;
  bool get lastSmsOsBlocked => _lastSmsOsBlocked;
  String get lastSmsFeedback => _lastSmsFeedback;
  SosDispatchPopupEvent? get activePopup => _activePopup;
  String get activeReason => _activeReason;
  bool get isStealthActive => _phase == SosPhase.activeStealth;
  bool get isDistressRunning => _phase != SosPhase.idle;

  void dismissPopup() {
    if (_activePopup == null) return;
    _activePopup = null;
    notifyListeners();
  }

  /// Returns true when SIM SMS or Live Alert delivered automatically without manual taps.
  static bool isAutoDeliveredStatus(String status) {
    return status == 'auto_sent' ||
        status == 'live_alert_sent' ||
        status == 'webhook_sent' ||
        status == 'auto_and_cloud_sent';
  }

  /// Shared compact badge text for incident history logs and stealth overlay.
  static String formatStatusTag(String status) {
    return switch (status) {
      'auto_sent' => 'Auto-SMS Sent',
      'live_alert_sent' => 'Live Alert Sent',
      'webhook_sent' => 'Webhook Sent',
      'auto_and_cloud_sent' => 'SMS + Live Sent',
      'permission_required' => 'SMS Perm Needed',
      'failed' => 'SMS Failed',
      _ when status.startsWith('failed:sec:') =>
        'OS Blocked (${status.substring(11)})',
      _ when status.startsWith('failed:') => status,
      _ => '',
    };
  }

  // Phone number me sirf digits aur optional leading '+' rakhta hai
  static String sanitizePhoneNumber(String input) {
    return input.trim().replaceAll(RegExp(r'[^0-9+]'), '');
  }

  // Trusted family/guardian contact disk par persist karta hai
  Future<void> setGuardianContact(String rawNumber) async {
    await setGuardianConfig(phone: rawNumber);
  }

  /// Persists Guardian phone number, private live topic, and optional webhook URL.
  Future<void> setGuardianConfig({
    required String phone,
    String? ntfyTopic,
    String? webhookUrl,
  }) async {
    final cleanedPhone = sanitizePhoneNumber(phone);
    _guardianContact = cleanedPhone;
    if (ntfyTopic != null) {
      final sanitizedTopic = GuardianRelayService.sanitizeTopic(ntfyTopic);
      _ntfyTopic = sanitizedTopic.isEmpty
          ? GuardianRelayService.generatePrivateTopic()
          : sanitizedTopic;
    } else if (_ntfyTopic.isEmpty) {
      _ntfyTopic = GuardianRelayService.generatePrivateTopic();
    }
    if (webhookUrl != null) {
      _webhookUrl = webhookUrl.trim();
    }
    notifyListeners();
    try {
      await Future.wait([
        _prefs.setString(_guardianKey, _guardianContact),
        _prefs.setString(_ntfyTopicPref, _ntfyTopic),
        if (webhookUrl != null) _prefs.setString(_webhookUrlPref, _webhookUrl),
      ]);
    } catch (_) {
      // Test ya storage error par UI safe rehta hai
    }
  }

  /// Controls whether OS-blocked SMS automatically opens pre-filled Google Messages on SOS.
  Future<void> setAutoOpenComposerOnBlock(bool enabled) async {
    if (_autoOpenComposerOnBlock == enabled) return;
    _autoOpenComposerOnBlock = enabled;
    notifyListeners();
    try {
      await _prefs.setBool(_autoOpenComposerPref, enabled);
    } catch (_) {
      // Test ya storage error par UI safe rehta hai
    }
  }

  Future<bool> requestSmsPermission() async {
    final status = await _native.requestSmsPermission();
    _smsPermissionGranted = status.sms;
    _smsDeniedAttempt = !status.sms;
    if (status.sms) {
      _lastSmsFeedback = 'Auto-SMS permission granted.';
    }
    notifyListeners();
    return _smsPermissionGranted;
  }

  Future<void> refreshPermissions() async {
    final status = await _native.getPermissionStatus();
    if (_smsPermissionGranted != status.sms) {
      _smsPermissionGranted = status.sms;
      if (status.sms) {
        _smsDeniedAttempt = false;
        _lastSmsFeedback = 'Auto-SMS enabled.';
      }
      notifyListeners();
    }
  }

  Future<bool> openAppSettings() => _native.openAppSettings();

  /// Opens SMS composer pre-filled with a 1-time Guardian invite to the live ntfy.sh link.
  Future<bool> sendGuardianInviteSms() {
    if (_guardianContact.isEmpty) return Future.value(false);
    final invite =
        'ContextOS Guardian Invite: Open this link once and tap Subscribe/Allow Notifications to receive my 0-tap SOS alerts + GPS location: $liveAlertUrl';
    return _native.openSmsComposer(number: _guardianContact, message: invite);
  }

  // Bina SOS countdown/dialer chalaye direct live Auto-Alert test karta hai (SIM SMS + ntfy Live Link)
  Future<String> sendTestSms() async {
    await refreshPermissions();
    if (_guardianContact.isEmpty) {
      _lastSmsFeedback = 'Save a guardian number first.';
      notifyListeners();
      return 'no_contact';
    }
    final outcome = await _dispatchToGuardian(reason: 'ContextOS Test Alert');
    _lastSmsFeedback = outcome.feedback;
    _activePopup = outcome.popup;
    notifyListeners();
    return outcome.combinedStatus;
  }

  // Runs native SIM SMS and ntfy Live Alert in parallel so emergencies deliver within ~1s
  Future<({String combinedStatus, String feedback, SosDispatchPopupEvent popup})>
      _dispatchToGuardian({required String reason}) async {
    final message = buildSosMessage(reason: reason);
    final simFuture = _guardianContact.isNotEmpty
        ? _native.sendGuardianSms(number: _guardianContact, message: message)
        : Future.value('none');
    final relayFuture = relay.sendAlert(
      ntfyTopic: ntfyTopic,
      phone: _guardianContact,
      message: message,
      reason: reason,
      latitude: _lastLat,
      longitude: _lastLon,
      webhookUrl: _webhookUrl,
    );

    final simStatus = await simFuture;
    final relayResult = await relayFuture;

    _lastSmsOsBlocked = simStatus.startsWith('failed:sec:');
    final simOk = simStatus == 'auto_sent';
    final cloudOk = relayResult.sent;

    final combinedStatus = switch ((simOk, cloudOk)) {
      (true, true) => 'auto_and_cloud_sent',
      (true, false) => 'auto_sent',
      (false, true) =>
        relayResult.channel == 'webhook' ? 'webhook_sent' : 'live_alert_sent',
      (false, false) => simStatus,
    };

    final simNote = simStatus == 'none'
        ? 'no SIM target'
        : _describeSimFailure(simStatus);
    final feedback = switch ((simOk, cloudOk)) {
      (true, true) =>
        'Delivered via SIM SMS + ${relayResult.detail} to $_guardianContact.',
      (true, false) =>
        'Auto-SMS dispatched via carrier to $_guardianContact.',
      (false, true) => '${relayResult.detail} (SIM note: $simNote).',
      (false, false) =>
        relayResult.channel == 'error'
            ? '$simNote · ${relayResult.detail}'
            : simNote,
    };

    final (popupTitle, popupDetail) = switch ((simOk, cloudOk)) {
      (true, true) => (
        'SOS Message Sent',
        'Carrier SIM SMS to $_guardianContact & 0-tap Live Alert ($liveAlertUrl) both delivered.',
      ),
      (true, false) => (
        'SOS SMS Sent',
        'Direct SIM SMS sent automatically to $_guardianContact with GPS location.',
      ),
      (false, true) => (
        'SOS Live Alert Sent',
        '0-tap alert with GPS delivered to $liveAlertUrl.\n\nSIM note: $simNote.',
      ),
      (false, false) => (
        'Auto-Send Blocked / Offline',
        feedback,
      ),
    };

    final popup = SosDispatchPopupEvent(
      id: DateTime.now().millisecondsSinceEpoch,
      delivered: simOk || cloudOk,
      title: popupTitle,
      detail: popupDetail,
      combinedStatus: combinedStatus,
    );

    debugPrint(
      '[ContextOS-SOS] status=$combinedStatus sim=$simStatus relay=${relayResult.channel} detail=${relayResult.detail}',
    );

    return (
      combinedStatus: combinedStatus,
      feedback: feedback,
      popup: popup,
    );
  }

  String _describeSimFailure(String status) {
    return switch (status) {
      'auto_sent' => 'SIM SMS dispatched',
      'permission_required' =>
        'SMS permission missing — open App Settings > Allow SMS',
      'failed:no_default_sim' =>
        'No Default SMS SIM selected — Settings > SIMs',
      'failed:no_service' => 'Cellular radio has no service',
      'failed:radio_off' => 'Cellular radio off / Airplane mode active',
      'unavailable' => 'SIM SMS service unavailable on this device',
      _ when status.startsWith('failed:sec:') =>
        'OS Security block (${status.substring(11)})',
      _ => 'Carrier rejected SMS ($status)',
    };
  }

  // Keeps SMS pure GSM-7 ASCII (no UCS-2 superscripts like '²' that shrink limit to 70 chars & hit getGroupIdLevel1)
  static String _toGsmAscii(String input) {
    final normalized = input
        .replaceAll('²', '2')
        .replaceAll('—', '-')
        .replaceAll('·', '-');
    return normalized.replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();
  }

  // Google Maps live link ke sath clear emergency SMS text banata hai
  String buildSosMessage({String? reason, double? lat, double? lon}) {
    final trigger = _toGsmAscii(reason ?? _activeReason);
    final resolvedReason = trigger.isEmpty ? 'Emergency SOS' : trigger;
    final resolvedLat = lat ?? _lastLat;
    final resolvedLon = lon ?? _lastLon;
    final locationPart = (resolvedLat != null && resolvedLon != null)
        ? 'https://maps.google.com/?q=${resolvedLat.toStringAsFixed(5)},${resolvedLon.toStringAsFixed(5)}'
        : 'GPS unavailable';
    final prefix = 'SOS ALERT! ';
    final suffix = '. Location: $locationPart';
    final maxReasonLen = (155 - prefix.length - suffix.length).clamp(20, 90);
    final clippedReason = resolvedReason.length > maxReasonLen
        ? resolvedReason.substring(0, maxReasonLen).trimRight()
        : resolvedReason;
    return '$prefix$clippedReason$suffix';
  }

  // User Women Helpline ('1091') ya National Emergency ('112') choose kar sakta hai
  void setHelplineNumber(String number) {
    if (_helplineNumber == number) return;
    _helplineNumber = number;
    notifyListeners();
  }

  // 5-second haptic cancel countdown start karta hai (auto trigger par 12s cooldown guard ke sath)
  void startCountdown({required String reason, bool isManual = false}) {
    if (_phase != SosPhase.idle) return;

    // Agar user ne abhi-abhi Cancel dabaya tha toh auto sensor trigger ko 12s cooldown par roko
    final now = DateTime.now();
    if (!isManual && _cooldownUntil != null && now.isBefore(_cooldownUntil!)) {
      return;
    }

    _phase = SosPhase.countdown;
    _secondsRemaining = 5;
    _activeReason = reason;
    notifyListeners();

    // Pehla strong SOS haptic pulse turant bajao taaki user/attacker ko bina screen dekhe feel ho
    _native.triggerHaptic('sos');

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_phase != SosPhase.countdown) {
        timer.cancel();
        return;
      }

      if (_secondsRemaining <= 1) {
        timer.cancel();
        _secondsRemaining = 0;
        _activateDistress();
      } else {
        _secondsRemaining--;
        _native.triggerHaptic('tick');
        notifyListeners();
      }
    });
  }

  // False alarm par 5s countdown roko aur 12s cooldown lagao taaki auto-trigger dubara na khule
  void cancelCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _phase = SosPhase.idle;
    _secondsRemaining = 5;
    _cooldownUntil = DateTime.now().add(const Duration(seconds: 12));
    notifyListeners();
  }

  // Live stream se latest GPS coordinates sync rakhta hai taaki SOS log me exact location save ho
  void updateLatestCoordinates(double? latitude, double? longitude) {
    if (latitude != null && longitude != null) {
      _lastLat = latitude;
      _lastLon = longitude;
    }
  }

  // App startup par saved SOS incident logs, Guardian number, relay keys aur SMS status load karta hai
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await _prefs.getString(_incidentsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _incidents
          ..clear()
          ..addAll(
            decoded.whereType<Map<String, dynamic>>().map(SosIncident.fromJson),
          );
      }
      _guardianContact = (await _prefs.getString(_guardianKey)) ?? '';
      final savedTopic = GuardianRelayService.sanitizeTopic(
        (await _prefs.getString(_ntfyTopicPref)) ?? '',
      );
      if (savedTopic.isNotEmpty) {
        _ntfyTopic = savedTopic;
      } else {
        _ntfyTopic = GuardianRelayService.generatePrivateTopic();
        await _prefs.setString(_ntfyTopicPref, _ntfyTopic);
      }
      _webhookUrl = (await _prefs.getString(_webhookUrlPref)) ?? '';
      _autoOpenComposerOnBlock =
          (await _prefs.getBool(_autoOpenComposerPref)) ?? true;
      _smsPermissionGranted = (await _native.getPermissionStatus()).sms;
      notifyListeners();
    } catch (_) {
      // Storage error par bhi safety controller crash nahi hota
    }
  }

  // Countdown 0 hone par Stealth Black ON, parallel SIM + ntfy Live Alert dispatch, aur message fallback
  Future<void> _activateDistress() async {
    _phase = SosPhase.activeStealth;
    notifyListeners();

    _native.triggerHaptic('sos');

    final resolvedReason = _activeReason.isEmpty
        ? 'Distress SOS Activated'
        : _activeReason;
    final outcome = await _dispatchToGuardian(reason: resolvedReason);
    final smsStatus = outcome.combinedStatus;
    _lastSmsFeedback = outcome.feedback;
    _activePopup = outcome.popup;

    final incident = SosIncident(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      reason: resolvedReason,
      helplineNumber: _guardianContact.isNotEmpty
          ? _guardianContact
          : _helplineNumber,
      latitude: _lastLat,
      longitude: _lastLon,
      smsStatus: smsStatus,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );

    _incidents.insert(0, incident);
    if (_incidents.length > 20) {
      _incidents.removeLast();
    }
    notifyListeners();

    await _persistIncidents();
    // Call dialer auto-launch hata diya: agar auto-message fail ho aur fallback enabled ho toh pre-filled SMS kholo
    if (!isAutoDeliveredStatus(smsStatus) &&
        _autoOpenComposerOnBlock &&
        _guardianContact.isNotEmpty) {
      await openFallbackSms();
    }
  }

  Future<bool> openHelplineDialer() =>
      _native.openEmergencyDialer(number: _helplineNumber);

  Future<bool> openFallbackSms() {
    if (_guardianContact.isEmpty) return Future.value(false);
    return _native.openSmsComposer(
      number: _guardianContact,
      message: buildSosMessage(),
    );
  }

  // User/Judge ko Stealth Black mode se safely bahar nikalne ke liye (12s cooldown ke sath)
  void deactivateStealth() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _phase = SosPhase.idle;
    _secondsRemaining = 5;
    _cooldownUntil = DateTime.now().add(const Duration(seconds: 12));
    notifyListeners();
  }

  Future<void> clearIncidents() async {
    _incidents.clear();
    notifyListeners();
    await _persistIncidents();
  }

  Future<void> _persistIncidents() async {
    try {
      final encoded = jsonEncode(_incidents.map((e) => e.toJson()).toList());
      await _prefs.setString(_incidentsKey, encoded);
    } catch (_) {
      // Ignore storage error cleanly
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }
}
