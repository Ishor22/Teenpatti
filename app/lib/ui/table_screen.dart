import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Card, Table;

import '../core/cards.dart';
import '../core/table.dart';
import '../game/practice_controller.dart';
import '../settings.dart';
import 'playing_card.dart';
import 'settings_screen.dart';
import 'table_metrics.dart';
import 'coming_soon.dart';
import 'format.dart';
import 'table_painters.dart';
import 'theme.dart';

/// Offline practice table in landscape: oval table, two to five seats (you at the bottom centre),
/// pot and boot in the middle, a horizontal action bar, and the Raise and Game Result panels.
class TableScreen extends StatefulWidget {
  const TableScreen({super.key, required this.controller, required this.settings});
  final PracticeController controller;
  final AppSettings settings;

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _Flight {
  _Flight(this.id, this.from, this.to, this.isWin, {this.delay = Duration.zero});
  final int id;
  final Offset from;
  final Offset to;
  final bool isWin;
  final Duration delay;
}

class _TableScreenState extends State<TableScreen> with TickerProviderStateMixin {
  PracticeController get c => widget.controller;

  int _nextId = 0;
  final List<_Flight> _flights = [];
  final Map<String, int> _lastContributed = {};
  int _dealtRound = -1;
  // Stake chosen on the stepper (0 = the current stake), reset for every new turn situation.
  int _pick = 0;
  Object? _pickKey;
  bool _confetti = false;
  bool _flownResult = false;
  bool _leaving = false;
  bool _wasMyTurn = false;

  /// Short timers for staggered sounds and chips. All are cancelled when the screen closes.
  final List<Timer> _timers = [];
  Timer? _noticeTimer;
  int _shownNoticeSerial = 0;
  bool _noticeVisible = false;

  /// True when the phone asks apps to reduce motion: chip flights, confetti and deal motion are skipped.
  bool get _reduceMotion => MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  void _later(Duration delay, VoidCallback action) {
    late final Timer timer;
    timer = Timer(delay, () {
      _timers.remove(timer);
      if (mounted) action();
    });
    _timers.add(timer);
  }

  /// Sounds and extra chip movement for each table event. The engine has already applied the event.
  void _onGameEvent(GameEvent e) {
    final s = widget.settings;
    final m = _metrics;
    switch (e.type) {
      case GameEventType.deal:
        s.play(Sfx.gameStart);
        final players = c.table?.seats.whereType<Seat>().where((x) => x.cards.isNotEmpty).length ?? 0;
        for (var i = 0; i < players * 3; i++) {
          _later(Duration(milliseconds: 250 + i * 70), () => s.play(Sfx.deal));
        }
      case GameEventType.seen:
        s.play(Sfx.flip);
      case GameEventType.blind:
        s.play(Sfx.blind);
      case GameEventType.chaal:
        s.play(Sfx.chaal);
      case GameEventType.raise:
        s.play(Sfx.raise);
        _extraChips(e.seat, m, 3);
      case GameEventType.allIn:
        s.play(Sfx.allIn);
        s.haptic(strong: true);
        _extraChips(e.seat, m, 5);
      case GameEventType.pack:
        s.play(Sfx.pack);
      case GameEventType.show:
        s.play(Sfx.show);
      case GameEventType.sideShowRequest:
        s.play(Sfx.sideShowRequest);
      case GameEventType.sideShowAccept:
        s.play(Sfx.sideShowAccept);
      case GameEventType.sideShowReject:
        s.play(Sfx.sideShowReject);
      case GameEventType.win:
        _later(const Duration(milliseconds: 250), () => s.play(Sfx.potCollect));
        _later(const Duration(milliseconds: 650), () => s.play(Sfx.win));
      case GameEventType.lose:
        _later(const Duration(milliseconds: 400), () => s.play(Sfx.lose));
    }
  }

  /// A few extra chips for a raise or all-in, so a bigger bet looks bigger.
  void _extraChips(int? seat, TableMetrics? m, int count) {
    if (seat == null || m == null || _reduceMotion) return;
    for (var i = 1; i <= count; i++) {
      _flights.add(_Flight(_nextId++, _seatPoint(m, seat), m.potCentre, false, delay: Duration(milliseconds: 70 * i)));
    }
  }

  Timer? _confettiTimer;
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  TableMetrics? _metrics;

