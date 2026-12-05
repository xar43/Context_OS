// Kotlin EventChannel se aane wale raw sensor packets ko safe Dart objects me convert karta hai

// Battery & Power data model (Kotlin ke PowerMonitor se 1-to-1 match karta hai)
class PowerData {
  final int batteryPercent;
  final bool isCharging;
  final double currentMa;
  final double temperatureC;

  // const constructor: UI default values par zero extra memory allocate karta hai
  const PowerData({
    this.batteryPercent = 100,
    this.isCharging = false,
    this.currentMa = 0.0,
    this.temperatureC = 0.0,
  });

  // Kotlin ke Map<Object?, Object?> ko safely parse karta hai (type cast crash ke bina)
  factory PowerData.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const PowerData();
    return PowerData(
      batteryPercent: (map['batteryPercent'] as num?)?.toInt() ?? 100,
      isCharging: (map['isCharging'] as bool?) ?? false,
      currentMa: (map['currentMa'] as num?)?.toDouble() ?? 0.0,
      temperatureC: (map['temperatureC'] as num?)?.toDouble() ?? 0.0,
    );
  }

  // Tab 3 (Policy & Simulator) ke override sliders me sirf battery% ya charging badalne ke liye
  PowerData copyWith({
    int? batteryPercent,
    bool? isCharging,
    double? currentMa,
    double? temperatureC,
  }) {
    return PowerData(
      batteryPercent: batteryPercent ?? this.batteryPercent,
      isCharging: isCharging ?? this.isCharging,
      currentMa: currentMa ?? this.currentMa,
      temperatureC: temperatureC ?? this.temperatureC,
    );
  }
}

// Network & Connectivity data model (Kotlin ke ConnectivityMonitor se match karta hai)
class NetworkData {
  final String transport; // "wifi", "cellular", "other", ya "offline"
  final bool isConnected;
  final bool isValidated;
  final bool isMetered;
  final int downstreamKbps;
  final bool isWeakSignal;
  final int? rssiDbm;

  const NetworkData({
    this.transport = 'offline',
    this.isConnected = false,
    this.isValidated = false,
    this.isMetered = false,
    this.downstreamKbps = 0,
    this.isWeakSignal = false,
    this.rssiDbm,
  });

  // Kotlin network Map ko safely Dart properties me convert karta hai
  factory NetworkData.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const NetworkData();
    return NetworkData(
      transport: (map['transport'] as String?) ?? 'offline',
      isConnected: (map['isConnected'] as bool?) ?? false,
      isValidated: (map['isValidated'] as bool?) ?? false,
      isMetered: (map['isMetered'] as bool?) ?? false,
      downstreamKbps: (map['downstreamKbps'] as num?)?.toInt() ?? 0,
      isWeakSignal: (map['isWeakSignal'] as bool?) ?? false,
      rssiDbm: (map['rssiDbm'] as num?)?.toInt(),
    );
  }

  // Simulator sliders me fake offline/weak/Wi-Fi state test karne ke liye helper
  NetworkData copyWith({
    String? transport,
    bool? isConnected,
    bool? isValidated,
    bool? isMetered,
    int? downstreamKbps,
    bool? isWeakSignal,
    int? rssiDbm,
  }) {
    return NetworkData(
      transport: transport ?? this.transport,
      isConnected: isConnected ?? this.isConnected,
      isValidated: isValidated ?? this.isValidated,
      isMetered: isMetered ?? this.isMetered,
      downstreamKbps: downstreamKbps ?? this.downstreamKbps,
      isWeakSignal: isWeakSignal ?? this.isWeakSignal,
      rssiDbm: rssiDbm ?? this.rssiDbm,
    );
  }
}

// Motion & Shake data model (Kotlin ke MotionMonitor se 1-to-1 match karta hai)
class MotionData {
  final double magnitudeMs2;
  final double peakWindowMs2;
  final String sensorType; // "linear_acceleration", "accelerometer_fallback", ya "unavailable"
  final String samplingMode; // "ui" ya "normal" (eco)
  final int eventCount; // Real hardware wakeups count (Benchmark Lab ke liye)

  const MotionData({
    this.magnitudeMs2 = 0.0,
    this.peakWindowMs2 = 0.0,
    this.sensorType = 'unavailable',
    this.samplingMode = 'ui',
    this.eventCount = 0,
  });

  // Kotlin motion Map ko safely Dart properties me parse karta hai
  factory MotionData.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const MotionData();
    return MotionData(
      magnitudeMs2: (map['magnitudeMs2'] as num?)?.toDouble() ?? 0.0,
      peakWindowMs2: (map['peakWindowMs2'] as num?)?.toDouble() ?? 0.0,
      sensorType: (map['sensorType'] as String?) ?? 'unavailable',
      samplingMode: (map['samplingMode'] as String?) ?? 'ui',
      eventCount: (map['eventCount'] as num?)?.toInt() ?? 0,
    );
  }

  // Tab 3 Simulator me Walk ya Violent Shake override karne ke liye helper
  MotionData copyWith({
    double? magnitudeMs2,
    double? peakWindowMs2,
    String? sensorType,
    String? samplingMode,
    int? eventCount,
  }) {
    return MotionData(
      magnitudeMs2: magnitudeMs2 ?? this.magnitudeMs2,
      peakWindowMs2: peakWindowMs2 ?? this.peakWindowMs2,
      sensorType: sensorType ?? this.sensorType,
      samplingMode: samplingMode ?? this.samplingMode,
      eventCount: eventCount ?? this.eventCount,
    );
  }
}

