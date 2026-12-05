import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:context_os/engine/context_classifier.dart';
import 'package:context_os/engine/policy_engine.dart';
import 'package:context_os/engine/sos_controller.dart';
import 'package:context_os/main.dart';
import 'package:context_os/models/context_models.dart';
import 'package:context_os/models/sensor_snapshot.dart';
import 'package:context_os/services/guardian_relay_service.dart';
import 'package:context_os/services/native_context_service.dart';

class _FakeNativeContextService extends NativeContextService {
  String smsResult;
  bool composerOpened = false;
  bool dialerOpened = false;
  String? lastComposerNumber;
  String? lastComposerMessage;

  _FakeNativeContextService({this.smsResult = 'auto_sent'});

  @override
  Future<PermissionStatus> getPermissionStatus() async =>
      const PermissionStatus(audio: true, location: true, sms: true);

  @override
  Future<bool> triggerHaptic(String pattern) async => true;

  @override
  Future<String> sendGuardianSms({
    required String number,
    required String message,
  }) async => smsResult;

  @override
  Future<bool> openSmsComposer({
    required String number,
    required String message,
  }) async {
    composerOpened = true;
    lastComposerNumber = number;
    lastComposerMessage = message;
    return true;
  }

  @override
  Future<bool> openEmergencyDialer({String number = '112'}) async {
    dialerOpened = true;
    return true;
  }
}