  @override
  void initState() {
    super.initState();
    c.addListener(_onChanged);
    c.onEvent = _onGameEvent;
    c.onPlayerWon = () => widget.settings.haptic(strong: true);
    widget.settings.startMusic();
    unawaited(lockLandscape());
    // Start after the first frame, so listeners never rebuild the screen while it is still being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) c.start();
    });
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    _noticeTimer?.cancel();
    c.onEvent = null;
    _confettiTimer?.cancel();
    _pulse.dispose();
    _burst.dispose();
    c.removeListener(_onChanged);
    c.onRoundDealt = null;
    c.onPlayerWon = null;
    super.dispose();
  }

  // ---------- state changes ----------

  void _onChanged() {
    final t = c.table;
    if (t != null && t.phase == TablePhase.playing && t.roundNumber != _dealtRound) {
      _dealtRound = t.roundNumber;
      _lastContributed.clear();
      _flownResult = false;
      _pick = 0;
    }
    final m = _metrics;
    if (t != null && m != null) {
      if (t.phase == TablePhase.playing || t.phase == TablePhase.roundOver) {
        for (final seat in t.seats.whereType<Seat>()) {
          final before = _lastContributed[seat.playerId] ?? 0;
          if (seat.contributed > before) _spawnFlight(_seatPoint(m, seat.index), m.potCentre, false);
          _lastContributed[seat.playerId] = seat.contributed;
        }
      }
      if (t.phase == TablePhase.roundOver && t.lastResult != null && !_flownResult) {
        _flownResult = true;
        // Each pot (main and side pots) flies to its own winners, one after another.
        final pots = t.lastResult!.pots;
        for (var p = 0; p < pots.length; p++) {
          for (final w in pots[p].winners) {
            for (var k = 0; k < 3; k++) {
              _spawnFlight(m.potCentre, _seatPoint(m, w.seat), true, delay: Duration(milliseconds: 250 + p * 450 + k * 90));
            }
          }
        }
        final human = t.seatOf(PracticeController.youId);
        if (human != null && t.lastResult!.winners.any((w) => w.seat == human.index)) {
          _startConfetti();
        }
      }
    }
    // Side Show result banner: shown once per Side Show, then hidden after a few seconds.
    final notice = c.sideShowNotice;
    if (notice != null && notice.serial != _shownNoticeSerial) {
      _shownNoticeSerial = notice.serial;
      _noticeVisible = true;
      _noticeTimer?.cancel();
      _noticeTimer = Timer(Duration(milliseconds: notice.youInvolved ? 4500 : 3000), () {
        if (mounted) setState(() => _noticeVisible = false);
      });
    }
    // Play the turn sound once, when the turn passes to you.
    final you = t?.seatOf(PracticeController.youId);
    final myTurn = t != null && you != null && t.phase == TablePhase.playing && t.turnSeat == you.index;
    if (myTurn && !_wasMyTurn) {
      widget.settings.play(Sfx.turn);
      widget.settings.haptic();
    }
    _wasMyTurn = myTurn;
    if (mounted) setState(() {});
  }

  void _startConfetti() {
    if (_reduceMotion) return;
    _confettiTimer?.cancel();
    setState(() => _confetti = true);
    _burst.forward(from: 0);
    _confettiTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _confetti = false);
    });
  }

  void _spawnFlight(Offset from, Offset to, bool isWin, {Duration delay = Duration.zero}) {
    if (_reduceMotion) return;
    _flights.add(_Flight(_nextId++, from, to, isWin, delay: delay));
  }

  /// Where a seat sits on screen. You are always at the bottom; the bots follow clockwise in the
  /// layout for this table's player count (see [TableMetrics.opponentPositions]).
  SeatPos _posOf(int seatIndex) {
    final t = c.table;
    final n = t?.seats.length ?? (c.botCount + 1);
    final you = t?.seatOf(PracticeController.youId)?.index ?? 0;
    final relative = (seatIndex - you + n) % n;
    if (relative == 0) return SeatPos.human;
    return TableMetrics.opponentPositions(n - 1)[relative - 1];
  }

  Offset _seatPoint(TableMetrics m, int seatIndex) => m.seatPointAt(_posOf(seatIndex));

  // ---------- actions ----------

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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2), behavior: SnackBarBehavior.floating));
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
    await c.leave();
    if (mounted) Navigator.of(context).pop();
  }

  List<int> _raiseOptions(Table t) => c.raiseOptions();

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    final t = c.table;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        backgroundColor: TpColors.background,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final m = TableMetrics(Size(constraints.maxWidth, constraints.maxHeight));
              _metrics = m;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // The hall and its green table, placed so the table lies under the seats; a soft shade at the top
                  // and bottom keeps the bars readable.
                  Positioned.fromRect(
                    rect: HallImage.placement(m.size, m.table),
                    child: Image.asset(HallImage.asset, fit: BoxFit.fill, filterQuality: FilterQuality.medium, gaplessPlayback: true),
                  ),
                  const Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xAA000000)],
                            stops: [0, 0.16, 0.74, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (t != null) ..._seats(t, m),
                  Positioned.fromRect(
                    rect: m.potArea,
                    child: _PotBlock(table: t),
                  ),
                  Positioned.fromRect(
                    rect: m.statusPillFor(c.botCount),
                    child: _StatusPill(text: _statusText(t)),
                  ),
                  for (final f in _flights)
                    _FlyingChip(
                      key: ValueKey(f.id),
                      from: f.from,
                      to: f.to,
                      highlight: f.isWin,
                      delay: f.delay,
                      onDone: () {
                        if (mounted) setState(() => _flights.removeWhere((x) => x.id == f.id));
                      },
                    ),
                  if (_confetti)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedBuilder(
                          animation: _burst,
                          builder: (context, _) => CustomPaint(painter: ConfettiPainter(progress: _burst.value)),
                        ),
                      ),
                    ),
                  Positioned.fromRect(rect: m.topBar, child: _topBar(m)),
                  Positioned.fromRect(rect: m.actionBar, child: _actionBar(t, m)),
                  if (_noticeVisible && c.sideShowNotice != null) _sideShowBanner(c.sideShowNotice!, m),
                  if (c.stage == PracticeStage.playing && c.sideShowAskedOfYou != null) _sideShowPrompt(c.sideShowAskedOfYou!, m),
                  if (c.stage == PracticeStage.result && c.summary != null && t != null) _resultPanel(t, m),
                  if (c.stage == PracticeStage.finished) _matchOver(m),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String _statusText(Table? t) {
    if (t == null) return '';
    if (t.phase == TablePhase.playing) {
      final you = t.seatOf(PracticeController.youId);
      final myTurn = you != null && t.turnSeat == you.index;
      return myTurn ? 'YOUR TURN' : 'Opponents are playing';
    }
    if (t.phase == TablePhase.roundOver) return 'Round over';
    return 'Dealing…';
  }

  Widget _topBar(TableMetrics m) {
    final iconSize = m.topBarHeight * 0.5;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: m.w * 0.01),
      child: Row(
        children: [
          _IconButton(icon: Icons.arrow_back_rounded, size: iconSize, tooltip: 'Back', onTap: _confirmLeave),
          const SizedBox(width: 6),
          Flexible(
            child: _HudPill(table: c.table, height: m.topBarHeight * 0.66),
          ),
          const Spacer(),
          _IconButton(
            icon: Icons.chat_bubble_rounded,
            size: iconSize,
            tooltip: 'Chat',
            locked: true,
            onTap: () => showComingSoon(context, 'Table chat'),
          ),
          _IconButton(icon: Icons.mic_rounded, size: iconSize, tooltip: 'Voice', locked: true, onTap: () => showComingSoon(context, 'Voice chat')),
          _IconButton(
            icon: Icons.help_outline_rounded,
            size: iconSize,
            tooltip: 'How to play',
            onTap: () => Navigator.of(context).pushNamed('/how-to-play'),
          ),
          _IconButton(
            icon: Icons.settings_rounded,
            size: iconSize,
            tooltip: 'Settings',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SettingsScreen(settings: widget.settings, store: c.chips.store, controller: c),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- seats ----------

  List<Widget> _seats(Table t, TableMetrics m) {
    final widgets = <Widget>[];
    // Every seat is drawn from YOUR point of view: opponents' cards stay hidden until a showdown reveals them.
    final view = t.viewFor(PracticeController.youId);
    for (final seat in t.seats) {
      if (seat == null) continue;
      final pos = _posOf(seat.index);
      final sv = view.seats.whereType<SeatView>().firstWhere((s) => s.playerId == seat.playerId);
      final isHuman = !seat.isBot;
      final rect = m.seatRectAt(pos);
      final isTurn = t.phase == TablePhase.playing && t.turnSeat == seat.index;
      final isWinner = t.phase == TablePhase.roundOver && (t.lastResult?.winners.any((w) => w.seat == seat.index) ?? false);
      final isDealer = t.dealer == seat.index;
      final block = isHuman
          ? _HumanSeat(
              metrics: m,
              seat: seat,
              sv: sv,
              isTurn: isTurn,
              isWinner: isWinner,
              action: c.actionLabels[seat.playerId],
              pulse: _pulse,
              dealRound: _dealtRound,
              isDealer: isDealer,
            )
          : _OpponentSeat(
              metrics: m,
              seat: seat,
              sv: sv,
              isTurn: isTurn,
              isWinner: isWinner,
              action: c.actionLabels[seat.playerId],
              pulse: _pulse,
              dealRound: _dealtRound,
              dealFrom: _dealerPoint(t, m) - m.seatPointAt(pos),
              packTo: (m.potCentre - m.seatPointAt(pos)) * 0.5,
              sideways: pos == SeatPos.topCentre,
              seatCount: t.seats.length,
              showWinCards: isWinner && (t.lastResult?.revealed.isNotEmpty ?? false),
              isDealer: isDealer,
            );
      widgets.add(isHuman ? Positioned.fromRect(rect: m.humanInfo, child: block) : Positioned.fromRect(rect: rect, child: block));
      if (isHuman) {
        widgets.add(
          Positioned.fromRect(
            rect: m.humanCards,
            child: _HumanCards(
              metrics: m,
              seat: seat,
              sv: sv,
              dealRound: _dealtRound,
              dealFrom: _dealerPoint(t, m) - m.humanCards.center,
              packTo: (m.potCentre - m.humanCards.center) * 0.15,
              highlight: isWinner && (t.lastResult?.revealed.isNotEmpty ?? false),
              seatCount: t.seats.length,
            ),
          ),
        );
      }
    }
    return widgets;
  }

  /// Where the cards fly from: the card shoe on the table.
  Offset _dealerPoint(Table t, TableMetrics m) => HallImage.shoeOnScreen(m.size, m.table);

  // ---------- action bar ----------

  /// Laid out like the table mockup: PACK / FOLD, SHOW and SIDESHOW on the left; the stake slider with your
  /// chip balance in the middle; the big gold CHAAL and the BLIND toggle (tap it to see your cards) on the right.
  Widget _actionBar(Table? t, TableMetrics m) {
    final you = t?.seatOf(PracticeController.youId);
    final allowed = (t != null && you != null) ? t.viewFor(PracticeController.youId).allowedActions.toSet() : <ActionType>{};
    bool ok(ActionType a) => allowed.contains(a);
    final stake = t?.stake ?? GameConfig.boot;
    final seen = you?.seen ?? false;
    int cost(int level) => seen ? level * 2 : level;

    // Stake levels you can play now: the current stake (a plain chaal) and every raise you can afford.
    final raises = (t == null || !ok(ActionType.raise)) ? <int>[] : _raiseOptions(t);
    final levels = [stake, ...raises];
    final key = (t?.roundNumber ?? 0, stake, seen);
    if (key != _pickKey) {
      _pickKey = key;
      _pick = 0;
    }
    final pick = _pick.clamp(0, levels.length - 1);
    final level = levels[pick];
    final sideShowTarget = (t != null && you != null) ? t.sideShowTarget(you) : null;

    final barH = m.actionBar.height;
    final bh = m.buttonHeight * 0.86;
    final gap = SizedBox(width: m.w * 0.008);
    final groupGap = SizedBox(width: m.w * 0.02);

    final Widget main = ok(ActionType.allIn)
        // When you cannot pay the chaal, the gold button becomes All-in.
        ? _ChaalButton(
            key: const ValueKey('act-allin'),
            label: 'ALL-IN',
            amount: you?.chips ?? 0,
            height: barH * 0.92,
            enabled: true,
            onTap: () => _act(ActionType.allIn),
          )
        : _ChaalButton(
            key: const ValueKey('act-chaal'),
            label: 'CHAAL',
            amount: cost(level),
            height: barH * 0.92,
            enabled: you != null && ok(ActionType.chaal),
            onTap: () => pick == 0 ? _act(ActionType.chaal) : _act(ActionType.raise, amount: level),
          );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          flex: 11,
          child: ActionButton(
            key: const ValueKey('act-pack'),
            label: 'PACK / FOLD',
            kind: ButtonKind.red,
            height: bh,
            enabled: ok(ActionType.pack),
            onTap: () => _act(ActionType.pack),
          ),
        ),
        gap,
        Expanded(
          flex: 10,
          child: ActionButton(
            key: const ValueKey('act-show'),
            label: 'SHOW',
            kind: ButtonKind.orange,
            height: bh,
            enabled: ok(ActionType.show),
            onTap: () => _act(ActionType.show),
          ),
        ),
        gap,
        Expanded(
          flex: 11,
          child: ActionButton(
            key: const ValueKey('act-sideshow'),
            label: 'SIDESHOW',
            kind: ButtonKind.blue,
            height: bh,
            enabled: ok(ActionType.sideShow),
            semanticsHint: sideShowTarget == null ? null : 'with ${sideShowTarget.displayName}',
            onTap: () => _act(ActionType.sideShow),
          ),
        ),
        groupGap,
        Expanded(
          flex: 20,
          child: _StakeSlider(
            height: barH,
            amount: cost(level),
            index: pick,
            count: levels.length,
            balance: you?.chips ?? c.chips.balance,
            onChanged: (i) {
              widget.settings.play(Sfx.tap);
              setState(() => _pick = i);
            },
          ),
        ),
        groupGap,
        Expanded(flex: 15, child: main),
        gap,
        _BlindToggle(height: bh * 0.9, seen: seen, enabled: you != null && !seen && ok(ActionType.seen), onTap: () => _act(ActionType.seen)),
      ],
    );
  }

  // ---------- result and match over ----------

  Widget _resultPanel(Table t, TableMetrics m) {
    final s = c.summary!;
    final isMatchEnd = t.phase == TablePhase.matchOver;
    return _Overlay(
      child: Container(
        width: m.w * 0.56,
        padding: EdgeInsets.all(m.h * 0.035),
        decoration: BoxDecoration(
          color: TpColors.panel,
          borderRadius: BorderRadius.circular(m.h * 0.05),
          border: Border.all(color: TpColors.gold, width: 1.5),
          boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 24)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              s.youWon ? 'You won the pot!' : 'Round over',
              style: TextStyle(fontSize: m.h * 0.075, fontWeight: FontWeight.w900, color: TpColors.gold),
            ),
            SizedBox(height: m.h * 0.01),
            Text(
              'Winner: ${s.winnerName.isEmpty ? '-' : s.winnerName}',
              style: TextStyle(fontSize: m.h * 0.045, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: m.h * 0.025),
            if (s.cards.isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final card in s.cards)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: m.h * 0.012),
                      child: PlayingCard(card: card, width: m.humanCardWidth * 0.9),
                    ),
                ],
              ),
            SizedBox(height: m.h * 0.02),
            Text(
              s.handName,
              style: TextStyle(fontSize: m.h * 0.042, color: TpColors.muted),
            ),
            for (final line in s.potLines)
              Text(
                line,
                style: TextStyle(fontSize: m.h * 0.034, color: TpColors.gold, fontWeight: FontWeight.w700),
              ),
            SizedBox(height: m.h * 0.01),
            Text(
              s.net >= 0 ? '+${formatChips(s.net)} chips' : '${formatChips(s.net)} chips',
              style: TextStyle(fontSize: m.h * 0.085, fontWeight: FontWeight.w900, color: s.net >= 0 ? Colors.greenAccent : Colors.redAccent),
            ),
            Text('Your chips: ${formatChips(s.balance)}', style: TextStyle(fontSize: m.h * 0.04)),
            SizedBox(height: m.h * 0.025),
            Row(
              children: [
                Expanded(
                  child: ActionButton(
                    label: 'Next round',
                    sub: isMatchEnd ? 'match over' : 'deal again',
                    color: TpColors.green,
                    height: m.buttonHeight * 1.1,
                    enabled: !isMatchEnd,
                    onTap: () => c.continueNow(),
                  ),
                ),
                SizedBox(width: m.w * 0.012),
                Expanded(
                  child: ActionButton(
                    label: 'Home',
                    sub: 'leave',
                    color: TpColors.grey,
                    height: m.buttonHeight * 1.1,
                    enabled: true,
                    onTap: _leaveNow,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Asks you to accept or refuse a Side Show. The table stays visible behind it.
  Widget _sideShowPrompt(String fromName, TableMetrics m) {
    return Positioned(
      left: m.w * 0.27,
      right: m.w * 0.27,
      bottom: m.actionBar.height + m.h * 0.03,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          key: const ValueKey('side-show-prompt'),
          padding: EdgeInsets.all(m.h * 0.025),
          decoration: BoxDecoration(
            color: TpColors.panel,
            borderRadius: BorderRadius.circular(m.h * 0.04),
            border: Border.all(color: TpColors.sideShow, width: 2),
            boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 20)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$fromName asks for a Side Show',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: m.h * 0.045, fontWeight: FontWeight.w900, color: TpColors.gold),
              ),
              SizedBox(height: m.h * 0.006),
              Text(
                'Your cards are compared privately. The weaker hand packs; on a tie, $fromName packs.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: m.h * 0.032, color: TpColors.muted),
              ),
              SizedBox(height: m.h * 0.018),
              Row(
                children: [
                  Expanded(
                    child: ActionButton(
                      label: 'Accept',
                      sub: 'compare',
                      color: TpColors.green,
                      height: m.buttonHeight,
                      enabled: true,
                      onTap: () {
                        widget.settings.play(Sfx.tap);
                        c.respondSideShow(true);
                      },
                    ),
                  ),
                  SizedBox(width: m.w * 0.012),
                  Expanded(
                    child: ActionButton(
                      label: 'Refuse',
                      sub: 'keep playing',
                      color: TpColors.danger,
                      height: m.buttonHeight,
                      enabled: true,
                      onTap: () {
                        widget.settings.play(Sfx.tap);
                        c.respondSideShow(false);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Short banner with the Side Show result. Cards appear only when you took part.
  Widget _sideShowBanner(SideShowNotice n, TableMetrics m) {
    final showCards = n.youInvolved && n.accepted && n.yourCards != null && n.theirCards != null;
    final cardW = m.opponentCardWidth * 0.85;
    Widget hand(String label, List<Card> cards) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: m.h * 0.03, color: TpColors.muted, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: m.h * 0.006),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final card in cards)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: cardW * 0.05),
                child: PlayingCard(card: card, width: cardW),
              ),
          ],
        ),
      ],
    );
    return Positioned(
      left: m.w * 0.24,
      right: m.w * 0.24,
      top: m.statusPillFor(c.botCount).bottom + m.h * 0.01,
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          key: ValueKey('ss-banner-${n.serial}'),
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: _reduceMotion ? 0 : 280),
          curve: Curves.easeOutBack,
          builder: (context, v, child) => Opacity(
            opacity: v.clamp(0.0, 1.0),
            child: Transform.scale(scale: 0.85 + 0.15 * v, child: child),
          ),
          child: Container(
            key: const ValueKey('side-show-banner'),
            padding: EdgeInsets.symmetric(horizontal: m.h * 0.03, vertical: m.h * 0.018),
            decoration: BoxDecoration(
              color: const Color(0xF21B0F2B),
              borderRadius: BorderRadius.circular(m.h * 0.035),
              border: Border.all(color: n.accepted ? TpColors.sideShow : TpColors.danger, width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'SIDE SHOW',
                  style: TextStyle(fontSize: m.h * 0.03, letterSpacing: 1.5, fontWeight: FontWeight.w900, color: TpColors.gold),
                ),
                Text(
                  n.message,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: m.h * 0.036, fontWeight: FontWeight.w700),
                ),
                if (showCards) ...[
                  SizedBox(height: m.h * 0.01),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [hand('You', n.yourCards!), hand(n.opponentName ?? '', n.theirCards!)],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _matchOver(TableMetrics m) {
    final outOfChips = c.outOfChips || c.chips.balance < GameConfig.boot;
    return _Overlay(
      child: Container(
        width: m.w * 0.5,
        padding: EdgeInsets.all(m.h * 0.04),
        decoration: BoxDecoration(
          color: TpColors.panel,
          borderRadius: BorderRadius.circular(m.h * 0.05),
          border: Border.all(color: TpColors.gold, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              outOfChips ? 'Out of practice chips' : 'Practice finished',
              style: TextStyle(fontSize: m.h * 0.07, fontWeight: FontWeight.w900, color: TpColors.gold),
            ),
            SizedBox(height: m.h * 0.015),
            Text('Your chips: ${formatChips(c.chips.balance)}', style: TextStyle(fontSize: m.h * 0.045)),
            Text(
              'Practice chips have no money value.',
              style: TextStyle(color: TpColors.muted, fontSize: m.h * 0.034),
            ),
            SizedBox(height: m.h * 0.03),
            Row(
              children: [
                Expanded(
                  child: ActionButton(
                    label: outOfChips ? 'Reset & play' : 'Play again',
                    sub: outOfChips ? 'chips to 5000' : 'same chips',
                    color: TpColors.green,
                    height: m.buttonHeight * 1.1,
                    enabled: true,
                    onTap: () => c.playAgain(),
                  ),
                ),
                SizedBox(width: m.w * 0.012),
                Expanded(
                  child: ActionButton(
                    label: 'Home',
                    sub: 'leave',
                    color: TpColors.grey,
                    height: m.buttonHeight * 1.1,
                    enabled: true,
                    onTap: _leaveNow,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- small widgets ----------

class _Overlay extends StatelessWidget {
  const _Overlay({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Container(color: Colors.black54, alignment: Alignment.center, child: child),
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({required this.icon, required this.size, required this.tooltip, required this.onTap, this.locked = false});
  final IconData icon;
  final double size;
  final String tooltip;
  final VoidCallback onTap;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      iconSize: size,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: size * 1.7, height: size * 1.7),
      onPressed: onTap,
      icon: Container(
        width: size * 1.45,
        height: size * 1.45,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xCC2A0C1E),
          border: Border.all(color: TpColors.goldDeep, width: 1.4),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(icon, color: locked ? TpColors.muted : TpColors.goldBright, size: size * 0.8),
            if (locked)
              Positioned(
                right: -size * 0.08,
                bottom: -size * 0.08,
                child: Icon(Icons.lock_rounded, color: TpColors.goldBright, size: size * 0.42),
              ),
          ],
        ),
      ),
    );
  }
}

/// TEEN PATTI · Boot · Pot, in one gold-rimmed pill. Boot and pot come straight from the table state.
class _HudPill extends StatelessWidget {
  const _HudPill({required this.table, required this.height});
  final Table? table;
  final double height;

  @override
  Widget build(BuildContext context) {
    final boot = table?.config.boot ?? GameConfig.boot;
    final pot = table?.pot ?? 0;
    final small = TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: height * 0.36, fontFeatures: tabularFigures);
    final dot = Text('  ·  ', style: small.copyWith(color: TpColors.goldDeep));
    return Container(
      height: height,
      padding: EdgeInsets.symmetric(horizontal: height * 0.4),
      decoration: BoxDecoration(
        color: const Color(0xCC1C0714),
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: TpColors.goldDeep, width: 1.4),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('TEEN PATTI', style: tpDisplay(height * 0.4, spacing: 1)),
            dot,
            Text('Boot ', style: small.copyWith(color: TpColors.muted)),
            ChipIcon(size: height * 0.38),
            Text(' ${formatChips(boot)}', style: small),
            dot,
            Text('Pot ', style: small.copyWith(color: TpColors.muted)),
            ChipIcon(size: height * 0.38),
            // Rolls exactly like the centre pot, so the two never disagree on screen.
            TweenAnimationBuilder<double>(
              tween: Tween(end: pot.toDouble()),
              duration: const Duration(milliseconds: 350),
              builder: (context, v, _) => Text(' ${formatChips(v.round())}', style: small),
            ),
          ],
        ),
      ),
    );
  }
}

/// The dealer button, beside the avatar of whoever deals this hand.
class _DealerBadge extends StatelessWidget {
  const _DealerBadge({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Dealer',
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFFFFF6D6),
          border: Border.all(color: TpColors.goldDeep, width: size * 0.1),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 3, offset: Offset(0, 1))],
        ),
        child: Text(
          'D',
          style: TextStyle(color: const Color(0xFF4A1A06), fontWeight: FontWeight.w900, fontSize: size * 0.55, height: 1),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final yourTurn = text == 'YOUR TURN';
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: yourTurn ? const Color(0xCC1B6B3C) : Colors.black38,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: yourTurn ? Colors.greenAccent : Colors.white24),
            boxShadow: yourTurn ? [const BoxShadow(color: Color(0x6654E08A), blurRadius: 12)] : null,
          ),
          child: Text(
            text,
            style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.5, color: yourTurn ? Colors.white : TpColors.muted),
          ),
        ),
      ),
    );
  }
}

