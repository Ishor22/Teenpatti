import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Card, Table;

import '../core/cards.dart';
import '../core/practice_chips.dart';
import '../game/practice_controller.dart';
import '../settings.dart';
import 'format.dart';
import 'playing_card.dart';
import 'settings_screen.dart';
import 'table_painters.dart';
import 'table_screen.dart';
import 'theme.dart';

/// The lobby, in landscape: a top bar (player, practice chips, title, menu icons), a row of mode cards with
/// Classic Teen Patti featured in the middle, and a dock of extra features along the bottom.
///
/// Classic Teen Patti is the playable mode. The other cards and dock tiles are marked Coming soon and only
/// explain that; the app never goes online.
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

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(settings: widget.settings, store: widget.store),
      ),
    );
    await _load();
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
                // One unit for every size, limited by height and by width, so the lobby fits any landscape screen.
                final u = c.maxHeight < c.maxWidth / 2.32 ? c.maxHeight : c.maxWidth / 2.32;
                return Padding(
                  padding: EdgeInsets.fromLTRB(c.maxWidth * 0.025, u * 0.025, c.maxWidth * 0.025, u * 0.025),
                  child: Column(
                    children: [
                      SizedBox(height: u * 0.15, child: _topBar(u, balance)),
                      Expanded(
                        child: Center(
                          // Classic Teen Patti is the one playable mode, so it gets the whole stage.
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final cu = math.min(box.maxWidth * 0.78, box.maxHeight / 0.6 * 0.94);
                              return SizedBox(
                                height: cu * 0.6,
                                child: _ClassicCard(
                                  u: cu,
                                  setup: _setup,
                                  onBots: (bots) {
                                    widget.settings.play(Sfx.tap);
                                    unawaited(_setup.setBotCount(bots));
                                    setState(() {});
                                  },
                                  onPlay: _play,
                                ),
                              );
                            },
                          ),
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

  Widget _topBar(double u, int balance) {
    final h = u * 0.15;
    return Row(
      children: [
        _ProfileBadge(height: h * 0.86),
        SizedBox(width: u * 0.03),
        Semantics(
          label: 'Practice chips ${formatChips(balance)}',
          excludeSemantics: true,
          child: _Pill(
            height: h * 0.6,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChipIcon(size: h * 0.5),
                SizedBox(width: h * 0.12),
                Text(
                  formatChips(balance),
                  key: const ValueKey('chip-balance'),
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: h * 0.3, color: Colors.white, fontFeatures: tabularFigures),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('TEEN PATTI', style: tpDisplay(u * 0.085, spacing: u * 0.006)),
            ),
          ),
        ),
        _RoundIcon(
          icon: Icons.menu_book_rounded,
          tooltip: 'How to play',
          size: h * 0.72,
          onTap: () => Navigator.of(context).pushNamed('/how-to-play'),
        ),
        SizedBox(width: u * 0.015),
        _RoundIcon(icon: Icons.info_outline_rounded, tooltip: 'About', size: h * 0.72, onTap: () => Navigator.of(context).pushNamed('/about')),
        SizedBox(width: u * 0.015),
        _RoundIcon(icon: Icons.settings_rounded, tooltip: 'Settings', size: h * 0.72, onTap: _openSettings),
      ],
    );
  }
}

/// The player's badge: a plain avatar (no photo) and "Offline practice".
class _ProfileBadge extends StatelessWidget {
  const _ProfileBadge({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: EdgeInsets.only(right: height * 0.35),
      decoration: BoxDecoration(
        color: const Color(0xAA1C0714),
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: const Color(0x99F5D061)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: height,
            height: height,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: goldGradient,
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
            ),
            padding: EdgeInsets.all(height * 0.06),
            child: Container(
              decoration: const BoxDecoration(shape: BoxShape.circle, color: TpColors.plum),
              child: Icon(Icons.person_rounded, color: TpColors.goldBright, size: height * 0.62),
            ),
          ),
          SizedBox(width: height * 0.2),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Player',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: height * 0.3, color: Colors.white),
              ),
              Text(
                'Offline practice',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: height * 0.22, color: TpColors.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: EdgeInsets.symmetric(horizontal: height * 0.3),
      decoration: BoxDecoration(
        color: const Color(0xCC1C0714),
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: const Color(0xCCF5D061), width: 1.4),
      ),
      child: child,
    );
  }
}

