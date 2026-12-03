import 'cards.dart';
import 'hand_evaluator.dart';

/// Authoritative Teen Patti table. Pure state machine: no timers, no I/O.
///
/// Money rules (integer chips):
///  - Boot: every funded player pays [boot] into the pot at the start of each round.
///  - Stake: current chaal unit, starts at boot.
///  - Blind chaal costs the stake; Seen chaal costs double.
///  - Raise to N (boot < N <= maxStake, N > stake): costs N blind, 2N seen. Sets stake = N.
///  - Show (exactly two players left, your turn): pays the chaal, then hands are compared.
///  - Pack forfeits the round. Chips never go negative and never appear or vanish.
enum SeatStatus { active, packed }

enum ActionType { seen, chaal, raise, pack, show }

enum TablePhase { waiting, playing, roundOver, matchOver }

enum RoundEndReason { lastOneStanding, show }

enum ActionError {
  none,
  gameNotPlaying,
  notSeated,
  notYourTurn,
  playerPacked,
  alreadySeen,
  insufficientChips,
  invalidRaise,
  showNotAllowed,
  versionMismatch,
  invalidAction,
}

class TableConfig {
  const TableConfig({required this.boot, required this.maxStake, this.maxSeats = 5});
  final int boot;
  final int maxStake;
  final int maxSeats;
}

class GameAction {
  const GameAction(this.type, [this.amount = 0]);
  final ActionType type;
  final int amount;
}

class ActionResult {
  const ActionResult(this.ok, {this.duplicate = false, this.error = ActionError.none});
  final bool ok;
  final bool duplicate;
  final ActionError error;
}

class Seat {
  Seat({
    required this.index,
    required this.playerId,
    required this.displayName,
    required this.isBot,
    required this.chips,
  });

  final int index;
  final String playerId;
  final String displayName;
  final bool isBot;
  int chips;
  SeatStatus status = SeatStatus.active;
  bool seen = false;
  /// Chips this player put into the pot this round (boot included).
  int contributed = 0;
  List<Card> cards = [];
}

class RoundWinner {
  RoundWinner(this.seat, this.playerId, this.share);
  final int seat;
  final String playerId;
  final int share;
}

class RevealedHand {
  RevealedHand(this.seat, this.playerId, this.cards, this.hand);
  final int seat;
  final String playerId;
  final List<Card> cards;
  final HandValue hand;
}

class RoundResult {
  RoundResult({
    required this.roundNumber,
    required this.pot,
    required this.winners,
    required this.revealed,
    required this.reason,
  });
  final int roundNumber;
  final int pot;
  final List<RoundWinner> winners;
  /// Hands revealed at a showdown. Empty when the round ended by packing.
  final List<RevealedHand> revealed;
  final RoundEndReason reason;
}

class Table {
  Table(this.config, this._randomInt)
      : seats = List<Seat?>.filled(config.maxSeats, null),
        _stake = config.boot {
    if (config.boot <= 0) throw ArgumentError('boot must be positive');
    if (config.maxStake < config.boot) throw ArgumentError('maxStake must be >= boot');
    if (config.maxSeats < 2 || config.maxSeats > 5) throw ArgumentError('maxSeats must be 2..5');
  }

  final TableConfig config;
  final List<Seat?> seats;
  final RandomInt _randomInt;
  final Set<String> _processedActions = {};

  TablePhase phase = TablePhase.waiting;
  int version = 0;
  int roundNumber = 0;
  int dealer = 0;
  /// Seat whose turn it is, or -1.
  int turnSeat = -1;
  int _stake;
  int pot = 0;
  RoundResult? lastResult;
  /// Chips of players who left the table, so no chips vanish.
  final Map<String, int> departed = {};
  /// Sum of every buy-in ever seated. Chips in play must always equal this.
  int totalBuyIns = 0;

  int get stake => _stake;

  // ---------- seating ----------