class _PotBlock extends StatelessWidget {
  const _PotBlock({required this.table});
  final Table? table;

  @override
  Widget build(BuildContext context) {
    final pot = table?.pot ?? 0;
    final boot = table?.config.boot ?? GameConfig.boot;
    final stake = table?.stake ?? GameConfig.boot;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ChipStack(count: _stackSize(pot, boot)),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xDD1C0714),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: TpColors.goldBright, width: 1.4),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6)],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'POT',
                  style: TextStyle(color: TpColors.goldBright, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 15),
                ),
                const SizedBox(width: 8),
                const ChipIcon(size: 16),
                const SizedBox(width: 4),
                // The number rolls to the engine's pot value; it never shows a value the engine has not set.
                TweenAnimationBuilder<double>(
                  tween: Tween(end: pot.toDouble()),
                  duration: const Duration(milliseconds: 350),
                  builder: (context, v, _) => Text(
                    formatChips(v.round()),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 24, fontFeatures: tabularFigures),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'STAKE ${formatChips(stake)}',
            style: const TextStyle(
              color: TpColors.goldBright,
              fontWeight: FontWeight.w800,
              fontSize: 12,
              shadows: [Shadow(blurRadius: 4, color: Colors.black)],
            ),
          ),
        ],
      ),
    );
  }
}

