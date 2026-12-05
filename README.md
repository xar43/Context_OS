# ContextOS — Context-Adaptive Mobile Runtime & Dual-Channel SOS Guardian

**ContextOS** is a closed-loop **Flutter + Native Android Kotlin** runtime that dynamically adapts hardware sensor rates, GPS precision, background uploads, and OLED UI styling to real-time device context — while running a **24/7 Foreground Safety Guard**, a **3-Gauge Home Screen Widget**, and an autonomous **Message-First Dual-Channel SOS Engine**.

---

## Core Architecture (Closed-Loop Pipeline)

```text
Android Hardware Monitors (Kotlin: Power · Network · Motion 5-60Hz · Mic dB · GPS)
        │
        ▼  EventChannel ("context_os/context_stream")
O(1) Sliding-Window ContextClassifier + Hysteresis Deadbands (Dart)
        │
        ▼  Deterministic Priority Resolver (P1 > P2 > P3 > P4 > P5)
5-Tier Execution PolicyEngine
        │
        ├──▶ 2-Way MethodChannel ("context_os/control") -> Throttles HAL Hz, Mic Duty, GPS
        ├──▶ SmartSyncQueue -> Defers heavy uploads until Wi-Fi + Charging
        ├──▶ Home Screen Widget -> Renders live Power Ring, Acoustic Orb & Motion Dial
        └──▶ Dual-Channel SOS -> Parallel 0-Tap ntfy.sh Live GPS Push + Carrier SIM SMS
```

---

## 5-Tier Deterministic Policy Hierarchy

| Priority | Mode | Trigger Conditions | Adaptive Behaviour |
| :--- | :--- | :--- | :--- |
| **P1** | `DISTRESS_STEALTH_SOS` | Impact `>= 26 m/s²`, Sustained Scream (`>= 82.5 dB` for `1.5s+`), Shake+Scream, or Manual SOS | High-accuracy GPS, 5s cancelable countdown, #000000 Stealth Black option, fires parallel `ntfy.sh` + SIM SMS |
| **P2** | `SURVIVAL_ECO` | Battery `<= 15%` OR Weak/Offline Network | Drops sensors to Eco 5Hz (`SENSOR_DELAY_NORMAL`), pauses UI animations, OLED `#000000`, defers sync queue |
| **P3** | `COMMUTE_NOISY` | Walking + Noise `> 75 dB` | Switches notifications from audio to strong tactile haptics |
| **P4** | `QUIET_DISCREET` | Still + Quiet (`< 38 dB`) | Mutes alert sounds & applies subtle tactile haptics |
| **P5** | `BALANCED` | Default Healthy State | Smooth UI 60Hz sampling & standard balanced sync |

---

## Key Features Built

- **4-Tab Flutter Workspace + 5-Page Interactive Onboarding**:
  - **Live**: Priority policy banner, 2x2 Context Matrix, Sparklines, plus clickable **Motion Dial (`MotionMonitorScreen`)** and 3D particle **Acoustic Orb (`AcousticOrbScreen`)** visualizers.
  - **Testbed**: Adaptive Workload monitor, Smart Sync Queue test & flush, Haptics Tester, Trusted Guardian setup, 0-Tap `ntfy.sh` Private Alert Link, **24/7 Background Guard**, and **1-Tap Pin Home Widget**.
  - **Simulator**: Real-time sliders + **`Copy Accident Impact`**, **`Phone Snatch + Run`**, and `P1–P5` presets with live rule winner inspection.
  - **Benchmark**: Automated **30s A/B Benchmark Lab** comparing **15s Baseline (60Hz)** vs **15s ContextOS Eco** using real `BatteryManager` mA drain, wakeups/min, and deferred bytes.
- **24/7 Headless Foreground Service (`ContextForegroundService`)**: Monitors crashes/screams and dispatches alerts even when the UI is swiped away (`specialUse|microphone|location`).
- **Live 3-Gauge Home Screen Widget (`ContextWidgetProvider`)**: Native `Canvas`-rendered **Power Arc**, **Acoustic Dotted Orb**, and **Motion Radial Dial** tiles with deep links, Refresh (`↻`), Guard toggle, and 1-tap SOS.

---

## Tech Stack

- **Frontend / Engine**: Flutter (`Dart SDK ^3.13.5`), `ValueNotifier` state architecture, `CustomPainter` visualizations, `shared_preferences` (`^2.5.6`)
- **Native Android Layer**: Kotlin (JVM 17), `SensorManager`, `AudioRecord`, `BatteryManager`, `ConnectivityManager`, `LocationManager`, `SmsManager` (GSM-7 ASCII multi-SIM safe), `AppWidgetManager`, `ForegroundService`
- **Emergency Relay**: Zero-signup HTTPS JSON push via `ntfy.sh` (with Google Maps quick-action button) + custom Webhook + carrier SIM SMS fallback

---

## Run, Test & Build

```powershell
# 1. Install packages
flutter pub get

# 2. Run static analyzer & all unit/widget tests
dart analyze lib test
flutter test

# 3. Build release APK
flutter build apk --release
```

---

## Field-Testing Guide (Safe Demo Instructions)

1. **Copy Accident Safely (Recommended Indoor Demo)**: Open **Simulator (Tab 3)** -> tap **`Copy Accident Impact`** (`29.0 m/s² + 89 dB`) to trigger the full `P1` 5-second cancelable SOS countdown safely.
2. **Physical Snatch / Fall Test**: Shake firmly in hand (`>= 26 m/s²`) or drop gently onto a soft bed/pillow.
3. **Scream Test**: Open **Acoustic Orb** and shout/clap continuously for `1.5s+` (`> 82.5 dB`).
4. **Widget + Background Test**: In **Testbed (Tab 2)**, enable **Background Guard (24/7)**, tap **Add Home Screen Widget**, and test **Guard** / **SOS** directly from the launcher.

---

**Built by Abhishek** · [LinkedIn](https://www.linkedin.com/in/abhishek-231065266/) · [GitHub](https://github.com/xar43)
