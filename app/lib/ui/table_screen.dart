import 'dart:async';

import 'package:flutter/material.dart' hide Card, Table;

import '../core/cards.dart';
import '../core/table.dart';
import '../game/practice_controller.dart';
import '../settings.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Offline practice table: five seats (you at the bottom), pot and boot, actions and Game Result.
class TableScreen extends StatefulWidget {
  const TableScreen({super.key, required this.controller, required this.settings});
  final PracticeController controller;
  final AppSettings settings;

  @override
  State<TableScreen> createState() => _TableScreenState();
}

/// Fractions of the table area for visual slots, clockwise from the bottom: you, left, top-left, top-right, right.
const List<Offset> _slotCentres = [
  Offset(0.50, 0.80),
  Offset(0.10, 0.50),
  Offset(0.25, 0.19),
  Offset(0.75, 0.19),
  Offset(0.90, 0.50),
];
const Offset _potCentre = Offset(0.5, 0.47);

class _Flight {
  _Flight(this.id, this.from, this.to, this.isWin);
  final int id;
  final Offset from;
  final Offset to;
  final bool isWin;
}

class _TableScreenState extends State<TableScreen> with TickerProviderStateMixin {
  int _nextFlightId = 0;
  final List<_Flight> _flights = [];
  final Map<String, int> _lastContributed = {};
  int _dealRound = -1;
  bool _cardsVisible = false;
  Timer? _dealTimer;
  bool _leaving = false;
  bool _flownResult = false;