/// Chips shown in the pot: the stack grows as the pot grows (one more chip each time it doubles, up to eight).
int _stackSize(int pot, int boot) {
  if (pot <= 0) return 1;
  var n = 1;
  var level = boot * 2;
  while (pot >= level && n < 8) {
    n++;
    level *= 2;
  }
  return n;
}

/// A stack of gold chips, drawn with gradients.
class _ChipStack extends StatelessWidget {
  const _ChipStack({this.count = 3});
  final int count;

  @override
  Widget build(BuildContext context) {
    // Two neat columns of chips, each chip offset upward like a real stack.
    final columns = [(count + 1) ~/ 2, count ~/ 2];
    return SizedBox(
      width: 40,
      height: 22 + 4.0 * columns[0],
      child: Stack(
        children: [
          for (var col = 0; col < 2; col++)
            for (var i = 0; i < columns[col]; i++)
              Positioned(
                left: col * 15.0,
                bottom: i * 4.0 + (col == 1 ? 2 : 0),
                child: AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: const _Chip(size: 22)),
              ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(colors: [Color(0xFFFFF0B8), Color(0xFFE0A030), Color(0xFF9A6418)]),
        border: Border.all(color: Colors.white70, width: 1.2),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Center(
        child: Container(
          width: size * 0.42,
          height: size * 0.42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white54, width: 1),
          ),
        ),
      ),
    );
  }
}

