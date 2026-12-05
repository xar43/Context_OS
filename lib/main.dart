import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'engine/context_os_controller.dart';
import 'models/context_models.dart';
import 'theme/context_theme.dart';
import 'ui/context_shell.dart';
import 'ui/screens/intro_sequence_screen.dart';

Future<void> main() async {
  // Kotlin channels aur SharedPreferences bind karne se pehle Flutter engine ready karo
  WidgetsFlutterBinding.ensureInitialized();
  var showIntroOnStart = true;
  try {
    final seen = await SharedPreferencesAsync().getBool(
      IntroSequenceScreen.seenPrefKey,
    );
    showIntroOnStart = !(seen ?? false);
  } catch (_) {
    showIntroOnStart = true;
  }
  runApp(ContextOsApp(showIntroOnStart: showIntroOnStart));
}

// Root App Widget: Active ExecutionPolicy ke hisaab se live Material 3 / OLED Black Theme badalta hai
class ContextOsApp extends StatefulWidget {
  final bool showIntroOnStart;

  const ContextOsApp({super.key, this.showIntroOnStart = true});

  @override
  State<ContextOsApp> createState() => _ContextOsAppState();
}

class _ContextOsAppState extends State<ContextOsApp> {
  final ContextOsController _controller = ContextOsController();
  late bool _showIntro = widget.showIntroOnStart;

  @override
  void initState() {
    super.initState();
    // Saved Smart Sync Queue, SOS Logs aur Kotlin EventChannel stream start karo
    _controller.sosController.addListener(_dismissIntroOnUrgentSos);
    _controller.init();
  }

  void _dismissIntroOnUrgentSos() {
    if (_showIntro && _controller.sosController.isDistressRunning && mounted) {
      _completeIntro();
    }
  }

  Future<void> _completeIntro() async {
    if (mounted) {
      setState(() => _showIntro = false);
    }
    try {
      await SharedPreferencesAsync().setBool(
        IntroSequenceScreen.seenPrefKey,
        true,
      );
    } catch (_) {
      // Safe fallback in test environment
    }
  }

  @override
  void dispose() {
    _controller.sosController.removeListener(_dismissIntroOnUrgentSos);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ExecutionPolicy>(
      valueListenable: _controller.policyNotifier,
      builder: (context, policy, _) {
        return MaterialApp(
          title: 'ContextOS',
          debugShowCheckedModeBanner: false,
          theme: ContextTheme.buildFor(policy),
          home: _showIntro
              ? IntroSequenceScreen(onComplete: _completeIntro)
              : ContextShell(
                  controller: _controller,
                  onReplayIntro: () => setState(() => _showIntro = true),
                ),
        );
      },
    );
  }
}
