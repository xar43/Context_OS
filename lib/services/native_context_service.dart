import 'dart:async';

import 'package:flutter/services.dart';

import '../models/sensor_snapshot.dart';
import '../models/context_models.dart';

// Kotlin native engine (ContextBridgeManager.kt) ke sath Flutter ka single bridge client
class NativeContextService {
  // Kotlin ContextBridgeManager ke companion object se 1-to-1 matching channel names
  static const EventChannel _eventChannel = EventChannel(
    'context_os/context_stream',
  );
  static const MethodChannel _methodChannel = MethodChannel(
    'context_os/control',
  );

  // Cached stream taaki multiple listeners par duplicate platform stream na bane
  Stream<SensorSnapshot>? _cachedStream;
  // Last bheji gayi hardware config aur background SOS config cache karta hai taaki redundant JNI calls na hon
  AdaptiveConfig? _lastSentConfig;
  String? _lastBgSyncSignature;

  // Kotlin EventChannel se live SensorSnapshot stream deta hai (ek hi stream lazily cache hoti hai)
  Stream<SensorSnapshot> get snapshotStream {
    return _cachedStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map<Object?, Object?>)
        .map((event) => SensorSnapshot.fromMap(event as Map<Object?, Object?>))
        .handleError((Object _) {
          // Transient stream error par app crash nahi hota; next hardware event par recover ho jata hai
        });
  }

  // Ek baar me Kotlin se abhi ka fresh SensorSnapshot pull karta hai (fallback safe)
  Future<SensorSnapshot> getSnapshot() async {
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'getSnapshot',
      );
      return SensorSnapshot.fromMap(raw);
    } on PlatformException {
      return const SensorSnapshot();
    } on MissingPluginException {
      return const SensorSnapshot();
    }
  }

  // Shared DRY helper: har MethodChannel call ko PlatformException/MissingPluginException se bachata hai
  Future<T> _safeInvoke<T>(
    String method,
    T fallback, [
    Object? arguments,
  ]) async {
    try {
      final result = await _methodChannel.invokeMethod<T>(method, arguments);
      return result ?? fallback;
    } on PlatformException {
      return fallback;
    } on MissingPluginException {
      return fallback;
    }
  }

  Future<Map<Object?, Object?>?> _safeInvokeMap(
    String method, [
    Object? arguments,
  ]) async {
    try {
      return await _methodChannel.invokeMapMethod<Object?, Object?>(
        method,
        arguments,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  // Two-way feedback: Policy change hone par Kotlin sensors/GPS/ticker rate update karta hai
  Future<bool> updateAdaptiveConfig(
    AdaptiveConfig config, {
    bool force = false,
  }) async {
    // Agar same config pehle se applied hai toh faltu JNI call skip karo
    if (!force && config == _lastSentConfig) return true;

    final ok = await _safeInvoke<bool>(
      'updateAdaptiveConfig',
      false,
      config.toMap(),
    );
    if (ok) {
      _lastSentConfig = config;
    }
    return ok;
  }

  // Active policy ke hisaab se phone par haptic pattern chalata hai ("quiet", "commute", "sos", "tick")
  Future<bool> triggerHaptic(String pattern) {
    return _safeInvoke<bool>('triggerHaptic', false, {'pattern': pattern});
  }

  // SOS countdown poora hone par 1091 ya 112 pre-filled dialer launch karta hai
  Future<bool> openEmergencyDialer({String number = '112'}) {
    return _safeInvoke<bool>('openEmergencyDialer', false, {'number': number});
  }

  // Connectivity/Sensors ka immediate re-check trigger karta hai
  Future<bool> refreshSensors() {
    return _safeInvoke<bool>('refreshSensors', false);
  }

  // Popup dikhaye bina Mic, GPS, aur SMS permissions ka status check karta hai
  Future<PermissionStatus> getPermissionStatus() async {
    final raw = await _safeInvokeMap('getPermissionStatus');
    return _parsePermissionMap(raw);
  }

  // Native Android popup dikhakar missing Mic & GPS permissions request karta hai
  Future<PermissionStatus> requestRuntimePermissions() async {
    final raw = await _safeInvokeMap('requestRuntimePermissions', {
      'includeSms': false,
    });
    return _parsePermissionMap(raw);
  }

  // Guardian SOS alerts ke liye SEND_SMS permission maangta hai
  Future<PermissionStatus> requestSmsPermission() async {
    final raw = await _safeInvokeMap('requestRuntimePermissions', {
      'includeSms': true,
    });
    return _parsePermissionMap(raw);
  }

  // Background me saved Guardian ko Maps link ke sath auto-SMS bhejta hai
  Future<String> sendGuardianSms({
    required String number,
    required String message,
  }) {
    return _safeInvoke<String>('sendGuardianSms', 'unavailable', {
      'number': number,
      'message': message,
    });
  }

  // Fallback: pre-filled SMS composer kholta hai agar SEND_SMS permission nahi di gayi ho
  Future<bool> openSmsComposer({
    required String number,
    required String message,
  }) {
    return _safeInvoke<bool>('openSmsComposer', false, {
      'number': number,
      'message': message,
    });
  }

  // Android App Info permissions settings kholta hai (Android 13+ Restricted Settings enable karne ke liye)
  Future<bool> openAppSettings() {
    return _safeInvoke<bool>('openAppSettings', false);
  }

  // External HTTP/HTTPS URL (jaise LinkedIn profile) device browser/app me kholta hai
  Future<bool> openExternalUrl(String url) {
    return _safeInvoke<bool>('openExternalUrl', false, {'url': url});
  }

  /// Enables or stops the Android Foreground Service for background sensor & SOS protection.
  Future<bool> setBackgroundMonitoring(bool enabled) {
    return _safeInvoke<bool>('setBackgroundMonitoring', enabled, {
      'enabled': enabled,
    });
  }

  /// Queries persisted/live Foreground Service state from Kotlin.
  Future<bool> getBackgroundMonitoringStatus() {
    return _safeInvoke<bool>('getBackgroundMonitoringStatus', true);
  }

  /// Reads and clears any pending Home Screen Widget action ('trigger_sos' or 'enable_guard').
  Future<String?> consumePendingWidgetAction() {
    return _safeInvoke<String?>('consumePendingWidgetAction', null);
  }

  /// Opens native Android "Add Widget to Home Screen" pin prompt (Android 8+).
  Future<bool> requestPinHomeWidget() {
    return _safeInvoke<bool>('requestPinHomeWidget', false);
  }

  /// Mirrors Guardian contact, live ntfy topic & active mode into native SharedPreferences for headless background SOS.
  Future<bool> syncBackgroundSosConfig({
    required String phone,
    required String ntfyTopic,
    required String webhookUrl,
    required bool autoSosEnabled,
    required String modeLabel,
  }) async {
    final signature = '$phone|$ntfyTopic|$webhookUrl|$autoSosEnabled|$modeLabel';
    if (signature == _lastBgSyncSignature) return true;
    final ok = await _safeInvoke<bool>('syncBackgroundSosConfig', true, {
      'phone': phone,
      'ntfyTopic': ntfyTopic,
      'webhookUrl': webhookUrl,
      'autoSosEnabled': autoSosEnabled,
      'modeLabel': modeLabel,
    });
    if (ok) {
      _lastBgSyncSignature = signature;
    }
    return ok;
  }

  PermissionStatus _parsePermissionMap(Map<Object?, Object?>? raw) {
    return PermissionStatus(
      audio: (raw?['audio'] as bool?) ?? false,
      location: (raw?['location'] as bool?) ?? false,
      sms: (raw?['sms'] as bool?) ?? false,
    );
  }
}

// Mic, Location aur SMS permissions ka clean immutable result holder
class PermissionStatus {
  final bool audio;
  final bool location;
  final bool sms;

  const PermissionStatus({
    this.audio = false,
    this.location = false,
    this.sms = false,
  });

  bool get allGranted => audio && location;
}