/// A chip that glides from [from] to [to] and then disappears.
class _FlyingChip extends StatefulWidget {
  const _FlyingChip({super.key, required this.from, required this.to, required this.highlight, required this.onDone, this.delay = Duration.zero});
  final Duration delay;
  final Offset from;
  final Offset to;
  final bool highlight;
  final VoidCallback onDone;

  @override
  State<_FlyingChip> createState() => _FlyingChipState();
}

class _FlyingChipState extends State<_FlyingChip> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(
        vsync: this,
        duration: Duration(milliseconds: widget.highlight ? 700 : 420),
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      });
  Timer? _start;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _started = true;
      _c.forward();
    } else {
      _start = Timer(widget.delay, () {
        if (!mounted) return;
        setState(() => _started = true);
        _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _start?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_started) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeInOutCubic.transform(_c.value);
        final p = Offset.lerp(widget.from, widget.to, t)!;
        final lift = Offset(0, -math.sin(t * math.pi) * 24);
        return Positioned(
          left: p.dx + lift.dx - 11,
          top: p.dy + lift.dy - 11,
          child: IgnorePointer(child: _Chip(size: 22)),
        );
      },
    );
  }
}

/// Colour sets for the table buttons, taken from the table mockup.
enum ButtonKind {
  red(Color(0xFFE5484D), Color(0xFFB3202A), Color(0xFFF59A9A), Color(0xFF6E0D14)),
  orange(Color(0xFFFFC23D), Color(0xFFEA8B0C), Color(0xFFFFE08A), Color(0xFF8A4A02)),
  blue(Color(0xFF4A9BF0), Color(0xFF1E5BB8), Color(0xFF9CCBFF), Color(0xFF0D2F6B)),
  green(Color(0xFF36C27A), Color(0xFF15804B), Color(0xFF9BEBC0), Color(0xFF07432A)),
  plum(Color(0xFF6A4A86), Color(0xFF3A2454), Color(0xFFA48BC0), Color(0xFF1C0F2C));

  const ButtonKind(this.top, this.bottom, this.inner, this.outer);
  final Color top;
  final Color bottom;

  /// Thin light line just inside the edge.
  final Color inner;

  /// Darker rim around the button.
  final Color outer;
}

/// A table button as in the mockup: a rounded rectangle with a vertical gradient, a dark rim, a thin light inner
/// line, a soft gloss on the upper half and a bold white one-line label. It sinks slightly when pressed.
class ActionButton extends StatefulWidget {
  const ActionButton({
    super.key,
    required this.label,
    required this.height,
    required this.enabled,
    required this.onTap,
    this.sub = '',
    this.kind,
    this.color,
    this.semanticsHint,
  });
  final String label;
  final double height;
  final bool enabled;
  final VoidCallback onTap;

  /// Optional second line (used in dialogs; the action bar buttons have one line like the mockup).
  final String sub;

  /// One of the mockup colour sets. When null, [color] picks the nearest one.
  final ButtonKind? kind;
  final Color? color;

  /// Extra words for screen readers, such as who a Side Show is with.
  final String? semanticsHint;

  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool _down = false;

