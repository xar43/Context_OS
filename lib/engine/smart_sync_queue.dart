import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/context_models.dart';

// Ek single upload task (Deferred vs Flushed status aur byte size ke sath)
class SyncJob {
  final String id;
  final String title;
  final int sizeKb;
  final String status; // 'deferred' ya 'flushed'
  final int createdAtMs;
  final int? flushedAtMs;

  const SyncJob({
    required this.id,
    required this.title,
    required this.sizeKb,
    required this.status,
    required this.createdAtMs,
    this.flushedAtMs,
  });

  int get sizeBytes => sizeKb * 1024;

  // Deferred item ko flushed mark karke naya immutable SyncJob banata hai
  SyncJob markFlushed(int timestampMs) {
    return SyncJob(
      id: id,
      title: title,
      sizeKb: sizeKb,
      status: 'flushed',
      createdAtMs: createdAtMs,
      flushedAtMs: timestampMs,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'sizeKb': sizeKb,
    'status': status,
    'createdAtMs': createdAtMs,
    'flushedAtMs': flushedAtMs,
  };

  factory SyncJob.fromJson(Map<String, dynamic> json) {
    return SyncJob(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Sync Payload',
      sizeKb: (json['sizeKb'] as num?)?.toInt() ?? 0,
      status: (json['status'] as String?) ?? 'deferred',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      flushedAtMs: (json['flushedAtMs'] as num?)?.toInt(),
    );
  }
}

// Persistent Smart Sync Queue: Eco/Weak/Offline par uploads hold aur Wi-Fi+Charging par auto-flush karta hai
class SmartSyncQueue extends ChangeNotifier {
  static const String _jobsKey = 'context_os_sync_jobs_v1';
  static const String _deferredBytesKey = 'context_os_deferred_bytes_v1';

  // Lazy getter taaki constructor headless tests me crash na kare (load/persist ke try-catch me rahe)
  SharedPreferencesAsync? _prefsCache;
  SharedPreferencesAsync get _prefs => _prefsCache ??= SharedPreferencesAsync();

  final List<SyncJob> _jobs = [];
  int _totalBytesDeferred = 0;
  bool _loaded = false;
  // Ek sath do parallel auto-flush calls takrane se rokne ke liye guard flag
  bool _isFlushing = false;

  // UI sirf read-only unmodifiable list dekh sake (bahar se mutate na ho)
  List<SyncJob> get jobs => List.unmodifiable(_jobs);
  List<SyncJob> get deferredJobs =>
      _jobs.where((j) => j.status == 'deferred').toList(growable: false);
  List<SyncJob> get flushedJobs =>
      _jobs.where((j) => j.status == 'flushed').toList(growable: false);
  int get totalBytesDeferred => _totalBytesDeferred;
  // Abhi queue me ruke hue total bytes (Tab 2 & Benchmark Lab UI ke liye)
  int get pendingBytes =>
      deferredJobs.fold<int>(0, (sum, job) => sum + job.sizeBytes);

  // App startup par disk se saved queue aur total deferred bytes load karta hai
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final rawJson = await _prefs.getString(_jobsKey);
      _totalBytesDeferred = (await _prefs.getInt(_deferredBytesKey)) ?? 0;

      if (rawJson != null && rawJson.isNotEmpty) {
        final decoded = jsonDecode(rawJson) as List<dynamic>;
        _jobs
          ..clear()
          ..addAll(
            decoded.whereType<Map<String, dynamic>>().map(SyncJob.fromJson),
          );
      }
      notifyListeners();
    } catch (_) {
      // Corrupted ya test storage environment par app crash nahi hota
    }
  }

  // Naya upload request handle karta hai: Eco/SOS me defer, warna turant flush + disk persist
  Future<SyncJob> enqueueUpload({
    required String title,
    required int sizeKb,
    required ExecutionPolicy policy,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final shouldDefer = policy.deferHeavyUploads;

    final job = SyncJob(
      id: '${now}_${_jobs.length}',
      title: title,
      sizeKb: sizeKb,
      status: shouldDefer ? 'deferred' : 'flushed',
      createdAtMs: now,
      flushedAtMs: shouldDefer ? null : now,
    );

    _jobs.insert(0, job);
    // Storage/memory bloat rokne ke liye max 30 latest jobs hi disk par rakhte hain
    if (_jobs.length > 30) {
      _jobs.removeLast();
    }

    if (shouldDefer) {
      _totalBytesDeferred += job.sizeBytes;
    }

    notifyListeners();
    await _persist();
    return job;
  }

  Future<void> _persist() async {
    try {
      final encoded = jsonEncode(_jobs.map((j) => j.toJson()).toList());
      await _prefs.setString(_jobsKey, encoded);
      await _prefs.setInt(_deferredBytesKey, _totalBytesDeferred);
    } catch (_) {
      // Storage write fail hone par bhi UI responsive rehta hai
    }
  }

  // Fast Wi-Fi + Charging wapas aane par ruke hue deferred uploads automatically flush karta hai
  Future<bool> checkAutoFlush(
    ClassifiedContext context,
    ExecutionPolicy policy,
  ) async {
    // Agar abhi bhi Eco/SOS defer policy active hai ya Wi-Fi+Charging nahi hai toh wait karo
    if (policy.deferHeavyUploads) return false;
    final idealCondition =
        context.network == NetworkState.fastWifi &&
        context.power == PowerState.charging;
    if (!idealCondition) return false;

    final hasDeferred = _jobs.any((j) => j.status == 'deferred');
    if (!hasDeferred) return false;

    final count = await flushAll();
    return count > 0;
  }

  // Saare deferred jobs ko ek pass me flushed mark karke disk par save karta hai
  Future<int> flushAll() async {
    if (_isFlushing) return 0;
    _isFlushing = true;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      var flushedCount = 0;

      for (var i = 0; i < _jobs.length; i++) {
        if (_jobs[i].status == 'deferred') {
          _jobs[i] = _jobs[i].markFlushed(now);
          flushedCount++;
        }
      }

      if (flushedCount > 0) {
        notifyListeners();
        await _persist();
      }
      return flushedCount;
    } finally {
      _isFlushing = false;
    }
  }

  // Demo reset button ke liye queue history aur deferred byte counter saaf karta hai
  Future<void> clearAll() async {
    _jobs.clear();
    _totalBytesDeferred = 0;
    notifyListeners();
    await _persist();
  }
}