  int addPlayer(String playerId, String displayName, int chips, {bool isBot = false}) {
    if (phase == TablePhase.playing) throw StateError('Cannot seat players during a round');
    if (chips < 0) throw ArgumentError('chips must be non-negative');
    if (seats.any((s) => s != null && s.playerId == playerId)) throw StateError('Player already seated');
    final index = seats.indexWhere((s) => s == null);
    if (index < 0) throw StateError('Table is full');
    seats[index] = Seat(index: index, playerId: playerId, displayName: displayName, isBot: isBot, chips: chips);
    totalBuyIns += chips;
    version++;
    return index;
  }

  void removePlayer(String playerId) {
    if (phase == TablePhase.playing) throw StateError('Cannot unseat during a round; pack first');
    final i = seats.indexWhere((s) => s != null && s.playerId == playerId);
    if (i >= 0) {
      departed[seats[i]!.playerId] = seats[i]!.chips;
      seats[i] = null;
    }
    version++;
  }

  Seat? seatOf(String playerId) {
    for (final s in seats) {
      if (s != null && s.playerId == playerId) return s;
    }
    return null;
  }

  int seatedCount() => seats.where((s) => s != null).length;

  // ---------- round lifecycle ----------

  void startRound() {
    if (phase == TablePhase.playing) throw StateError('A round is already in progress');
    final funded = seats.where((s) => s != null && s.chips >= config.boot).length;
    if (funded < 2) throw StateError('At least two funded players are required');

    for (final seat in seats) {
      if (seat != null && seat.chips < config.boot) seat.status = SeatStatus.packed;
    }

    roundNumber++;
    pot = 0;
    _stake = config.boot;
    lastResult = null;
    _processedActions.clear();

    final deck = shuffled(standardDeck(), _randomInt);
    var cursor = 0;
    for (final seat in seats) {
      if (seat == null) continue;
      seat.seen = false;
      seat.contributed = 0;
      seat.cards = [];
      if (seat.chips < config.boot) continue;
      seat.status = SeatStatus.active;
      seat.chips -= config.boot;
      seat.contributed = config.boot;
      pot += config.boot;
      seat.cards = [deck[cursor], deck[cursor + 1], deck[cursor + 2]];
      cursor += 3;
    }

    phase = TablePhase.playing;
    turnSeat = _nextActiveSeat(dealer);
    version++;
    _assertConservation();
  }

  /// Duplicate [actionId] values return duplicate=true without changing state.
  /// [expectedVersion], when given, rejects actions decided on a stale table.
  ActionResult applyAction(String playerId, GameAction action, String actionId, {int? expectedVersion}) {
    if (_processedActions.contains(actionId)) return const ActionResult(true, duplicate: true);
    if (phase != TablePhase.playing) return const ActionResult(false, error: ActionError.gameNotPlaying);
    if (expectedVersion != null && expectedVersion != version) {
      return const ActionResult(false, error: ActionError.versionMismatch);
    }
    final seat = seatOf(playerId);
    if (seat == null) return const ActionResult(false, error: ActionError.notSeated);
    if (seat.status == SeatStatus.packed) return const ActionResult(false, error: ActionError.playerPacked);

    if (action.type == ActionType.seen) {
      if (seat.seen) return const ActionResult(false, error: ActionError.alreadySeen);
      seat.seen = true;
      version++;
      _processedActions.add(actionId);
      return const ActionResult(true);
    }

    if (turnSeat != seat.index) return const ActionResult(false, error: ActionError.notYourTurn);

    ActionResult result;
    switch (action.type) {
      case ActionType.chaal:
        result = _payAndAdvance(seat, _chaalCost(seat, _stake));
      case ActionType.raise:
        result = _raise(seat, action.amount);
      case ActionType.pack:
        seat.status = SeatStatus.packed;
        _afterAction();
        result = const ActionResult(true);
      case ActionType.show:
        result = _show(seat);
      case ActionType.seen:
        result = const ActionResult(false, error: ActionError.invalidAction);
    }
    if (result.ok) _processedActions.add(actionId);
    _assertConservation();
    return result;
  }

  void nextRound() {
    if (phase != TablePhase.roundOver) throw StateError('Round is not finished');
    for (var i = 0; i < seats.length; i++) {
      final seat = seats[i];
      if (seat != null && seat.chips < config.boot) {
        departed[seat.playerId] = seat.chips;
        seats[i] = null;
      }
    }
    if (seatedCount() < 2) {
      phase = TablePhase.matchOver;
      version++;
      return;
    }
    dealer = _nextSeatWithChips(dealer);
    phase = TablePhase.waiting;
    version++;
  }