// Ambient Noise & Mic permission model (Kotlin ke NoiseMonitor se match karta hai)
class NoiseData {
  final double decibels;
  final double peakDecibels;
  final bool hasPermission;
  final bool isActive;
  final String
  status; // "listening", "permission_required", "unavailable", ya "idle"

  // Neutral 42.0 dB default rakha hai taaki mic off hone par false "quiet <38dB" trigger na ho
  const NoiseData({
    this.decibels = 42.0,
    this.peakDecibels = 42.0,
    this.hasPermission = false,
    this.isActive = false,
    this.status = 'idle',
  });

  // Kotlin noise Map ko safely Dart properties me parse karta hai
  factory NoiseData.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const NoiseData();
    return NoiseData(
      decibels: (map['decibels'] as num?)?.toDouble() ?? 42.0,
      peakDecibels: (map['peakDecibels'] as num?)?.toDouble() ?? 42.0,
      hasPermission: (map['hasPermission'] as bool?) ?? false,
      isActive: (map['isActive'] as bool?) ?? false,
      status: (map['status'] as String?) ?? 'idle',
    );
  }

  // Simulator slider me Quiet (<38dB), Noisy (>75dB), ya Scream (>85dB) test karne ke liye
  NoiseData copyWith({
    double? decibels,
    double? peakDecibels,
    bool? hasPermission,
    bool? isActive,
    String? status,
  }) {
    return NoiseData(
      decibels: decibels ?? this.decibels,
      peakDecibels: peakDecibels ?? this.peakDecibels,
      hasPermission: hasPermission ?? this.hasPermission,
      isActive: isActive ?? this.isActive,
      status: status ?? this.status,
    );
  }
}

// Power-aware GPS Location model (Kotlin ke AdaptiveActuator se match karta hai)
class LocationData {
  final double? latitude;
  final double? longitude;
  final double? accuracyMeters;
  final String
  provider; // "gps", "network", "passive", "paused", ya "permission_required"
  final String gpsMode; // "high", "balanced", "eco", ya "off"
  final bool hasPermission;

  const LocationData({
    this.latitude,
    this.longitude,
    this.accuracyMeters,
    this.provider = 'paused',
    this.gpsMode = 'off',
    this.hasPermission = false,
  });

  // Kotlin location Map ko safely parse karta hai (lat/lon null ho sakte hain jab fix na mila ho)
  factory LocationData.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const LocationData();
    return LocationData(
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      accuracyMeters: (map['accuracyMeters'] as num?)?.toDouble(),
      provider: (map['provider'] as String?) ?? 'paused',
      gpsMode: (map['gpsMode'] as String?) ?? 'off',
      hasPermission: (map['hasPermission'] as bool?) ?? false,
    );
  }
}

// Saare 5 hardware subsystems ka combined live packet (Kotlin ContextBridgeManager se aata hai)
class SensorSnapshot {
  final int timestampMs;
  final int tickerIntervalMs;
  final PowerData power;
  final NetworkData network;
  final MotionData motion;
  final NoiseData noise;
  final LocationData location;

  // Compile-time const default snapshot taaki stream aane se pehle UI crash na ho
  const SensorSnapshot({
    this.timestampMs = 0,
    this.tickerIntervalMs = 1000,
    this.power = const PowerData(),
    this.network = const NetworkData(),
    this.motion = const MotionData(),
    this.noise = const NoiseData(),
    this.location = const LocationData(),
  });

  // Kotlin EventChannel / getSnapshot ke root Map ko safely full SensorSnapshot me badalta hai
  factory SensorSnapshot.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const SensorSnapshot();
    return SensorSnapshot(
      timestampMs: (map['timestampMs'] as num?)?.toInt() ?? 0,
      tickerIntervalMs: (map['tickerIntervalMs'] as num?)?.toInt() ?? 1000,
      power: PowerData.fromMap(map['power'] as Map<Object?, Object?>?),
      network: NetworkData.fromMap(map['network'] as Map<Object?, Object?>?),
      motion: MotionData.fromMap(map['motion'] as Map<Object?, Object?>?),
      noise: NoiseData.fromMap(map['noise'] as Map<Object?, Object?>?),
      location: LocationData.fromMap(map['location'] as Map<Object?, Object?>?),
    );
  }

  // Tab 3 Simulator sliders me real hardware ko chhede bina kisi bhi sensor ko override karne ke liye
  SensorSnapshot copyWith({
    int? timestampMs,
    int? tickerIntervalMs,
    PowerData? power,
    NetworkData? network,
    MotionData? motion,
    NoiseData? noise,
    LocationData? location,
  }) {
    return SensorSnapshot(
      timestampMs: timestampMs ?? this.timestampMs,
      tickerIntervalMs: tickerIntervalMs ?? this.tickerIntervalMs,
      power: power ?? this.power,
      network: network ?? this.network,
      motion: motion ?? this.motion,
      noise: noise ?? this.noise,
      location: location ?? this.location,
    );
  }
}
