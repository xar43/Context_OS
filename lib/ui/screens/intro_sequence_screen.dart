import 'package:flutter/material.dart';

/// 5-page pure Black (#000000) & White (#FFFFFF) first-install onboarding & field-test guide.
class IntroSequenceScreen extends StatefulWidget {
  static const String seenPrefKey = 'context_os_intro_seen_v1';

  final VoidCallback onComplete;

  const IntroSequenceScreen({super.key, required this.onComplete});

  @override
  State<IntroSequenceScreen> createState() => _IntroSequenceScreenState();
}

class _IntroSequenceScreenState extends State<IntroSequenceScreen> {
  static const int _totalPages = 5;
  final PageController _pageCtrl = PageController();
  int _pageIndex = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_pageIndex < _totalPages - 1) {
      _pageCtrl.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    } else {
      widget.onComplete();
    }
  }

  void _prev() {
    if (_pageIndex > 0) {
      _pageCtrl.previousPage(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 6),
              child: Column(
                children: [
                  Row(
                    children: List.generate(_totalPages, (i) {
                      final active = i <= _pageIndex;
                      final current = i == _pageIndex;
                      return Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          height: current ? 3.5 : 2.5,
                          margin: EdgeInsets.only(right: i < _totalPages - 1 ? 6 : 0),
                          decoration: BoxDecoration(
                            color: active
                                ? Colors.white
                                : const Color(0xFF232329),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 11),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF101014),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: const Color(0xFF282830)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 5,
                              height: 5,
                              decoration: const BoxDecoration(
                                color: Color(0xFF98B899),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '0${_pageIndex + 1} / 0$_totalPages',
                              style: const TextStyle(
                                color: Color(0xFFD6D6D6),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.3,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      InkWell(
                        onTap: widget.onComplete,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF111115),
                            border: Border.all(color: const Color(0xFF33333B)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Skip',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pageCtrl,
                onPageChanged: (idx) => setState(() => _pageIndex = idx),
                children: const [
                  _IntroIdentityPage(),
                  _ArchitecturePage(),
                  _NavigationGuidePage(),
                  _RealWorldImpactPage(),
                  _HowToTestPage(),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFF1A1A1A))),
              ),
              child: Row(
                children: [
                  Row(
                    children: List.generate(
                      _totalPages,
                      (i) => AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        margin: const EdgeInsets.only(right: 6),
                        width: i == _pageIndex ? 22 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i == _pageIndex
                              ? Colors.white
                              : const Color(0xFF363636),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (_pageIndex > 0)
                    OutlinedButton.icon(
                      onPressed: _prev,
                      icon: const Icon(Icons.arrow_back_rounded, size: 15),
                      label: const Text('Back'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Color(0xFF32323A)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _next,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 12,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _pageIndex == _totalPages - 1
                              ? 'Enter ContextOS'
                              : 'Next',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          _pageIndex == _totalPages - 1
                              ? Icons.bolt_rounded
                              : Icons.arrow_forward_rounded,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IntroPageFrame extends StatelessWidget {
  final String tag;
  final String title;
  final String subtitle;
  final List<Widget> children;

  const _IntroPageFrame({
    required this.tag,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tag,
            style: const TextStyle(
              color: Color(0xFF8C8C8C),
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.8,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.7,
              height: 1.12,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(
              color: Color(0xFFB8B8B8),
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }
}

// Page 1: Personal Intro + Complete Technical Skills Grid (pure monochrome)
class _IntroIdentityPage extends StatelessWidget {
  const _IntroIdentityPage();

  static const _skillGroups = <({String label, List<String> items})>[
    (
      label: 'PROGRAMMING LANGUAGES',
      items: ['Python', 'Dart', 'Java', 'JavaScript', 'C'],
    ),
    (
      label: 'AI / ML & NLP',
      items: [
        'Generative AI',
        'LLMs',
        'NLP',
        'RAG Pipelines',
        'Embeddings',
        'Prompt Engineering',
        'Data Preprocessing',
        'Model Evaluation',
      ],
    ),
    (
      label: 'AI FRAMEWORKS & VECTOR DBs',
      items: ['LangChain', 'LangGraph', 'OpenAI API', 'ChromaDB', 'Vector DBs'],
    ),
    (
      label: 'BACKEND & APIs',
      items: [
        'Node.js',
        'Express.js',
        'REST APIs',
        'Flask',
        'WebSockets',
        'JWT',
        'Postman',
      ],
    ),
    (
      label: 'DATABASES & CLOUD',
      items: [
        'MongoDB',
        'MySQL',
        'PostgreSQL',
        'Firebase',
        'Firestore',
        'AWS (Basics)',
      ],
    ),
    (
      label: 'MOBILE & DEV TOOLS',
      items: ['Flutter', 'Android Studio', 'Git', 'GitHub', 'VS Code'],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'BUILDER & SKILLS',
            style: TextStyle(
              color: Color(0xFF8C8C8C),
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.8,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.4),
                  color: const Color(0xFF0D0D0D),
                ),
                child: const Text(
                  'A',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Abhishek',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 27,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        height: 1.1,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'AI/ML Engineer · Generative AI · Flutter & Android',
                      style: TextStyle(
                        color: Color(0xFFB8B8B8),
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xFF0A0A0A),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF2B2B2B)),
            ),
            child: const Text(
              'Computer Science developer building LLM/RAG pipelines, backend services, and context-aware Flutter/Kotlin apps. FOSSASIA open-source contributor with 4 merged PRs (Badge Magic, PSLab) and internship experience at Hansraj Ventures, YBI Foundation & ACADEMIND.',
              style: TextStyle(
                color: Color(0xFFD0D0D0),
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'TECHNICAL SKILLS',
            style: TextStyle(
              color: Color(0xFF9E9E9E),
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 10),
          for (final group in _skillGroups) _SkillGroupBox(group: group),
          const SizedBox(height: 6),
          const Text(
            'Tanakpur, Uttarakhand · github.com/xar43 · linkedin.com/in/abhishek-231065266',
            style: TextStyle(
              color: Color(0xFF7A7A7A),
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SkillGroupBox extends StatelessWidget {
  final ({String label, List<String> items}) group;

  const _SkillGroupBox({required this.group});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFF080808),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF222222)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            group.label,
            style: const TextStyle(
              color: Color(0xFF8A8A8A),
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.3,
            ),
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final skill in group.items)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141414),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF2F2F2F)),
                  ),
                  child: Text(
                    skill,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// Page 2: Visual 3-Step Pipeline Architecture
class _ArchitecturePage extends StatelessWidget {
  const _ArchitecturePage();

  static const _layers =
      <({String step, String title, String stack, String desc})>[
        (
          step: '01',
          title: 'Native Kotlin Hardware Telemetry',
          stack: 'Power · Network · Motion · 8kHz Mic',
          desc:
              'Captures battery % & mA current ring-buffer, Wi-Fi/5G validation, linear G-force impact peaks, and RAM-only decibel levels over Android EventChannel.',
        ),
        (
          step: '02',
          title: 'Classifier & Priority P1–P5 Engine',
          stack: 'Sliding Window · Hysteresis · Feedback',
          desc:
              '5-sample smoothing prevents border flicker. PolicyEngine resolves P1 Distress > P2 Eco > P3 Commute > P4 Quiet > P5 Balanced and throttles HAL rates live.',
        ),
        (
          step: '03',
          title: 'Smart Sync & Dual SOS Bridge',
          stack: 'SmartSyncQueue · SIM SMS · ntfy Live GPS',
          desc:
              'Defers heavy background sync until Wi-Fi + charging return. On emergencies, fires parallel carrier SIM SMS and 0-tap ntfy Live GPS alerts.',
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return _IntroPageFrame(
      tag: 'HOW IT WAS BUILT',
      title: '3-Layer Hybrid\nArchitecture',
      subtitle:
          'Native Android hardware monitors closed-loop coupled with a deterministic Dart decision engine.',
      children: [
        for (int i = 0; i < _layers.length; i++) ...[
          _ArchitectureNodeCard(layer: _layers[i]),
          if (i < _layers.length - 1)
            const Padding(
              padding: EdgeInsets.only(left: 17, top: 2, bottom: 2),
              child: Row(
                children: [
                  Icon(
                    Icons.arrow_downward_rounded,
                    size: 16,
                    color: Color(0xFF6B6B6B),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Closed-loop stream & actuation',
                    style: TextStyle(color: Color(0xFF6B6B6B), fontSize: 10.5),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _ArchitectureNodeCard extends StatelessWidget {
  final ({String step, String title, String stack, String desc}) layer;

  const _ArchitectureNodeCard({required this.layer});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0A0A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2B2B2B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  layer.step,
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  layer.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            layer.stack,
            style: const TextStyle(
              color: Color(0xFFD6D6D6),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            layer.desc,
            style: const TextStyle(
              color: Color(0xFF9E9E9E),
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

// Page 3: Navigation & Screen Map
class _NavigationGuidePage extends StatelessWidget {
  const _NavigationGuidePage();

  static const _screens =
      <({String badge, IconData icon, String title, String desc, String? tip})>[
        (
          badge: 'TAB 1',
          icon: Icons.radar_rounded,
          title: 'Live Dashboard',
          desc:
              'Displays current Priority mode (P1–P5), active context matrix, and real-time hardware waveforms.',
          tip:
              'Tap Acoustic & GPS -> 3D Particle Sphere  ·  Tap Motion -> 96-Spoke Dial',
        ),
        (
          badge: 'TAB 2',
          icon: Icons.tune_rounded,
          title: 'Testbed & Guardian',
          desc:
              'Save Guardian phone, share your 0-Tap Live Alert Link, flush deferred uploads, test haptics, or send test alerts.',
          tip: null,
        ),
        (
          badge: 'TAB 3',
          icon: Icons.science_outlined,
          title: 'Policy Simulator',
          desc:
              'Override Battery %, Sound dB, Shake m/s2 (0–35) & Network presets to verify priority rules at 0ms latency.',
          tip: null,
        ),
        (
          badge: 'TAB 4',
          icon: Icons.speed_rounded,
          title: '30s A/B Benchmark',
          desc:
              'Compares 15s Baseline (60Hz) against 15s ContextOS Eco and plots real wakeups, battery drain & MB deferred.',
          tip: null,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return _IntroPageFrame(
      tag: 'NAVIGATION GUIDE',
      title: 'Where Everything\nLives in the App',
      subtitle:
          'Switch across 4 bottom tabs, or tap telemetry cards on Live for dedicated interactive monitors.',
      children: [
        for (final item in _screens) _NavGuideCard(item: item),
      ],
    );
  }
}

class _NavGuideCard extends StatelessWidget {
  final ({String badge, IconData icon, String title, String desc, String? tip})
  item;

  const _NavGuideCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0A0A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF292929)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(item.icon, color: Colors.white, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF171717),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0xFF333333)),
                ),
                child: Text(
                  item.badge,
                  style: const TextStyle(
                    color: Color(0xFFD0D0D0),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item.desc,
            style: const TextStyle(
              color: Color(0xFFA6A6A6),
              fontSize: 12,
              height: 1.38,
            ),
          ),
          if (item.tip != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF141414),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFF2D2D2D)),
              ),
              child: Text(
                item.tip!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// Page 4: Real-World Problems & Threshold Proof Cards
class _RealWorldImpactPage extends StatelessWidget {
  const _RealWorldImpactPage();

  static const _impacts =
      <({String metric, String unit, String problem, String solution})>[
        (
          metric: '26+',
          unit: 'm/s2',
          problem: 'Accidents, Hard Falls & Phone Snatching',
          solution:
              'Triggers 5s haptic cancel guard, dims into pure black Stealth mode, and sends automated GPS SOS alerts immediately.',
        ),
        (
          metric: '82.5',
          unit: 'dB · 1.5s',
          problem: 'Vocal Distress & Hands-Free Emergencies',
          solution:
              'Detects sustained scream spikes cleanly in RAM with zero audio recording, dispatching alerts even if screen cannot be touched.',
        ),
        (
          metric: '<=15',
          unit: '% BAT',
          problem: 'Battery Drain & Unstable Network Zones',
          solution:
              'Survival Eco shifts UI to #000000 OLED black, slows HAL sensor polling, and holds heavy uploads until Wi-Fi + charging.',
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return _IntroPageFrame(
      tag: 'REAL-WORLD IMPACT',
      title: 'Built for Real\nMobile Situations',
      subtitle:
          'Solves real safety and resource-exhaustion failures without cloud bloat or manual micromanagement.',
      children: [
        for (final card in _impacts) _ImpactMetricCard(card: card),
      ],
    );
  }
}

class _ImpactMetricCard extends StatelessWidget {
  final ({String metric, String unit, String problem, String solution}) card;

  const _ImpactMetricCard({required this.card});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0A0A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2B2B2B)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 64,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF141414),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0xFF383838)),
            ),
            child: Column(
              children: [
                Text(
                  card.metric,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  card.unit,
                  style: const TextStyle(
                    color: Color(0xFF969696),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.problem,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  card.solution,
                  style: const TextStyle(
                    color: Color(0xFFA6A6A6),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Page 5: Interactive How-To-Use & Real/Safe Accident Testing Guide
class _HowToTestPage extends StatelessWidget {
  const _HowToTestPage();

  static const _setupSteps = <(String step, String label)>[
    ('1', 'Allow Mic & GPS'),
    ('2', 'Save Guardian'),
    ('3', 'Guard & Widget ON'),
  ];

  static const _scenarios =
      <
        ({
          IconData icon,
          String tag,
          Color accent,
          String title,
          String body,
        })
      >[
        (
          icon: Icons.vibration_rounded,
          tag: 'SHAKE · 26+ m/s²',
          accent: Color(0xFFC98A4B),
          title: 'Violent Shake (Like Snatching)',
          body:
              'Hold your phone firmly and whip-shake sharply back & forth. Spikes >=26 m/s² turn the Motion Dial crimson and start the 5s SOS countdown.',
        ),
        (
          icon: Icons.south_rounded,
          tag: 'DROP · SOFT BED',
          accent: Color(0xFFF4F4F0),
          title: 'Phone Drop / Crash Simulation',
          body:
              'Lightly drop onto a soft bed or pillow (never a hard floor!) to generate a real free-fall + impact spike and verify hands-free accident detection.',
        ),
        (
          icon: Icons.graphic_eq_rounded,
          tag: 'VOICE · >85 dB',
          accent: Color(0xFFC84B4B),
          title: 'Scream / Loud Distress Cry',
          body:
              'Open Live -> Acoustic Orb and shout or clap steadily for 1.5s+ (>82.5 dB). Watch the 3D dot orb bloom crimson and arm Auto-SOS.',
        ),
        (
          icon: Icons.science_rounded,
          tag: 'COPY · 1-TAP SAFE',
          accent: Color(0xFF98B899),
          title: 'Copy Accident Situation Indoors',
          body:
              'Want zero physical risk? Go to Simulator (Tab 3) and tap "Copy Accident Impact" (29 m/s² + 89 dB) to test the full P1 SOS & alert pipeline safely.',
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return _IntroPageFrame(
      tag: 'HOW TO USE & TEST',
      title: 'Try Live Triggers &\nAccident Copies',
      subtitle:
          'Test real sensors safely in your hand or copy an accident situation indoors in one tap.',
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF0C0C10),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: const Color(0xFF282832)),
          ),
          child: Row(
            children: [
              for (int i = 0; i < _setupSteps.length; i++) ...[
                if (i > 0)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 14,
                      color: Color(0xFF5A5A66),
                    ),
                  ),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1A22),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF98B899)),
                        ),
                        child: Text(
                          _setupSteps[i].$1,
                          style: const TextStyle(
                            color: Color(0xFF98B899),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          _setupSteps[i].$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFE6E6E2),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        for (final item in _scenarios)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xFF0B0B0E),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF282832)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFF14141A),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: item.accent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Icon(item.icon, size: 19, color: item.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF15151B),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: item.accent.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          item.tag,
                          style: TextStyle(
                            color: item.accent,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.body,
                        style: const TextStyle(
                          color: Color(0xFFA6A6AE),
                          fontSize: 11.8,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: const Color(0xFF111116),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF2D392E)),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.shield_outlined,
                size: 16,
                color: Color(0xFF98B899),
              ),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Demo Safe: A 5-second haptic countdown lets you tap Cancel before any SMS or ntfy Live GPS alert fires.',
                  style: TextStyle(
                    color: Color(0xFFD2DDD2),
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
