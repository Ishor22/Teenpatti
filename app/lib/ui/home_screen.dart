import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Card, Table;

import '../core/cards.dart';
import '../core/practice_chips.dart';
import '../game/practice_controller.dart';
import '../settings.dart';
import 'playing_card.dart';
import 'settings_screen.dart';
import 'table_painters.dart';
import 'table_screen.dart';
import 'theme.dart';

/// Home in landscape: the logo and three fanned cards on the left, the main actions on the right.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, required this.settings});
  final KeyValueStore store;
  final AppSettings settings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  PracticeChips? _chips;
  late final GameSetup _setup = GameSetup.load(widget.store);

  @override
  void initState() {
    super.initState();
    unawaited(lockLandscape());
    _load();
  }

  Future<void> _load() async {
    final chips = await PracticeChips.load(widget.store);
    if (mounted) setState(() => _chips = chips);
  }

  Future<void> _play() async {
    final chips = await PracticeChips.load(widget.store);
    if (!mounted) return;
    final controller = PracticeController(chips: chips, botCount: _setup.botCount, onPlayerWon: () => widget.settings.haptic(strong: true));
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TableScreen(controller: controller, settings: widget.settings),
      ),
    );
    controller.dispose();
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final balance = _chips?.balance ?? PracticeChips.startingBalance;
    return Scaffold(
      backgroundColor: TpColors.background,
      body: Stack(
        children: [
          const Positioned.fill(child: CustomPaint(painter: RoomPainter())),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, c) {
                final h = c.maxHeight;
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: c.maxWidth * 0.05, vertical: h * 0.04),
                  child: Row(
                    children: [
                      // Left: logo and fanned cards.
                      Expanded(
                        flex: 5,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              height: h * 0.42,
                              width: h * 0.7,
                              child: Stack(
                                alignment: Alignment.bottomLeft,
                                children: [
                                  Positioned(
                                    left: h * 0.02,
                                    bottom: h * 0.02,
                                    child: Transform.rotate(
                                      angle: -0.22,
                                      child: PlayingCard(card: const Card(14, 0), width: h * 0.25),
                                    ),
                                  ),
                                  Positioned(
                                    left: h * 0.2,
                                    bottom: h * 0.0,
                                    child: Transform.rotate(
                                      angle: 0.0,
                                      child: PlayingCard(card: const Card(13, 1), width: h * 0.27),
                                    ),
                                  ),
                                  Positioned(
                                    right: h * 0.02,
                                    bottom: h * 0.02,
                                    child: Transform.rotate(
                                      angle: 0.22,
                                      child: PlayingCard(card: const Card(12, 2), width: h * 0.25),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(height: h * 0.03),
                            Text(
                              'TEEN PATTI',
                              style: TextStyle(
                                fontSize: h * 0.13,
                                fontWeight: FontWeight.w900,
                                letterSpacing: h * 0.01,
                                height: 1,
                                color: TpColors.gold,
                                shadows: const [Shadow(blurRadius: 14, color: Color(0x88FFD166))],
                              ),
                            ),
                            SizedBox(height: h * 0.02),
                            Text(
                              'Three cards. One table.',
                              style: TextStyle(color: TpColors.muted, fontSize: h * 0.05),
                            ),
                            SizedBox(height: h * 0.02),
                            Text(
                              'Practice chips  $balance',
                              style: TextStyle(color: TpColors.text, fontWeight: FontWeight.w800, fontSize: h * 0.05),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: c.maxWidth * 0.03),
                      // Right: actions.
                      Expanded(
                        flex: 4,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _BotCountSelector(
                              value: _setup.botCount,
                              height: h * 0.15,
                              onChanged: (bots) {
                                widget.settings.play(Sfx.tap);
                                unawaited(_setup.setBotCount(bots));
                                setState(() {});
                              },
                            ),
                            SizedBox(height: h * 0.025),
                            _MenuButton(
                              key: const ValueKey('play-button'),
                              label: 'PLAY',
                              sub: 'Practice against ${_setup.botCount} ${_setup.botCount == 1 ? 'bot' : 'bots'}',
                              color: TpColors.green,
                              icon: Icons.play_arrow_rounded,
                              height: h * 0.17,
                              onTap: _play,
                              primary: true,
                            ),
                            SizedBox(height: h * 0.03),
                            Row(
                              children: [
                                Expanded(
                                  child: _MenuButton(
                                    label: 'How to play',
                                    sub: 'Rules',
                                    color: TpColors.blue,
                                    icon: Icons.menu_book_rounded,
                                    height: h * 0.14,
                                    onTap: () => Navigator.of(context).pushNamed('/how-to-play'),
                                  ),
                                ),
                                SizedBox(width: h * 0.03),
                                Expanded(
                                  child: _MenuButton(
                                    label: 'Settings',
                                    sub: 'Sound and chips',
                                    color: TpColors.orange,
                                    icon: Icons.settings_rounded,
                                    height: h * 0.14,
                                    onTap: () => Navigator.of(context)
                                        .push(
                                          MaterialPageRoute(
                                            builder: (_) => SettingsScreen(settings: widget.settings, store: widget.store),
                                          ),
                                        )
                                        .then((_) => _load()),
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: h * 0.025),
                            _MenuButton(
                              label: 'About',
                              sub: 'Version 1.0.0 · Offline',
                              color: TpColors.grey,
                              icon: Icons.info_outline_rounded,
                              height: h * 0.11,
                              onTap: () => Navigator.of(context).pushNamed('/about'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A large home button with an icon, a title and a subtitle. The primary button is the biggest.
class _MenuButton extends StatefulWidget {
  const _MenuButton({
    super.key,
    required this.label,
    required this.sub,
    required this.color,
    required this.icon,
    required this.height,
    required this.onTap,
    this.primary = false,
  });
  final String label;
  final String sub;
  final Color color;
  final IconData icon;
  final double height;
  final VoidCallback onTap;
  final bool primary;

  @override
  State<_MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends State<_MenuButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 90),
        child: Container(
          height: widget.height,
          padding: EdgeInsets.symmetric(horizontal: widget.height * 0.25),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.height * 0.22),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color.lerp(widget.color, Colors.white, 0.2)!, widget.color],
            ),
            border: Border.all(color: const Color(0x99FFD166), width: 1.2),
            boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 5))],
          ),
          child: Row(
            children: [
              Icon(widget.icon, color: Colors.white, size: widget.height * (widget.primary ? 0.42 : 0.34)),
              SizedBox(width: widget.height * 0.2),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.label,
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: widget.height * (widget.primary ? 0.3 : 0.22)),
                      ),
                      Text(
                        widget.sub,
                        style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: widget.height * 0.12),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Number of Bots: four choices, 1 to 4 bots (2 to 5 players including you). The choice is saved.
class _BotCountSelector extends StatelessWidget {
  const _BotCountSelector({required this.value, required this.height, required this.onChanged});
  final int value;
  final double height;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Number of Bots',
          style: TextStyle(color: TpColors.gold, fontWeight: FontWeight.w900, fontSize: height * 0.2, letterSpacing: 0.5),
        ),
        SizedBox(height: height * 0.06),
        Row(
          children: [
            for (var bots = GameSetup.minBots; bots <= GameSetup.maxBots; bots++) ...[
              if (bots > GameSetup.minBots) SizedBox(width: height * 0.08),
              Expanded(
                child: _BotChoice(bots: bots, selected: bots == value, height: height * 0.68, onTap: () => onChanged(bots)),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _BotChoice extends StatelessWidget {
  const _BotChoice({required this.bots, required this.selected, required this.height, required this.onTap});
  final int bots;
  final bool selected;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = bots == 1 ? '1 Bot' : '$bots Bots';
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, ${bots + 1} players total',
      child: GestureDetector(
        key: ValueKey('bots-$bots'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: height,
          decoration: BoxDecoration(
            color: selected ? TpColors.gold : const Color(0x33000000),
            borderRadius: BorderRadius.circular(height * 0.28),
            border: Border.all(color: selected ? TpColors.gold : const Color(0x88FFD166), width: selected ? 2 : 1.2),
            boxShadow: selected ? [BoxShadow(color: TpColors.gold.withValues(alpha: 0.45), blurRadius: 10)] : null,
          ),
          padding: EdgeInsets.symmetric(horizontal: height * 0.1),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: height * 0.36, fontWeight: FontWeight.w900, color: selected ? const Color(0xFF2A1438) : Colors.white),
                ),
                Text(
                  '${bots + 1} players',
                  style: TextStyle(fontSize: height * 0.22, fontWeight: FontWeight.w700, color: selected ? const Color(0xAA2A1438) : TpColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