/// A round gold-rimmed icon button. Locked buttons show a small padlock.
class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.tooltip, required this.size, required this.onTap});
  final IconData icon;
  final String tooltip;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                GoldFrame(
                  radius: size * 0.28,
                  thickness: 1.6,
                  fill: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8C1F3A), Color(0xFF4A0E22)]),
                  child: Center(
                    child: Icon(icon, color: TpColors.goldBright, size: size * 0.55),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The featured, playable card: three aces, the Number of Bots choice and PLAY NOW.
class _ClassicCard extends StatelessWidget {
  const _ClassicCard({required this.u, required this.setup, required this.onBots, required this.onPlay});
  final double u;
  final GameSetup setup;
  final ValueChanged<int> onBots;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final width = u * 1.0;
    final cardW = u * 0.105;
    final bots = setup.botCount;
    return SizedBox(
      width: width,
      child: GoldFrame(
        radius: u * 0.04,
        thickness: 3,
        glow: true,
        fill: const RadialGradient(center: Alignment(0, -0.3), radius: 1.1, colors: [Color(0xFFB3172B), Color(0xFF6E0A1C), Color(0xFF3A0610)]),
        padding: EdgeInsets.fromLTRB(u * 0.035, u * 0.02, u * 0.035, u * 0.03),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('CLASSIC TEEN PATTI', style: tpDisplay(u * 0.055, spacing: 1)),
            ),
            SizedBox(height: u * 0.012),
            Expanded(
              child: Row(
                children: [
                  // Three aces, fanned.
                  SizedBox(
                    width: cardW * 2.6,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.translate(
                          offset: Offset(-cardW * 0.62, cardW * 0.08),
                          child: Transform.rotate(
                            angle: -0.25,
                            child: PlayingCard(card: const Card(14, 0), width: cardW),
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(cardW * 0.62, cardW * 0.08),
                          child: Transform.rotate(
                            angle: 0.25,
                            child: PlayingCard(card: const Card(14, 3), width: cardW),
                          ),
                        ),
                        PlayingCard(card: const Card(14, 1), width: cardW),
                      ],
                    ),
                  ),
                  SizedBox(width: u * 0.025),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Number of Bots',
                          style: TextStyle(color: TpColors.goldBright, fontWeight: FontWeight.w900, fontSize: u * 0.036),
                        ),
                        SizedBox(height: u * 0.01),
                        Row(
                          children: [
                            for (var n = GameSetup.minBots; n <= GameSetup.maxBots; n++) ...[
                              if (n > GameSetup.minBots) SizedBox(width: u * 0.012),
                              Expanded(
                                child: _BotChoice(bots: n, selected: n == bots, height: u * 0.095, onTap: () => onBots(n)),
                              ),
                            ],
                          ],
                        ),
                        SizedBox(height: u * 0.012),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Practice against $bots ${bots == 1 ? 'bot' : 'bots'}',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: u * 0.034),
                          ),
                        ),
                        Row(
                          children: [
                            Text(
                              'Boot ',
                              style: TextStyle(color: TpColors.muted, fontWeight: FontWeight.w700, fontSize: u * 0.03),
                            ),
                            ChipIcon(size: u * 0.03),
                            Text(
                              ' ${GameConfig.boot}  ·  ${bots + 1} players',
                              style: TextStyle(color: TpColors.muted, fontWeight: FontWeight.w700, fontSize: u * 0.03),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: u * 0.015),
            _PlayNowButton(height: u * 0.11, width: width * 0.62, onTap: onPlay),
          ],
        ),
      ),
    );
  }
}

class _PlayNowButton extends StatefulWidget {
  const _PlayNowButton({required this.height, required this.width, required this.onTap});
  final double height;
  final double width;
  final VoidCallback onTap;

  @override
  State<_PlayNowButton> createState() => _PlayNowButtonState();
}

class _PlayNowButtonState extends State<_PlayNowButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    return Semantics(
      button: true,
      label: 'PLAY NOW',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('play-button'),
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) {
          setState(() => _down = false);
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: const Duration(milliseconds: 90),
          child: Container(
            width: widget.width,
            height: h,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: goldGradient,
              borderRadius: BorderRadius.circular(h / 2),
              border: Border.all(color: const Color(0xFFFFF6D6), width: 1.5),
              boxShadow: const [
                BoxShadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 4)),
                BoxShadow(color: Color(0x66F5D061), blurRadius: 16),
              ],
            ),
            child: Text(
              'PLAY NOW',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: h * 0.42, color: const Color(0xFF4A1A06), letterSpacing: 1),
            ),
          ),
        ),
      ),
    );
  }
}

/// One bot-count choice. The spoken label keeps the full meaning: "2 Bots, 3 players total".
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
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('bots-$bots'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: height,
          decoration: BoxDecoration(
            gradient: selected ? goldGradient : null,
            color: selected ? null : const Color(0x55000000),
            borderRadius: BorderRadius.circular(height * 0.3),
            border: Border.all(color: selected ? const Color(0xFFFFF6D6) : const Color(0x99F5D061), width: selected ? 1.6 : 1),
            boxShadow: selected ? [BoxShadow(color: TpColors.goldBright.withValues(alpha: 0.5), blurRadius: 8)] : null,
          ),
          padding: EdgeInsets.symmetric(horizontal: height * 0.08),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: height * 0.36, fontWeight: FontWeight.w900, color: selected ? const Color(0xFF4A1A06) : Colors.white),
                ),
                Text(
                  '${bots + 1} players',
                  style: TextStyle(fontSize: height * 0.24, fontWeight: FontWeight.w700, color: selected ? const Color(0xAA4A1A06) : TpColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