  /// A player's stack for settlement.
  int finalChips(String playerId) {
    final seat = seatOf(playerId);
    if (seat != null) return seat.chips;
    return departed[playerId] ?? 0;
  }

  int totalChipsInPlay() {
    var onSeats = 0;
    for (final s in seats) {
      if (s != null) onSeats += s.chips;
    }
    var gone = 0;
    for (final v in departed.values) {
      gone += v;
    }
    return onSeats + pot + gone;
  }

  // ---------- views ----------

  /// What [viewerId] may see. Other players' cards are hidden unless revealed at a showdown.
  TableView viewFor(String? viewerId) {
    final views = <SeatView?>[];
    for (final seat in seats) {
      if (seat == null) {
        views.add(null);
        continue;
      }
      List<Card>? cards;
      if (viewerId != null && viewerId == seat.playerId && seat.seen) cards = List.of(seat.cards);
      if (lastResult != null && lastResult!.revealed.any((r) => r.seat == seat.index)) {
        cards = List.of(seat.cards);
      }
      views.add(SeatView(
        index: seat.index,
        playerId: seat.playerId,
        displayName: seat.displayName,
        isBot: seat.isBot,
        chips: seat.chips,
        packed: seat.status == SeatStatus.packed,
        seen: seat.seen,
        contributed: seat.contributed,
        cardCount: seat.cards.length,
        cards: cards,
      ));
    }
    final viewer = viewerId == null ? null : seatOf(viewerId);
    return TableView(
      phase: phase,
      version: version,
      roundNumber: roundNumber,
      boot: config.boot,
      stake: _stake,
      maxStake: config.maxStake,
      pot: pot,
      dealer: dealer,
      turnSeat: phase == TablePhase.playing ? turnSeat : -1,
      seats: views,
      lastResult: lastResult,
      allowedActions: viewer == null ? const [] : _allowedActionsFor(viewer),
    );
  }

  // ---------- internals ----------

  List<ActionType> _allowedActionsFor(Seat seat) {
    final actions = <ActionType>[];
    if (phase != TablePhase.playing || seat.status == SeatStatus.packed) return actions;
    if (!seat.seen) actions.add(ActionType.seen);
    if (turnSeat == seat.index) {
      // Only offer moves the player can actually pay for. Pack is always possible.
      if (seat.chips >= _chaalCost(seat, _stake)) actions.add(ActionType.chaal);
      actions.add(ActionType.pack);
      if (_stake < config.maxStake && seat.chips >= _chaalCost(seat, _stake + 1)) actions.add(ActionType.raise);
      if (_activeSeats().length == 2 && seat.chips >= _chaalCost(seat, _stake)) actions.add(ActionType.show);
    }
    return actions;
  }

  int _chaalCost(Seat seat, int stake) => seat.seen ? stake * 2 : stake;

  ActionResult _payAndAdvance(Seat seat, int amount) {
    if (seat.chips < amount) return const ActionResult(false, error: ActionError.insufficientChips);
    seat.chips -= amount;
    seat.contributed += amount;
    pot += amount;
    _afterAction();
    return const ActionResult(true);
  }

  ActionResult _raise(Seat seat, int amount) {
    if (amount <= _stake || amount > config.maxStake) {
      return const ActionResult(false, error: ActionError.invalidRaise);
    }
    final cost = _chaalCost(seat, amount);
    if (seat.chips < cost) return const ActionResult(false, error: ActionError.insufficientChips);
    _stake = amount;
    return _payAndAdvance(seat, cost);
  }

  ActionResult _show(Seat seat) {
    final active = _activeSeats();
    if (active.length != 2) return const ActionResult(false, error: ActionError.showNotAllowed);
    final cost = _chaalCost(seat, _stake);
    if (seat.chips < cost) return const ActionResult(false, error: ActionError.insufficientChips);
    seat.chips -= cost;
    seat.contributed += cost;
    pot += cost;
    _finishShowdown(active);
    return const ActionResult(true);
  }