  ButtonKind get _kind {
    if (widget.kind != null) return widget.kind!;
    final c = widget.color;
    if (c == TpColors.danger || c == TpColors.ruby) return ButtonKind.red;
    if (c == TpColors.grey) return ButtonKind.plum;
    return ButtonKind.green;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    final h = widget.height;
    final k = _kind;
    final radius = BorderRadius.circular(h * 0.2);
    final label = [widget.label, if (widget.sub.isNotEmpty) widget.sub, if (widget.semanticsHint != null) widget.semanticsHint!].join(', ');
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: enabled
            ? (_) {
                setState(() => _down = false);
                widget.onTap();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.95 : 1,
          duration: const Duration(milliseconds: 80),
          child: Opacity(
            opacity: enabled ? 1 : 0.45,
            child: Container(
              height: h,
              decoration: BoxDecoration(
                color: k.outer,
                borderRadius: radius,
                boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 6, offset: Offset(0, 3))],
              ),
              padding: EdgeInsets.all(h * 0.04),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(h * 0.17),
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [k.top, k.bottom]),
                  border: Border.all(color: k.inner.withValues(alpha: 0.8), width: math.max(1, h * 0.025)),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: h * 0.1,
                      right: h * 0.1,
                      top: h * 0.04,
                      height: h * 0.36,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(h * 0.14),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)],
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: h * 0.14),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.label,
                                maxLines: 1,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: h * 0.3,
                                  height: 1.1,
                                  shadows: const [Shadow(blurRadius: 2, color: Color(0x80000000), offset: Offset(0, 1))],
                                ),
                              ),
                              if (widget.sub.isNotEmpty)
                                Text(
                                  widget.sub,
                                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: h * 0.17),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The big gold CHAAL button from the mockup: bright brushed gold with a fine inner frame and corner flourishes,
/// the word in dark brown, and the amount in a dark pill underneath.
class _ChaalButton extends StatefulWidget {
  const _ChaalButton({super.key, required this.label, required this.amount, required this.height, required this.enabled, required this.onTap});
  final String label;
  final int amount;
  final double height;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_ChaalButton> createState() => _ChaalButtonState();
}

class _ChaalButtonState extends State<_ChaalButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final enabled = widget.enabled;
    return Semantics(
      button: true,
      enabled: enabled,
      label: '${widget.label}, ${formatChips(widget.amount)}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: enabled
            ? (_) {
                setState(() => _down = false);
                widget.onTap();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: const Duration(milliseconds: 80),
          child: Opacity(
            opacity: enabled ? 1 : 0.5,
            child: Container(
              height: h,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(h * 0.16),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFFFF3C4), Color(0xFFF6CF5C), Color(0xFFDDA436), Color(0xFFF2C653)],
                  stops: [0, 0.4, 0.8, 1],
                ),
                border: Border.all(color: const Color(0xFF8A5A10), width: math.max(1.2, h * 0.025)),
                boxShadow: [
                  const BoxShadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 3)),
                  if (enabled) const BoxShadow(color: Color(0x88FFD166), blurRadius: 16),
                ],
              ),
              child: CustomPaint(
                painter: _FlourishPainter(),
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: h * 0.2, vertical: h * 0.08),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.label,
                            style: TextStyle(
                              color: const Color(0xFF4A2A06),
                              fontWeight: FontWeight.w900,
                              fontSize: h * 0.3,
                              height: 1.05,
                              letterSpacing: 0.5,
                            ),
                          ),
                          SizedBox(height: h * 0.03),
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: h * 0.16, vertical: h * 0.015),
                            decoration: BoxDecoration(color: const Color(0xFF5A3A12), borderRadius: BorderRadius.circular(h)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ChipIcon(size: h * 0.17),
                                SizedBox(width: h * 0.05),
                                Text(
                                  formatChips(widget.amount),
                                  key: const ValueKey('chaal-amount'),
                                  style: TextStyle(
                                    color: const Color(0xFFFFE7A3),
                                    fontWeight: FontWeight.w800,
                                    fontSize: h * 0.2,
                                    fontFeatures: tabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The fine inner frame and small corner curls on the gold CHAAL button.
class _FlourishPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, h * 0.015)
      ..color = const Color(0x998A5A10);
    final inset = h * 0.09;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(inset, inset, w - inset, h - inset), Radius.circular(h * 0.1)), line);
    final r = h * 0.12;
    for (final (cx, cy, sx, sy) in [
      (inset, inset, 1.0, 1.0),
      (w - inset, inset, -1.0, 1.0),
      (inset, h - inset, 1.0, -1.0),
      (w - inset, h - inset, -1.0, -1.0),
    ]) {
      final path = Path()
        ..moveTo(cx + sx * r * 0.2, cy + sy * r * 1.6)
        ..quadraticBezierTo(cx + sx * r * 0.2, cy + sy * r * 0.2, cx + sx * r * 1.6, cy + sy * r * 0.2)
        ..moveTo(cx + sx * r * 0.6, cy + sy * r * 0.6)
        ..addOval(Rect.fromCircle(center: Offset(cx + sx * r * 0.7, cy + sy * r * 0.7), radius: r * 0.22));
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The stake control from the mockup: the amount on top, then − , a slider with a red casino-chip knob, and +,
/// with your chip balance in a tab underneath. The slider steps through the stakes you can afford.
class _StakeSlider extends StatelessWidget {
  const _StakeSlider({
    required this.height,
    required this.amount,
    required this.index,
    required this.count,
    required this.balance,
    required this.onChanged,
  });
  final double height;
  final int amount;
  final int index;
  final int count;
  final int balance;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final h = height;
    final rowH = h * 0.46;
    final knob = rowH * 0.95;
    Widget square(IconData icon, bool on, int to, String label, String key) => Semantics(
      button: true,
      enabled: on,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey(key),
        behavior: HitTestBehavior.opaque,
        onTap: on ? () => onChanged(to) : null,
        child: Container(
          width: rowH * 0.86,
          height: rowH * 0.86,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(rowH * 0.18),
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6A4A86), Color(0xFF3A2454)]),
            border: Border.all(color: const Color(0xFFA48BC0)),
          ),
          child: Icon(icon, size: rowH * 0.66, color: on ? Colors.white : Colors.white30),
        ),
      ),
    );
    return SizedBox(
      height: h,
      child: Column(
        children: [
          SizedBox(
            height: h * 0.26,
            child: FittedBox(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChipIcon(size: h * 0.2),
                  SizedBox(width: h * 0.05),
                  Text(
                    formatChips(amount),
                    key: const ValueKey('stake-amount'),
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: h * 0.21,
                      fontFeatures: tabularFigures,
                      shadows: const [Shadow(blurRadius: 4, color: Colors.black)],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            height: rowH,
            child: Row(
              children: [
                square(Icons.remove_rounded, index > 0, index - 1, 'Lower stake', 'stake-down'),
                SizedBox(width: h * 0.06),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final travel = c.maxWidth - knob;
                      final t = count <= 1 ? 0.0 : index / (count - 1);
                      void at(double dx) {
                        if (count <= 1) return;
                        final i = ((dx - knob / 2) / travel * (count - 1)).round().clamp(0, count - 1);
                        if (i != index) onChanged(i);
                      }

                      return Semantics(
                        slider: true,
                        label: 'Stake',
                        value: formatChips(amount),
                        child: GestureDetector(
                          key: const ValueKey('stake-slider'),
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) => at(d.localPosition.dx),
                          onHorizontalDragUpdate: (d) => at(d.localPosition.dx),
                          child: Stack(
                            children: [
                              Positioned(
                                left: knob * 0.3,
                                right: knob * 0.3,
                                top: (rowH - rowH * 0.3) / 2,
                                height: rowH * 0.3,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1C1030),
                                    borderRadius: BorderRadius.circular(rowH),
                                    border: Border.all(color: const Color(0xFF4A3466)),
                                  ),
                                ),
                              ),
                              AnimatedPositioned(
                                duration: const Duration(milliseconds: 120),
                                left: travel * t,
                                top: (rowH - knob) / 2,
                                width: knob,
                                height: knob,
                                child: CustomPaint(painter: _CasinoChipPainter()),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(width: h * 0.06),
                square(Icons.add_rounded, index < count - 1, index + 1, 'Raise stake', 'stake-up'),
              ],
            ),
          ),
          SizedBox(height: h * 0.02),
          // Balance tab, like the mockup's bottom tab (virtual chips, no money value).
          Container(
            height: h * 0.26,
            padding: EdgeInsets.symmetric(horizontal: h * 0.2),
            decoration: BoxDecoration(
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A2E66), Color(0xFF2A1840)]),
              borderRadius: BorderRadius.vertical(top: Radius.circular(h * 0.13)),
              border: Border.all(color: const Color(0x88F5D061)),
            ),
            child: FittedBox(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChipIcon(size: h * 0.16),
                  SizedBox(width: h * 0.05),
                  Text(
                    'Chips: ',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: h * 0.15),
                  ),
                  Text(
                    formatChips(balance),
                    style: TextStyle(color: TpColors.goldBright, fontWeight: FontWeight.w800, fontSize: h * 0.15, fontFeatures: tabularFigures),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A red-and-white casino chip, the knob of the stake slider.
class _CasinoChipPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c + Offset(0, r * 0.08), r, Paint()..color = Colors.black45);
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFD7262E));
    final notch = Paint()..color = Colors.white;
    for (var i = 0; i < 8; i++) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(i * math.pi / 4);
      canvas.drawRect(Rect.fromCenter(center: Offset(0, -r * 0.82), width: r * 0.28, height: r * 0.36), notch);
      canvas.restore();
    }
    canvas.drawCircle(c, r * 0.6, Paint()..color = Colors.white);
    canvas.drawCircle(
      c,
      r * 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.08
        ..color = const Color(0xFFD7262E),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.06
        ..color = const Color(0xFF8E0F18),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The BLIND pill from the mockup: dark purple with a radio circle. While you play blind the circle is empty;
/// tap to see your cards and it fills in gold and reads SEEN.
class _BlindToggle extends StatelessWidget {
  const _BlindToggle({required this.height, required this.seen, required this.enabled, required this.onTap});
  final double height;
  final bool seen;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final h = height;
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: seen,
      label: seen ? 'SEEN, cards seen' : 'BLIND, tap to see cards',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('act-see'),
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Container(
          height: h,
          padding: EdgeInsets.only(left: h * 0.16, right: h * 0.36),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A3466), Color(0xFF2A1A40)]),
            borderRadius: BorderRadius.circular(h / 2),
            border: Border.all(color: const Color(0xFF7A62A0), width: 1.2),
            boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 6, offset: Offset(0, 3))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: h * 0.5,
                height: h * 0.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: seen ? TpColors.goldBright : const Color(0xFF1C1030),
                  border: Border.all(color: seen ? const Color(0xFFFFF6D6) : const Color(0xFF8A78A8), width: h * 0.04),
                ),
                child: seen ? Icon(Icons.check_rounded, size: h * 0.34, color: const Color(0xFF4A2A06)) : null,
              ),
              SizedBox(width: h * 0.16),
              Text(
                seen ? 'SEEN' : 'BLIND',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: h * 0.28),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opponent seat: avatar (with turn glow and action bubble), name, chips, status badge, and three cards.