  PracticeController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    widget.controller.onRoundDealt = () => widget.settings.play(Sfx.deal);
    widget.controller.start();
    widget.settings.startMusic();
  }

  @override
  void dispose() {
    _dealTimer?.cancel();
    widget.controller.removeListener(_onChanged);
    widget.controller.onRoundDealt = null;
    super.dispose();
  }

  void _onChanged() {
    final t = c.table;
    if (t == null) {
      if (mounted) setState(() {});
      return;
    }
    if (t.phase == TablePhase.playing && t.roundNumber != _dealRound) {
      _dealRound = t.roundNumber;
      _lastContributed.clear();
      _flownResult = false;
      _cardsVisible = false;
      _dealTimer?.cancel();
      _dealTimer = Timer(const Duration(milliseconds: 150), () {
        if (mounted) setState(() => _cardsVisible = true);
      });
    }
    // Chips flying from a player into the pot whenever their contribution grows.
    final size = _lastSize;
    if (size != null && t.phase == TablePhase.playing) {
      for (final s in t.seats.whereType<Seat>()) {
        final before = _lastContributed[s.playerId] ?? 0;
        if (s.contributed > before) {
          _spawn(_centreOf(s.index, size), _potPx(size), false);
        }
        _lastContributed[s.playerId] = s.contributed;
      }
    }
    if (t.phase == TablePhase.roundOver && t.lastResult != null && !_flownResult && size != null) {
      _flownResult = true;
      for (final w in t.lastResult!.winners) {
        _spawn(_potPx(size), _centreOf(w.seat, size), true);
      }
      widget.settings.haptic(strong: true);
      widget.settings.play(Sfx.win);
    }
    if (t.phase == TablePhase.playing && t.turnSeat == t.seatOf(PracticeController.youId)?.index) {
      widget.settings.play(Sfx.turn);
    }
    if (mounted) setState(() {});
  }

  Size? _lastSize;

  int _slotOf(int seatIndex) {
    final you = c.table?.seatOf(PracticeController.youId)?.index ?? 0;
    return (seatIndex - you + 5) % 5;
  }

  Offset _centreOf(int seatIndex, Size size) {
    final f = _slotCentres[_slotOf(seatIndex)];
    return Offset(f.dx * size.width, f.dy * size.height);
  }

  Offset _potPx(Size size) => Offset(_potCentre.dx * size.width, _potCentre.dy * size.height);

  void _spawn(Offset from, Offset to, bool isWin) {
    setState(() {
      _flights.add(_Flight(_nextFlightId++, from, to, isWin));
    });
    widget.settings.play(Sfx.chip);
  }

  void _act(ActionType type, {int amount = 0}) {
    final error = c.act(type, amount: amount);
    if (error != null) {
      _toast(error);
    } else {
      widget.settings.haptic();
      if (type == ActionType.pack) widget.settings.play(Sfx.pack);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 2),
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TpColors.panel,
        title: const Text('Leave the table?'),
        content: const Text('Chips already in this round\'s pot are forfeited, like packing. Your remaining chips are saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep playing')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
        ],
      ),
    );
    if (leave == true) await _leaveNow();
  }

  Future<void> _leaveNow() async {
    if (_leaving) return;
    _leaving = true;
    _dealTimer?.cancel();
    await c.leave();
    if (mounted) Navigator.of(context).pop();
  }

  void _openRaise() {
    final t = c.table;
    if (t == null) return;
    final stake = t.stake;
    final options = <int>{stake + t.config.boot, stake * 2, t.config.maxStake}
        .where((v) => v > stake && v <= t.config.maxStake && v <= c.youChips)
        .toList()
      ..sort();
    if (options.isEmpty) {
      _toast('No raise is possible right now.');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: TpColors.panel,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Raise the stake (now $stake)', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              for (final v in options) ...[
                TpButton(
                  label: 'Raise to $v',
                  color: TpColors.orange,
                  icon: Icons.trending_up,
                  onPressed: () {
                    Navigator.pop(ctx);
                    _act(ActionType.raise, amount: v);
                  },
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = c.table;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = Size(constraints.maxWidth, constraints.maxHeight);
                    _lastSize = size;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(child: CustomPaint(painter: _FeltPainter())),
                        if (t != null) ..._seatWidgets(t, size),
                        if (t != null) _centre(t, size),
                        for (final f in _flights)
                          _FlyingChip(
                            key: ValueKey(f.id),
                            from: f.from,
                            to: f.to,
                            highlight: f.isWin,
                            onDone: () => setState(() => _flights.removeWhere((x) => x.id == f.id)),
                          ),
                        if (c.stage == PracticeStage.finished) _matchOver(),
                        if (c.stage == PracticeStage.result && c.summary != null) _resultPanel(c.summary!),
                      ],
                    );
                  },
                ),
              ),
              if (t != null) _statusBar(t),
              if (t != null) _actionBar(t),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      color: TpColors.panel,
      child: Row(
        children: [
          IconButton(icon: const Icon(Icons.arrow_back), onPressed: _confirmLeave, tooltip: 'Back'),
          const Expanded(
            child: Text('Practice', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: TpColors.gold)),
          ),
          IconButton(
            icon: const Icon(Icons.help_outline),
            tooltip: 'How to play',
            onPressed: () => Navigator.of(context).pushNamed('/how-to-play'),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(settings: widget.settings, controller: c))),
          ),
        ],
      ),
    );
  }

  List<Widget> _seatWidgets(Table t, Size size) {
    final widgets = <Widget>[];
    for (final seat in t.seats) {
      if (seat == null) continue;
      final slot = _slotOf(seat.index);
      final centre = Offset(_slotCentres[slot].dx * size.width, _slotCentres[slot].dy * size.height);
      final isYou = !seat.isBot;
      final w = isYou ? 150.0 : 112.0;
      final h = isYou ? 150.0 : 124.0;
      final isTurn = t.phase == TablePhase.playing && t.turnSeat == seat.index;
      final view = t.viewFor(seat.playerId);
      final sv = view.seats.whereType<SeatView>().firstWhere((s) => s.playerId == seat.playerId);
      widgets.add(Positioned(
        left: (centre.dx - w / 2).clamp(0.0, size.width - w),
        top: (centre.dy - h / 2).clamp(0.0, size.height - h),
        width: w,
        height: h,
        child: _SeatView(
          name: seat.displayName,
          chips: seat.chips,
          contributed: seat.contributed,
          isBot: seat.isBot,
          isYou: isYou,
          packed: seat.status == SeatStatus.packed,
          seen: seat.seen,
          isTurn: isTurn,
          cardCount: seat.cards.length,
          cards: _visibleCards(sv),
          dealt: _cardsVisible,
          avatarSize: isYou ? 58 : 44,
        ),
      ));
    }
    return widgets;
  }

  /// Your cards show once you have looked at them. Opponents show only at a showdown. Others stay face-down.
  List<Card>? _visibleCards(SeatView sv) => sv.cards;

  Widget _centre(Table t, Size size) {
    final p = _potPx(size);
    return Positioned(
      left: p.dx - 110,
      top: p.dy - 44,
      width: 220,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black38,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: TpColors.gold, width: 1.5),
            ),
            child: Text('POT ${t.pot}', textAlign: TextAlign.center, style: const TextStyle(color: TpColors.gold, fontSize: 26, fontWeight: FontWeight.w900)),
          ),
          const SizedBox(height: 6),
          Text('Boot ${t.config.boot}  ·  Stake ${t.stake}  ·  Max ${t.config.maxStake}',
              style: const TextStyle(color: TpColors.text, fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _statusBar(Table t) {
    final you = t.seatOf(PracticeController.youId);
    final myTurn = t.phase == TablePhase.playing && you != null && t.turnSeat == you.index;
    final text = t.phase == TablePhase.playing
        ? (myTurn ? 'YOUR TURN' : 'Opponents are playing')
        : (t.phase == TablePhase.waiting ? 'Dealing soon' : '');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6),
      color: TpColors.panel,
      child: Column(
        children: [
          Text('Your chips: ${you?.chips ?? c.chips.balance}', style: const TextStyle(color: TpColors.gold, fontSize: 18, fontWeight: FontWeight.w900)),
          Text(text, style: TextStyle(color: myTurn ? Colors.greenAccent : TpColors.muted, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _actionBar(Table t) {
    final you = t.seatOf(PracticeController.youId);
    final allowed = you == null ? <ActionType>{} : t.viewFor(PracticeController.youId).allowedActions.toSet();
    bool ok(ActionType a) => allowed.contains(a);
    final chaalLabel = you != null && !you.seen ? 'Blind' : 'Chaal';
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      color: TpColors.panel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Expanded(child: TpButton(label: 'Seen', color: TpColors.blue, icon: Icons.visibility, onPressed: ok(ActionType.seen) ? () => _act(ActionType.seen) : null)),
            const SizedBox(width: 8),
            Expanded(child: TpButton(label: chaalLabel, color: TpColors.green, icon: Icons.check_circle_outline, onPressed: ok(ActionType.chaal) ? () => _act(ActionType.chaal) : null)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TpButton(label: 'Raise', color: TpColors.orange, icon: Icons.trending_up, onPressed: ok(ActionType.raise) ? _openRaise : null)),
            const SizedBox(width: 8),
            Expanded(child: TpButton(label: 'Show', color: TpColors.goldDark, icon: Icons.compare_arrows, onPressed: ok(ActionType.show) ? () => _act(ActionType.show) : null)),
            const SizedBox(width: 8),
            Expanded(child: TpButton(label: 'Pack', color: TpColors.danger, icon: Icons.close, onPressed: ok(ActionType.pack) ? () => _act(ActionType.pack) : null)),
          ]),
        ],
      ),
    );
  }

  Widget _resultPanel(RoundSummary s) {
    final isMatchEnd = c.table?.phase == TablePhase.matchOver;
    return Positioned.fill(
      child: Container(
        color: Colors.black54,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: TpColors.panel,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: TpColors.gold, width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.youWon ? 'You won the pot!' : 'Round over', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: TpColors.gold)),
              const SizedBox(height: 8),
              Text('Winner: ${s.winnerName.isEmpty ? '-' : s.winnerName}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              if (s.cards.isNotEmpty)
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final card in s.cards) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: PlayingCard(card: card, width: 52)),
                ]),
              const SizedBox(height: 8),
              Text(s.handName, style: const TextStyle(fontSize: 17, color: TpColors.muted)),
              const SizedBox(height: 8),
              Text(s.net >= 0 ? '+${s.net} chips' : '${s.net} chips',
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: s.net >= 0 ? Colors.greenAccent : Colors.redAccent)),
              Text('Your chips: ${s.balance}', style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 16),
              TpButton(label: 'Next round', color: TpColors.green, icon: Icons.play_arrow, onPressed: isMatchEnd ? null : () => c.continueNow()),
              const SizedBox(height: 10),
              TpButton(label: 'Home', color: TpColors.grey, icon: Icons.home, onPressed: _leaveNow),
            ],
          ),
        ),
      ),
    );
  }

  Widget _matchOver() {
    return Positioned.fill(
      child: Container(
        color: Colors.black54,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: TpColors.panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: TpColors.gold)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(c.outOfChips ? 'Out of practice chips' : 'Practice finished',
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: TpColors.gold)),
              const SizedBox(height: 10),
              Text('Your chips: ${c.chips.balance}', style: const TextStyle(fontSize: 18)),
              const Text('Practice chips have no money value.', style: TextStyle(color: TpColors.muted)),
              const SizedBox(height: 16),
              TpButton(
                label: c.outOfChips || c.chips.balance < GameConfig.boot ? 'Reset chips and play' : 'Play again',
                color: TpColors.green,
                icon: Icons.refresh,
                onPressed: () => c.playAgain(),
              ),
              const SizedBox(height: 10),
              TpButton(label: 'Home', color: TpColors.grey, icon: Icons.home, onPressed: _leaveNow),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeatView extends StatelessWidget {
  const _SeatView({
    required this.name,
    required this.chips,
    required this.contributed,
    required this.isBot,
    required this.isYou,
    required this.packed,
    required this.seen,
    required this.isTurn,
    required this.cardCount,
    required this.cards,
    required this.dealt,
    required this.avatarSize,
  });
  final String name;
  final int chips;
  final int contributed;
  final bool isBot;
  final bool isYou;
  final bool packed;
  final bool seen;
  final bool isTurn;
  final int cardCount;
  final List<Card>? cards;
  final bool dealt;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    final badge = packed ? 'PACKED' : (seen ? 'SEEN' : 'BLIND');
    final badgeColor = packed ? TpColors.danger : (seen ? TpColors.green : TpColors.gold);
    final cardWidth = isYou ? 40.0 : 28.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          opacity: packed ? 0.55 : 1,
          child: Avatar(name: name, size: avatarSize, glow: isTurn),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(8)),
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: isYou ? 15 : 13)),
        ),
        Text('$chips${contributed > 0 ? '  bet $contributed' : ''}',
            style: const TextStyle(color: TpColors.gold, fontSize: 12, fontWeight: FontWeight.w700)),
        _Badge(text: badge, color: badgeColor),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              if (i < cardCount || (cards != null && i < cards!.length))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: AnimatedScale(
                    scale: dealt ? 1 : 0.4,
                    duration: Duration(milliseconds: 220 + i * 80),
                    curve: Curves.easeOutBack,
                    child: PlayingCard(card: cards != null && i < cards!.length ? cards![i] : null, width: cardWidth),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(6), border: Border.all(color: color)),
      child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w900)),
    );
  }
}