  void _afterAction() {
    version++;
    final active = _activeSeats();
    if (active.length == 1) {
      _finishLastStanding(active[0]);
      return;
    }
    turnSeat = _nextActiveSeat(turnSeat >= 0 ? turnSeat : dealer);
  }

  void _finishLastStanding(Seat winner) {
    final share = pot;
    winner.chips += share;
    lastResult = RoundResult(
      roundNumber: roundNumber,
      pot: share,
      winners: [RoundWinner(winner.index, winner.playerId, share)],
      revealed: const [],
      reason: RoundEndReason.lastOneStanding,
    );
    pot = 0;
    _endRound();
  }

  void _finishShowdown(List<Seat> participants) {
    final evaluated = [for (final s in participants) (seat: s, hand: evaluateHand(s.cards))];
    var best = evaluated[0];
    for (final entry in evaluated.skip(1)) {
      if (compareHands(entry.hand, best.hand) > 0) best = entry;
    }
    final winners = evaluated.where((e) => compareHands(e.hand, best.hand) == 0).toList()
      ..sort((a, b) => a.seat.index.compareTo(b.seat.index));

    // Split evenly; odd chips go to the earliest winner in seat order.
    final pool = pot;
    final base = pool ~/ winners.length;
    var remainder = pool - base * winners.length;
    final winnerRecords = <RoundWinner>[];
    for (final w in winners) {
      final share = base + (remainder > 0 ? 1 : 0);
      if (remainder > 0) remainder--;
      w.seat.chips += share;
      winnerRecords.add(RoundWinner(w.seat.index, w.seat.playerId, share));
    }
    lastResult = RoundResult(
      roundNumber: roundNumber,
      pot: pool,
      winners: winnerRecords,
      revealed: [for (final e in evaluated) RevealedHand(e.seat.index, e.seat.playerId, List.of(e.seat.cards), e.hand)],
      reason: RoundEndReason.show,
    );
    pot = 0;
    _endRound();
  }

  void _endRound() {
    phase = TablePhase.roundOver;
    turnSeat = -1;
    version++;
  }

  List<Seat> _activeSeats() => [
        for (final s in seats)
          if (s != null && s.status == SeatStatus.active) s,
      ];

  int _nextActiveSeat(int from) {
    final n = seats.length;
    for (var step = 1; step <= n; step++) {
      final idx = (from + step) % n;
      final s = seats[idx];
      if (s != null && s.status == SeatStatus.active) return idx;
    }
    throw StateError('No active seat to pass the turn to');
  }

  int _nextSeatWithChips(int from) {
    final n = seats.length;
    for (var step = 1; step <= n; step++) {
      final idx = (from + step) % n;
      if (seats[idx] != null) return idx;
    }
    return from;
  }

  void _assertConservation() {
    if (totalChipsInPlay() != totalBuyIns) throw StateError('Chip conservation violated');
    for (final s in seats) {
      if (s != null && s.chips < 0) throw StateError('Negative chips');
    }
  }
}

class SeatView {
  SeatView({
    required this.index,
    required this.playerId,
    required this.displayName,
    required this.isBot,
    required this.chips,
    required this.packed,
    required this.seen,
    required this.contributed,
    required this.cardCount,
    this.cards,
  });
  final int index;
  final String playerId;
  final String displayName;
  final bool isBot;
  final int chips;
  final bool packed;
  final bool seen;
  final int contributed;
  final int cardCount;
  /// Only for the viewer's own seat once seen, or for revealed showdown hands.
  final List<Card>? cards;
}

class TableView {
  TableView({
    required this.phase,
    required this.version,
    required this.roundNumber,
    required this.boot,
    required this.stake,
    required this.maxStake,
    required this.pot,
    required this.dealer,
    required this.turnSeat,
    required this.seats,
    required this.lastResult,
    required this.allowedActions,
  });
  final TablePhase phase;
  final int version;
  final int roundNumber;
  final int boot;
  final int stake;
  final int maxStake;
  final int pot;
  final int dealer;
  final int turnSeat;
  final List<SeatView?> seats;
  final RoundResult? lastResult;
  final List<ActionType> allowedActions;
}