/// Stacked vertically at the sides; laid out sideways when the bot sits top centre, opposite you.
class _OpponentSeat extends StatelessWidget {
  const _OpponentSeat({
    required this.metrics,
    required this.seat,
    required this.sv,
    required this.isTurn,
    required this.isWinner,
    required this.action,
    required this.pulse,
    required this.dealRound,
    required this.dealFrom,
    required this.packTo,
    required this.showWinCards,
    required this.seatCount,
    required this.isDealer,
    this.sideways = false,
  });
  final TableMetrics metrics;
  final Seat seat;
  final SeatView sv;
  final bool isTurn;
  final bool isWinner;
  final String? action;
  final Animation<double> pulse;
  final int dealRound;
  final Offset dealFrom;
  final Offset packTo;
  final bool showWinCards;
  final int seatCount;
  final bool isDealer;
  final bool sideways;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final cardW = m.opponentCardWidth;
    final avatar = m.opponentAvatar;
    final fanned = m.fannedWidth(cardW);
    final avatarBox = SizedBox(
      width: avatar * 1.25,
      height: avatar,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: pulse,
            builder: (context, child) => Transform.scale(scale: isTurn ? 1 + 0.03 * pulse.value : 1, child: child),
            child: Avatar(
              name: seat.displayName,
              size: avatar,
              glow: isTurn || isWinner,
              ring: isWinner ? const Color(0xFF7CFFA8) : const Color(0xFFE2B95A),
            ),
          ),
          if (action != null)
            Positioned(
              right: -avatar * 0.42,
              bottom: -avatar * 0.12,
              child: _ActionBubble(text: action!, height: avatar * 0.4),
            ),
          if (isDealer)
            Positioned(
              left: -avatar * 0.02,
              top: -avatar * 0.08,
              child: _DealerBadge(size: avatar * 0.34),
            ),
        ],
      ),
    );
    final details = <Widget>[
      _NameLine(name: seat.displayName, isBot: seat.isBot, size: m.seatNameSize),
      _ChipsLine(chips: seat.chips, contributed: sv.contributed, size: m.seatChipsSize),
      SizedBox(height: m.seatGap * 0.6),
      _StatusBadge(packed: sv.packed, seen: sv.seen, allIn: sv.allIn, isWinner: isWinner, size: m.seatBadgeSize),
    ];
    final cards = _PackMotion(
      packed: sv.packed,
      towards: packTo,
      size: Size(fanned, cardW * cardAspect),
      child: SizedBox(
        width: fanned,
        height: cardW * cardAspect,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < 3; i++)
              if (i < sv.cardCount)
                Positioned(
                  left: i * cardW * 0.7,
                  top: (i - 1).abs() * cardW * 0.04,
                  child: DealIn(
                    key: ValueKey('op-$dealRound-${seat.index}-$i'),
                    from: dealFrom,
                    restAngle: (i - 1) * 0.08,
                    // One card to each player in turn, three times round the table.
                    delay: Duration(milliseconds: 70 * (i * seatCount + seat.index)),
                    child: FlipCard(
                      faceUp: sv.cards != null,
                      card: sv.cards != null && i < sv.cards!.length ? sv.cards![i] : const Card(14, 0),
                      width: cardW,
                      highlight: showWinCards,
                      delay: Duration(milliseconds: 110 * i),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
    return AnimatedOpacity(
      opacity: sv.packed ? 0.6 : 1,
      duration: const Duration(milliseconds: 300),
      child: sideways
          ? Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                avatarBox,
                SizedBox(width: m.seatGap * 2),
                SizedBox(
                  width: m.u * 0.3 - m.seatGap * 2,
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: details),
                ),
                cards,
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                avatarBox,
                SizedBox(height: m.seatGap),
                ...details,
                SizedBox(height: m.seatGap),
                cards,
              ],
            ),
    );
  }
}