void main() {
  const fastWifi = NetworkData(
    transport: 'wifi',
    isConnected: true,
    isValidated: true,
    isMetered: false,
    downstreamKbps: 50000,
  );

  group('ContextClassifier & PolicyEngine Tests', () {
    test('P1 Distress beats P2 Eco and P3 Commute on simultaneous match', () {
      final classifier = ContextClassifier();
      const engine = PolicyEngine();

      final snap = SensorSnapshot(
        power: const PowerData(batteryPercent: 10, isCharging: false),
        network: const NetworkData(
          transport: 'wifi',
          isConnected: true,
          isValidated: false,
          isWeakSignal: true,
        ),
        motion: const MotionData(magnitudeMs2: 15.0, peakWindowMs2: 15.0),
        noise: const NoiseData(decibels: 90, peakDecibels: 90, isActive: true),
      );

      final ctx = classifier.classify(snap, isSimulated: true);
      final policy = engine.resolve(ctx, snap);
      final rules = engine.inspectAllRules(ctx, snap);

      expect(ctx.motion, MotionState.violentShake);
      expect(ctx.noise, NoiseState.screamSpike);
      expect(ctx.power, PowerState.critical);
      expect(policy.mode, PolicyMode.distressStealthSos);
      expect(policy.stealthBlackScreen, isTrue);

      // P1 winner hoga aur P2/P3 matched hone par bhi overridden honge
      expect(rules[0].isWinner, isTrue);
      expect(rules[1].matched, isTrue);
      expect(rules[1].isWinner, isFalse);
      expect(rules[2].matched, isFalse);
    });

    test('Resolves P2 Eco, P3 Commute, P4 Quiet, and P5 Balanced cleanly', () {
      final classifier = ContextClassifier();
      const engine = PolicyEngine();

      // P2 Survival Eco (Critical Battery)
      final ecoSnap = SensorSnapshot(
        power: const PowerData(batteryPercent: 12, isCharging: false),
        network: fastWifi,
        motion: const MotionData(magnitudeMs2: 2.5, peakWindowMs2: 2.5),
        noise: const NoiseData(decibels: 80, peakDecibels: 80, isActive: true),
      );
      final ecoPolicy = engine.resolve(
        classifier.classify(ecoSnap, isSimulated: true),
        ecoSnap,
      );
      expect(ecoPolicy.mode, PolicyMode.survivalEco);
      expect(ecoPolicy.oledBlackTheme, isTrue);
      expect(ecoPolicy.deferHeavyUploads, isTrue);

      // Charging lagne par low battery par bhi Balanced mode wapas aata hai
      final chargingSnap = ecoSnap.copyWith(
        power: const PowerData(batteryPercent: 12, isCharging: true),
        motion: const MotionData(magnitudeMs2: 0.2, peakWindowMs2: 0.2),
        noise: const NoiseData(decibels: 50, peakDecibels: 50, isActive: true),
      );
      final balancedPolicy = engine.resolve(
        classifier.classify(chargingSnap, isSimulated: true),
        chargingSnap,
      );
      expect(balancedPolicy.mode, PolicyMode.balanced);

      // P3 Commute Noisy
      final commuteSnap = SensorSnapshot(
        power: const PowerData(batteryPercent: 70, isCharging: false),
        network: fastWifi,
        motion: const MotionData(magnitudeMs2: 2.4, peakWindowMs2: 2.4),
        noise: const NoiseData(decibels: 79, peakDecibels: 79, isActive: true),
      );
      final commutePolicy = engine.resolve(
        classifier.classify(commuteSnap, isSimulated: true),
        commuteSnap,
      );
      expect(commutePolicy.mode, PolicyMode.commuteNoisy);
      expect(commutePolicy.muteAudioAlerts, isTrue);

      // P4 Quiet Discreet
      final quietSnap = SensorSnapshot(
        power: const PowerData(batteryPercent: 70, isCharging: false),
        network: fastWifi,
        motion: const MotionData(magnitudeMs2: 0.1, peakWindowMs2: 0.1),
        noise: const NoiseData(decibels: 30, peakDecibels: 30, isActive: true),
      );
      final quietPolicy = engine.resolve(
        classifier.classify(quietSnap, isSimulated: true),
        quietSnap,
      );
      expect(quietPolicy.mode, PolicyMode.quietDiscreet);
      expect(quietPolicy.muteAudioAlerts, isTrue);
    });

    test(
      'Real-mode debounces single quiet dip but bypasses on >85dB scream',
      () {
        final classifier = ContextClassifier();

        final singleQuiet = const SensorSnapshot(
          noise: NoiseData(decibels: 30, peakDecibels: 30, isActive: true),
        );
        expect(classifier.classify(singleQuiet).noise, NoiseState.normal);

        final scream = const SensorSnapshot(
          noise: NoiseData(decibels: 88, peakDecibels: 88, isActive: true),
        );
        expect(classifier.classify(scream).noise, NoiseState.screamSpike);
      },
    );

    test(
      'Severe impact (>=26 m/s^2) and sustained scream (1.5s+) trigger standalone SOS',
      () {
        final classifier = ContextClassifier();
        const engine = PolicyEngine();

        // 1) Crash / hard fall / violent snatch (>= 26.0 m/s^2) triggers P1 even quietly
        final impactSnap = SensorSnapshot(
          power: const PowerData(batteryPercent: 80, isCharging: false),
          network: fastWifi,
          motion: const MotionData(magnitudeMs2: 27.5, peakWindowMs2: 27.5),
          noise: const NoiseData(decibels: 45, peakDecibels: 45, isActive: true),
        );
        final impactCtx = classifier.classify(impactSnap, isSimulated: true);
        expect(impactCtx.motion, MotionState.severeImpact);
        expect(
          engine.resolve(impactCtx, impactSnap).mode,
          PolicyMode.distressStealthSos,
        );
        expect(
          engine.resolve(impactCtx, impactSnap, autoSosEnabled: false).mode,
          PolicyMode.balanced,
        );

        // 2) Single brief loud sound (<1.5s) does NOT trigger sustained scream SOS
        final clap1 = SensorSnapshot(
          timestampMs: 1000,
          power: const PowerData(batteryPercent: 80),
          network: fastWifi,
          motion: const MotionData(magnitudeMs2: 0.1, peakWindowMs2: 0.1),
          noise: const NoiseData(decibels: 84, peakDecibels: 86, isActive: true),
        );
        final ctx1 = classifier.classify(clap1);
        expect(ctx1.sustainedScream, isFalse);
        expect(engine.resolve(ctx1, clap1).mode, PolicyMode.balanced);

        // 3) Sustained scream >= 1.5s triggers SOS even while phone is still
        final screamHeld = SensorSnapshot(
          timestampMs: 2650,
          power: const PowerData(batteryPercent: 80),
          network: fastWifi,
          motion: const MotionData(magnitudeMs2: 0.1, peakWindowMs2: 0.1),
          noise: const NoiseData(decibels: 84, peakDecibels: 86, isActive: true),
        );
        final ctxHeld = classifier.classify(screamHeld);
        expect(ctxHeld.sustainedScream, isTrue);
        expect(
          engine.resolve(ctxHeld, screamHeld).mode,
          PolicyMode.distressStealthSos,
        );
      },
    );

    test('SosController builds Maps GPS SMS link and sanitizes guardian number', () async {
      final sos = SosController(NativeContextService());
      await sos.setGuardianContact(' +91 98765-43210 ');
      expect(sos.guardianContact, '+919876543210');

      final withGps = sos.buildSosMessage(
        reason: 'Severe Impact / Crash / Snatch (47.8 m/s² >= 26)',
        lat: 28.61390,
        lon: 77.20900,
      );
      expect(
        withGps,
        contains('https://maps.google.com/?q=28.61390,77.20900'),
      );
      expect(withGps, contains('m/s2'));
      expect(withGps, isNot(contains('²')));
      expect(withGps.length, lessThanOrEqualTo(155));

      final withoutGps = sos.buildSosMessage(reason: 'Manual SOS');
      expect(withoutGps, contains('GPS unavailable'));
      sos.dispose();
    });

    test(
      'GuardianRelayService generates private ntfy.sh link, posts JSON payload (safe with GPS commas), and falls back to webhook',
      () async {
        final topicA = GuardianRelayService.generatePrivateTopic();
        final topicB = GuardianRelayService.generatePrivateTopic();
        expect(topicA, startsWith('contextos-'));
        expect(topicA, isNot(equals(topicB)));
        expect(
          GuardianRelayService.liveChannelUrl(topicA),
          'https://ntfy.sh/$topicA',
        );
        expect(GuardianRelayService.parseValidWebhookUri('not a url'), isNull);
        expect(
          GuardianRelayService.parseValidWebhookUri('https://example.com/hook'),
          isNotNull,
        );

        final ntfyRelay = GuardianRelayService(
          transport: ({required method, required uri, headers = const {}, body}) async {
            expect(method, 'POST');
            expect(uri.host, 'ntfy.sh');
            expect(uri.path, '/');
            final decoded = jsonDecode(body!) as Map<String, dynamic>;
            expect(decoded['topic'], topicA);
            expect(decoded['title'], 'ContextOS SOS Alert');
            expect(decoded['priority'], 5);
            expect(
              decoded['click'],
              'https://maps.google.com/?q=28.61390,77.20900',
            );
            final actions = decoded['actions'] as List<dynamic>;
            expect(
              (actions.first as Map<String, dynamic>)['url'],
              'https://maps.google.com/?q=28.61390,77.20900',
            );
            expect(decoded['message'], contains('+919876543210'));
            return const RelayHttpResponse(statusCode: 200, body: 'ok');
          },
        );
        final resNtfy = await ntfyRelay.sendAlert(
          ntfyTopic: topicA,
          phone: '+919876543210',
          message: 'SOS TEST',
          reason: 'Impact',
          latitude: 28.6139,
          longitude: 77.2090,
        );
        expect(resNtfy.sent, isTrue);
        expect(resNtfy.channel, 'ntfy');

        // If ntfy fails (e.g. error HTTP) and webhook is configured, falls back cleanly
        final fallbackRelay = GuardianRelayService(
          transport: ({required method, required uri, headers = const {}, body}) async {
            if (uri.host == 'ntfy.sh') {
              return const RelayHttpResponse(statusCode: 503, body: 'busy');
            }
            expect(method, 'POST');
            expect(body, contains('919876543210'));
            return const RelayHttpResponse(statusCode: 202, body: 'accepted');
          },
        );
        final resHook = await fallbackRelay.sendAlert(
          ntfyTopic: topicA,
          phone: '+919876543210',
          message: 'SOS TEST',
          reason: 'Scream',
          latitude: 28.6139,
          longitude: 77.2090,
          webhookUrl: 'https://relay.example.com/sos',
        );
        expect(resHook.sent, isTrue);
        expect(resHook.channel, 'webhook');
      },
    );

    test(
      'SosController handles Android 17 getSmsMmsDisabled with 0-tap ntfy Live Alert and invite SMS',
      () async {
        // Case A: Android 17 blocks SIM SMS, zero-signup ntfy.sh delivers live_alert_sent
        final fakeNative = _FakeNativeContextService(
          smsResult: 'failed:sec:getSmsMmsDisabled',
        );
        final mockRelay = GuardianRelayService(
          transport: ({required method, required uri, headers = const {}, body}) async =>
              const RelayHttpResponse(statusCode: 200, body: 'ok'),
        );
        final sos = SosController(fakeNative, relay: mockRelay);
        await sos.setGuardianConfig(
          phone: '+919876543210',
          ntfyTopic: 'contextos-demo123',
        );
        expect(sos.liveAlertUrl, 'https://ntfy.sh/contextos-demo123');

        final testStatus = await sos.sendTestSms();
        expect(testStatus, 'live_alert_sent');
        expect(sos.lastSmsOsBlocked, isTrue);
        expect(SosController.isAutoDeliveredStatus(testStatus), isTrue);

        await sos.sendGuardianInviteSms();
        expect(fakeNative.composerOpened, isTrue);
        expect(
          fakeNative.lastComposerMessage,
          contains('https://ntfy.sh/contextos-demo123'),
        );
        sos.dispose();

        // Case B: SIM SMS succeeds + ntfy Live Alert succeeds -> auto_and_cloud_sent
        final dualNative = _FakeNativeContextService(smsResult: 'auto_sent');
        final sosDual = SosController(dualNative, relay: mockRelay);
        await sosDual.setGuardianContact('+919876543210');
        expect(await sosDual.sendTestSms(), 'auto_and_cloud_sent');
        sosDual.dispose();
      },
    );
  });

  testWidgets(
    'Critical snatch/crash countdown dispatches 0-tap Live Alert without opening dialer, and opens SMS fallback offline',
    (WidgetTester tester) async {
      // 1) Online snatch/crash: Live Alert delivers 0-tap, zero dialer & zero popup
      final onlineNative = _FakeNativeContextService(
        smsResult: 'failed:sec:getSmsMmsDisabled',
      );
      final onlineRelay = GuardianRelayService(
        transport: ({required method, required uri, headers = const {}, body}) async =>
            const RelayHttpResponse(statusCode: 200, body: 'ok'),
      );
      final sosOnline = SosController(onlineNative, relay: onlineRelay);
      await sosOnline.setGuardianContact('+919811112222');
      sosOnline.updateLatestCoordinates(28.61390, 77.20900);
      sosOnline.startCountdown(reason: 'Severe Impact >= 26', isManual: false);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump();
      expect(sosOnline.incidents.first.smsStatus, 'live_alert_sent');
      expect(sosOnline.activePopup, isNotNull);
      expect(sosOnline.activePopup!.delivered, isTrue);
      expect(sosOnline.activePopup!.title, 'SOS Live Alert Sent');
      sosOnline.dismissPopup();
      expect(sosOnline.activePopup, isNull);
      expect(onlineNative.dialerOpened, isFalse);
      expect(onlineNative.composerOpened, isFalse);
      sosOnline.dispose();

      // 2) Offline + OS-blocked: default autoOpenComposerOnBlock=true opens pre-filled SMS, zero dialer
      final fakeNative = _FakeNativeContextService(
        smsResult: 'failed:sec:getSmsMmsDisabled',
      );
      final offlineRelay = GuardianRelayService(
        transport: ({required method, required uri, headers = const {}, body}) async =>
            throw const SocketException('offline'),
      );
      final sos = SosController(fakeNative, relay: offlineRelay);
      expect(sos.autoOpenComposerOnBlock, isTrue);
      await sos.setGuardianContact('+919811112222');
      sos.updateLatestCoordinates(28.61390, 77.20900);

      sos.startCountdown(reason: 'Severe Impact >= 26', isManual: false);
      expect(sos.phase, SosPhase.countdown);

      // Advance through 5-second countdown
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump();

      expect(sos.phase, SosPhase.activeStealth);
      expect(sos.incidents.length, 1);
      expect(sos.incidents.first.smsStatus, 'failed:sec:getSmsMmsDisabled');
      expect(sos.activePopup, isNotNull);
      expect(sos.activePopup!.delivered, isFalse);
      expect(sos.activePopup!.title, 'Auto-Send Blocked / Offline');
      expect(fakeNative.composerOpened, isTrue);
      expect(fakeNative.lastComposerNumber, '+919811112222');
      expect(
        fakeNative.lastComposerMessage,
        contains('https://maps.google.com/?q=28.61390,77.20900'),
      );
      expect(fakeNative.dialerOpened, isFalse);
      sos.dispose();
    },
  );

  testWidgets(
    'ContextOsApp opens 5-page B&W intro before main shell, supports replay, and navigates all tabs cleanly',
    (WidgetTester tester) async {
      await tester.pumpWidget(const ContextOsApp());
      await tester.pump(const Duration(milliseconds: 100));

      // Verify 5-page pure black & white IntroSequenceScreen flow (Abhishek + skills + How-To-Test guide)
      expect(find.text('01 / 05'), findsOneWidget);
      expect(find.text('BUILDER & SKILLS'), findsOneWidget);
      expect(find.text('Abhishek'), findsOneWidget);
      expect(find.text('LangChain'), findsOneWidget);
      expect(find.text('ChromaDB'), findsOneWidget);
      expect(find.textContaining('University'), findsNothing);
      expect(find.textContaining('Hackathon'), findsNothing);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('02 / 05'), findsOneWidget);
      expect(find.text('HOW IT WAS BUILT'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('03 / 05'), findsOneWidget);
      expect(find.text('NAVIGATION GUIDE'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('04 / 05'), findsOneWidget);
      expect(find.text('REAL-WORLD IMPACT'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('05 / 05'), findsOneWidget);
      expect(find.text('HOW TO USE & TEST'), findsOneWidget);
      expect(find.text('Violent Shake (Like Snatching)'), findsOneWidget);
      expect(find.text('Copy Accident Situation Indoors'), findsOneWidget);
      await tester.tap(find.text('Enter ContextOS'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('ContextOS'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Testbed'), findsOneWidget);
      expect(find.text('Simulator'), findsOneWidget);
      expect(find.text('Benchmark'), findsOneWidget);
      expect(find.text('Motion Dial'), findsOneWidget);
      expect(find.text('Acoustic Orb'), findsOneWidget);

      // Replay Intro icon works and Skip exits immediately back to main shell
      await tester.tap(find.byTooltip('Project Intro'));
      await tester.pump();
      expect(find.text('01 / 05'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pump();
      expect(find.text('Live'), findsOneWidget);

      await tester.tap(find.text('Testbed'));
      await tester.pump();
      await tester.ensureVisible(find.text('Trusted Guardian'));
      await tester.pump();
      expect(find.text('Trusted Guardian'), findsOneWidget);
      expect(find.text('Background Guard (24/7)'), findsOneWidget);
      expect(find.text('Add Home Screen Widget'), findsOneWidget);
      expect(find.text('1091 Women'), findsNothing);
      expect(find.text('112 Emergency'), findsNothing);
      expect(find.text('Trigger Message SOS'), findsOneWidget);
      expect(find.text('0-Tap Live Alert Link (No API Key)'), findsOneWidget);
      expect(find.text('Copy Link'), findsOneWidget);

      // Save Guardian phone and verify Invite + Test + Auto-open switch appear without overflow
      final phoneField = find.widgetWithText(TextField, '+91 98XXXXXXXX');
      await tester.ensureVisible(phoneField);
      await tester.enterText(phoneField, '+919876543210');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Save'));
      await tester.pump();

      await tester.ensureVisible(find.text('Auto-open SMS app if OS blocks'));
      expect(find.text('Invite via SMS'), findsOneWidget);
      expect(find.text('Send Test Alert'), findsOneWidget);
      expect(find.text('Auto-open SMS app if OS blocks'), findsOneWidget);

      await tester.tap(find.text('Simulator'));
      await tester.pump();
      expect(find.text('Stage Overrides'), findsOneWidget);
      expect(find.text('Copy Accident Impact'), findsOneWidget);
      expect(find.text('Phone Snatch + Run'), findsOneWidget);

      await tester.tap(find.text('Benchmark'));
      await tester.pump();
      await tester.ensureVisible(
        find.text('https://www.linkedin.com/in/abhishek-231065266/'),
      );
      expect(find.text('made by ABHISHEK'), findsOneWidget);
      expect(
        find.text('https://www.linkedin.com/in/abhishek-231065266/'),
        findsOneWidget,
      );
      await tester.tap(
        find.text('https://www.linkedin.com/in/abhishek-231065266/'),
      );
      await tester.pump();

      expect(find.byIcon(Icons.sos_rounded), findsWidgets);

      // Live tab par Motion card tap -> MotionMonitorScreen
      await tester.tap(find.text('Live'));
      await tester.pump();
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pump();
      final motionCardTitle = find.text('Motion').last;
      await tester.ensureVisible(motionCardTitle);
      await tester.pump();
      await tester.tap(motionCardTitle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Motion & Impact'), findsOneWidget);
      expect(find.text('26+ SOS'), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Live tab par Acoustic & GPS card tap -> AcousticOrbScreen
      await tester.ensureVisible(find.text('Acoustic & GPS'));
      await tester.pump();
      await tester.tap(find.text('Acoustic & GPS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('dB'), findsOneWidget);
      expect(find.text('38 Quiet'), findsOneWidget);
      expect(find.text('Auto-SOS Scream Guard'), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    },
  );

  testWidgets(
    'Subsequent launches with intro already seen bypass Intro and open dashboard directly',
    (WidgetTester tester) async {
      await tester.pumpWidget(const ContextOsApp(showIntroOnStart: false));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('01 / 05'), findsNothing);
      expect(find.text('ContextOS'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget);
    },
  );
}
