import 'package:flutter/material.dart';

import '../core/practice_chips.dart';
import '../game/practice_controller.dart';
import '../settings.dart';
import 'settings_screen.dart';
import 'table_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Home: logo, Play, Settings, How to Play and About.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, required this.settings});
  final KeyValueStore store;
  final AppSettings settings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  PracticeChips? _chips;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final chips = await PracticeChips.load(widget.store);
    if (mounted) setState(() => _chips = chips);
  }

  Future<void> _play() async {
    final chips = await PracticeChips.load(widget.store);
    if (!mounted) return;
    final controller = PracticeController(
      chips: chips,
      onPlayerWon: () => widget.settings.haptic(strong: true),
    );
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TableScreen(controller: controller, settings: widget.settings),
    ));
    controller.dispose();
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final balance = _chips?.balance ?? PracticeChips.startingBalance;
    return Scaffold(
      body: SafeArea(
        child: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(center: Alignment(0, -0.4), radius: 1.1, colors: [Color(0xFF4A0D14), TpColors.background]),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(
              children: [
                const SizedBox(height: 36),
                const _Logo(),
                const SizedBox(height: 14),
                const Text('Three cards. One table.', style: TextStyle(color: TpColors.muted, fontSize: 16)),
                const SizedBox(height: 10),
                Text('Practice chips: $balance', style: const TextStyle(color: TpColors.gold, fontWeight: FontWeight.w800, fontSize: 16)),
                const Spacer(),
                TpButton(label: 'Play', color: TpColors.green, icon: Icons.play_arrow, onPressed: _play),
                const SizedBox(height: 12),
                TpButton(
                  label: 'How to play',
                  color: TpColors.blue,
                  icon: Icons.menu_book,
                  onPressed: () => Navigator.of(context).pushNamed('/how-to-play'),
                ),
                const SizedBox(height: 12),
                TpButton(
                  label: 'Settings',
                  color: TpColors.orange,
                  icon: Icons.settings,
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => SettingsScreen(settings: widget.settings)))
                      .then((_) => _load()),
                ),
                const SizedBox(height: 12),
                TpButton(
                  label: 'About',
                  color: TpColors.grey,
                  icon: Icons.info_outline,
                  onPressed: () => Navigator.of(context).pushNamed('/about'),
                ),
                const SizedBox(height: 16),
                const Text('Version 1.0.0 · Offline · Virtual chips only', style: TextStyle(color: TpColors.muted, fontSize: 12)),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 110,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.rotate(angle: -0.25, child: const PlayingCard(card: null, width: 62)),
              Transform.rotate(angle: 0.25, child: const PlayingCard(card: null, width: 62)),
              const PlayingCard(width: 66, card: null),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text('TEEN PATTI',
            style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 2, color: TpColors.gold)),
      ],
    );
  }
}