/// Your seat info: avatar (glowing on your turn) beside your name, chips and status. Cards are drawn separately.
class _HumanSeat extends StatelessWidget {
  const _HumanSeat({
    required this.metrics,
    required this.seat,
    required this.sv,
    required this.isTurn,
    required this.isWinner,
    required this.action,
    required this.pulse,
    required this.dealRound,
    required this.isDealer,
  });
  final TableMetrics metrics;
  final Seat seat;
  final SeatView sv;
  final bool isTurn;
  final bool isWinner;
  final String? action;
  final Animation<double> pulse;
  final int dealRound;
  final bool isDealer;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final avatar = m.humanAvatar;
    return Row(
      mainAxisSize: MainAxisSize.max,
      children: [
        SizedBox(
          width: avatar * 1.25,
          height: avatar,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: pulse,
                builder: (context, child) => Transform.scale(scale: isTurn ? 1 + 0.03 * pulse.value : 1, child: child),
                child: Avatar(
                  name: 'You',
                  size: avatar,
                  glow: isTurn || isWinner,
                  ring: isWinner ? const Color(0xFF7CFFA8) : const Color(0xFFE2B95A),
                ),
              ),
              if (action != null)
                Positioned(
                  right: -avatar * 0.42,
                  bottom: -avatar * 0.12,
                  child: _ActionBubble(text: action!, height: avatar * 0.4),
                ),
              if (isDealer)
                Positioned(
                  left: -avatar * 0.02,
                  top: -avatar * 0.08,
                  child: _DealerBadge(size: avatar * 0.34),
                ),
            ],
          ),
        ),
        SizedBox(width: m.seatGap),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _NameLine(name: 'You', isBot: false, size: m.u * 0.054),
              _ChipsLine(chips: seat.chips, contributed: sv.contributed, size: m.u * 0.046),
              _StatusBadge(packed: sv.packed, seen: sv.seen, allIn: sv.allIn, isWinner: isWinner, size: m.u * 0.036),
            ],
          ),
        ),
      ],
    );
  }
}

/// Your three cards, fanned at the bottom centre. You see your own faces only after playing Seen.
class _HumanCards extends StatelessWidget {
  const _HumanCards({
    required this.metrics,
    required this.seat,
    required this.sv,
    required this.dealRound,
    required this.dealFrom,
    required this.packTo,
    required this.highlight,
    required this.seatCount,
  });
  final TableMetrics metrics;
  final Seat seat;
  final SeatView sv;
  final int dealRound;
  final Offset dealFrom;
  final Offset packTo;
  final bool highlight;
  final int seatCount;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final cardW = m.humanCardWidth;
    final showFaces = sv.cards != null;
    return _PackMotion(
      packed: sv.packed,
      towards: packTo,
      size: Size(m.fannedWidth(cardW), cardW * cardAspect),
      child: SizedBox(
        width: m.fannedWidth(cardW),
        height: cardW * cardAspect,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < 3; i++)
              if (i < sv.cardCount)
                Positioned(
                  left: i * cardW * 0.7,
                  top: (i - 1).abs() * cardW * 0.06,
                  child: DealIn(
                    key: ValueKey('hu-$dealRound-$i'),
                    from: dealFrom,
                    restAngle: (i - 1) * 0.11,
                    delay: Duration(milliseconds: 70 * (i * seatCount + seat.index)),
                    child: FlipCard(
                      faceUp: showFaces,
                      card: showFaces && i < sv.cards!.length ? sv.cards![i] : const Card(14, 0),
                      width: cardW,
                      highlight: highlight,
                      delay: Duration(milliseconds: 120 * i),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _NameLine extends StatelessWidget {
  const _NameLine({required this.name, required this.isBot, required this.size});
  final String name;
  final bool isBot;
  final double size;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
        child: Text(
          isBot ? '$name · CPU' : name,
          maxLines: 1,
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: size),
        ),
      ),
    );
  }
}

class _ChipsLine extends StatelessWidget {
  const _ChipsLine({required this.chips, required this.contributed, required this.size});
  final int chips;
  final int contributed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: size * 0.4, vertical: size * 0.05),
        decoration: BoxDecoration(
          color: const Color(0xB31C0714),
          borderRadius: BorderRadius.circular(size),
          border: Border.all(color: const Color(0x88F5D061)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChipIcon(size: size * 0.9),
            SizedBox(width: size * 0.25),
            Text(
              contributed > 0 ? '${formatChips(chips)}  ·  bet ${formatChips(contributed)}' : formatChips(chips),
              style: TextStyle(color: TpColors.goldBright, fontWeight: FontWeight.w800, fontSize: size, fontFeatures: tabularFigures),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.packed, required this.seen, required this.allIn, required this.isWinner, required this.size});
  final bool packed;
  final bool seen;
  final bool allIn;
  final bool isWinner;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = isWinner ? 'WINNER' : (packed ? 'PACKED' : (allIn ? 'ALL-IN' : (seen ? 'SEEN' : 'BLIND')));
    final color = isWinner
        ? const Color(0xFF7CFFA8)
        : packed
        ? TpColors.danger
        : allIn
        ? const Color(0xFFD69BFF)
        : (seen ? TpColors.green : TpColors.gold);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: size * 0.5, vertical: size * 0.12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(size),
          border: Border.all(color: color),
        ),
        child: Text(
          text,
          style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w900, letterSpacing: 0.6),
        ),
      ),
    );
  }
}

class _ActionBubble extends StatelessWidget {
  const _ActionBubble({required this.text, required this.height});
  final String text;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: height * 0.45, vertical: height * 0.18),
        decoration: BoxDecoration(
          color: const Color(0xEE1B0F2B),
          borderRadius: BorderRadius.circular(height),
          border: Border.all(color: TpColors.gold),
        ),
        child: Text(
          text,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: height * 0.5),
        ),
      ),
    );
  }
}

/// Packed cards slide a little toward the pot, tilt and fade, then stay dimmed at the seat.
class _PackMotion extends StatelessWidget {
  const _PackMotion({required this.packed, required this.towards, required this.size, required this.child});
  final bool packed;
  final Offset towards;
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final instant = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final d = instant ? Duration.zero : const Duration(milliseconds: 450);
    return AnimatedSlide(
      offset: packed ? Offset(towards.dx / size.width * 0.5, towards.dy / size.height * 0.5) : Offset.zero,
      duration: d,
      curve: Curves.easeInCubic,
      child: AnimatedRotation(
        turns: packed ? 0.03 : 0,
        duration: d,
        child: AnimatedOpacity(opacity: packed ? 0.25 : 1, duration: d, child: child),
      ),
    );
  }
}