/// A gold chip that glides from [from] to [to], then removes itself.
class _FlyingChip extends StatefulWidget {
  const _FlyingChip({super.key, required this.from, required this.to, required this.highlight, required this.onDone});
  final Offset from;
  final Offset to;
  final bool highlight;
  final VoidCallback onDone;

  @override
  State<_FlyingChip> createState() => _FlyingChipState();
}

class _FlyingChipState extends State<_FlyingChip> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: Duration(milliseconds: widget.highlight ? 650 : 380))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) widget.onDone();
        })
        ..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_controller.value);
        final p = Offset.lerp(widget.from, widget.to, t)!;
        return Positioned(
          left: p.dx - 9,
          top: p.dy - 9,
          child: IgnorePointer(
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(colors: [Color(0xFFFFE27A), Color(0xFFD9911F)]),
                border: Border.all(color: Colors.white70, width: 1.5),
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Felt oval with a gold rim, drawn with a gradient so the table looks polished.
class _FeltPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.45),
      width: size.width * 0.94,
      height: size.height * 0.74,
    );
    final rim = Paint()
      ..shader = const LinearGradient(colors: [TpColors.gold, TpColors.goldDark], begin: Alignment.topLeft, end: Alignment.bottomRight)
          .createShader(rect.inflate(12));
    canvas.drawOval(rect.inflate(12), rim);
    final felt = Paint()
      ..shader = const RadialGradient(colors: [Color(0xFFB0141C), TpColors.felt, TpColors.feltDark]).createShader(rect);
    canvas.drawOval(rect, felt);
    canvas.drawOval(
      rect.deflate(size.width * 0.06),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = TpColors.gold.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
