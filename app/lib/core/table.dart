import 'cards.dart';
import 'hand_evaluator.dart';

/// Authoritative Teen Patti table. Pure state machine: no timers, no I/O. The engine is the only source of
/// truth for chips; animations and sounds only display what it decides.
///
/// Money rules (integer chips):
///  - Boot: every funded player pays [TableConfig.boot] at the start of each hand.
///  - Stake: the current chaal unit, starts at the boot.
///  - Chaal costs the stake when Blind, double when Seen.
///  - Raise to N (stake < N <= maxStake): costs N Blind, 2N Seen, and sets the stake to N.
///  - Show: exactly two players left in the hand, on your turn; pay the chaal, then the hands are compared.
///  - Side Show: a Seen player, with at least three players in the hand, pays the chaal and asks the previous
///    active player (who must also be Seen and not all-in) to compare hands privately. If accepted, the
///    weaker hand packs. On equal hands the player who asked packs. If rejected, play continues.
///  - All-in: a player who cannot pay the chaal may put in all remaining chips. They stay in the hand but
///    no longer bet. When fewer than two players can still bet, the hand goes straight to showdown.
///  - Showdown: without an all-in, the best hand wins the whole pot. With all-ins, an all-in player can win
///    from each opponent at most what they put in, so the pot splits into a main pot and side pots at the
///    all-in amounts; an amount nobody else could match goes back to the player who bet it. Ties split a
///    pot; any odd chip goes to the first tied winner by seat. Chips are never created or destroyed.
enum SeatStatus { active, packed }

enum ActionType { seen, chaal, raise, pack, show, sideShow, acceptSideShow, rejectSideShow, allIn }

enum TablePhase { waiting, playing, roundOver, matchOver }

enum RoundEndReason { lastOneStanding, show, allInShowdown }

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
  sideShowNotAllowed,
  sideShowPending,
  noPendingSideShow,
  allInNotAllowed,
  playerAllIn,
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
  /// True once the player has put in all their chips this hand. They stay in the hand but no longer bet.
  bool allIn = false;
  /// Chips this player put into the pot this hand (boot included).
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

/// One pot (main or side) and who won it.
class PotResult {
  PotResult({required this.amount, required this.eligibleSeats, required this.winners});
  final int amount;
  final List<int> eligibleSeats;
  final List<RoundWinner> winners;
}

class RoundResult {
  RoundResult({
    required this.roundNumber,
    required this.pot,
    required this.winners,
    required this.revealed,
    required this.reason,
    this.pots = const [],
  });
  final int roundNumber;
  final int pot;
  /// Total won per seat across all pots.
  final List<RoundWinner> winners;
  /// Hands revealed at a showdown. Empty when the hand ended by packing.
  final List<RevealedHand> revealed;
  final RoundEndReason reason;
  /// Main pot first, then side pots. Empty when the hand ended by packing (one pot, one winner).
  final List<PotResult> pots;
}

class SideShowRequest {
  const SideShowRequest(this.fromSeat, this.toSeat);
  final int fromSeat;
  final int toSeat;
}

/// What happened in the last Side Show. Cards are included only in the views of the two players involved.
class SideShowOutcome {
  SideShowOutcome({
    required this.fromSeat,
    required this.toSeat,
    required this.accepted,
    this.loserSeat,
    this.fromCards,
    this.toCards,
  });
  final int fromSeat;
  final int toSeat;
  final bool accepted;
  final int? loserSeat;
  final List<Card>? fromCards;
  final List<Card>? toCards;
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
  /// A Side Show waiting for the other player's answer. While set, only that player may accept or reject.
  SideShowRequest? pendingSideShow;
  /// The most recent Side Show of this hand, kept for display.
  SideShowOutcome? lastSideShow;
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
    pendingSideShow = null;
    lastSideShow = null;
    _processedActions.clear();

    final deck = shuffled(standardDeck(), _randomInt);
    var cursor = 0;
    for (final seat in seats) {
      if (seat == null) continue;
      seat.seen = false;
      seat.allIn = false;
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
    turnSeat = _nextBettorSeat(dealer);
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

    // Looking at your cards is allowed at any time, even during a Side Show.
    if (action.type == ActionType.seen) {
      if (seat.seen) return const ActionResult(false, error: ActionError.alreadySeen);
      seat.seen = true;
      version++;
      _processedActions.add(actionId);
      return const ActionResult(true);
    }

    // A pending Side Show must be answered first, and only by the player who was asked.
    final pending = pendingSideShow;
    if (pending != null) {
      if (action.type != ActionType.acceptSideShow && action.type != ActionType.rejectSideShow) {
        return const ActionResult(false, error: ActionError.sideShowPending);
      }
      if (seat.index != pending.toSeat) return const ActionResult(false, error: ActionError.notYourTurn);
      final result = action.type == ActionType.acceptSideShow ? _acceptSideShow(pending) : _rejectSideShow(pending);
      _processedActions.add(actionId);
      _assertConservation();
      return result;
    }
    if (action.type == ActionType.acceptSideShow || action.type == ActionType.rejectSideShow) {
      return const ActionResult(false, error: ActionError.noPendingSideShow);
    }

    if (turnSeat != seat.index) return const ActionResult(false, error: ActionError.notYourTurn);
    if (seat.allIn) return const ActionResult(false, error: ActionError.playerAllIn);

    ActionResult result;
    switch (action.type) {
      case ActionType.chaal:
        result = _payAndAdvance(seat, chaalCost(seat));
      case ActionType.raise:
        result = _raise(seat, action.amount);
      case ActionType.pack:
        seat.status = SeatStatus.packed;
        _afterAction();
        result = const ActionResult(true);
      case ActionType.show:
        result = _show(seat);
      case ActionType.sideShow:
        result = _requestSideShow(seat);
      case ActionType.allIn:
        result = _allIn(seat);
      case ActionType.seen:
      case ActionType.acceptSideShow:
      case ActionType.rejectSideShow:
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

  /// What a Chaal (or Show, or Side Show) costs this player right now.
  int chaalCost(Seat seat) => _costAt(seat, _stake);

  /// The player a Side Show from [seat] would be asked against: the previous player still in the hand.
  Seat? sideShowTarget(Seat seat) {
    final n = seats.length;
    for (var step = 1; step < n; step++) {
      final s = seats[(seat.index - step + n) % n];
      if (s != null && s.status == SeatStatus.active) return s;
    }
    return null;
  }

  // ---------- views ----------

  /// What [viewerId] may see. Other players' cards are hidden unless revealed at a showdown, or shown to the
  /// two players in a Side Show.
  TableView viewFor(String? viewerId) {
    final views = <SeatView?>[];
    final viewer = viewerId == null ? null : seatOf(viewerId);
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
        allIn: seat.allIn,
        contributed: seat.contributed,
        cardCount: seat.cards.length,
        cards: cards,
      ));
    }
    // A Side Show is private: only its two players see the cards that were compared.
    SideShowOutcome? sideShow = lastSideShow;
    if (sideShow != null && viewer != null && viewer.index != sideShow.fromSeat && viewer.index != sideShow.toSeat) {
      sideShow = SideShowOutcome(
        fromSeat: sideShow.fromSeat,
        toSeat: sideShow.toSeat,
        accepted: sideShow.accepted,
        loserSeat: sideShow.loserSeat,
      );
    }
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
      pendingSideShow: pendingSideShow,
      lastSideShow: sideShow,
    );
  }

  // ---------- internals ----------

  List<ActionType> _allowedActionsFor(Seat seat) {
    final actions = <ActionType>[];
    if (phase != TablePhase.playing || seat.status == SeatStatus.packed) return actions;
    if (!seat.seen) actions.add(ActionType.seen);
    final pending = pendingSideShow;
    if (pending != null) {
      if (pending.toSeat == seat.index) actions.addAll([ActionType.acceptSideShow, ActionType.rejectSideShow]);
      return actions;
    }
    if (turnSeat != seat.index || seat.allIn) return actions;
    final cost = chaalCost(seat);
    // Only offer moves the player can pay for. Pack is always possible.
    if (seat.chips >= cost) {
      actions.add(ActionType.chaal);
    } else if (seat.chips > 0) {
      actions.add(ActionType.allIn);
    }
    actions.add(ActionType.pack);
    if (_stake < config.maxStake && seat.chips >= _costAt(seat, _stake + 1)) actions.add(ActionType.raise);
    final contenders = _contenders();
    if (contenders.length == 2 && seat.chips >= cost) actions.add(ActionType.show);
    if (_canSideShow(seat, contenders.length)) actions.add(ActionType.sideShow);
    return actions;
  }

  bool _canSideShow(Seat seat, int contenders) {
    if (!seat.seen || contenders < 3 || seat.chips < chaalCost(seat)) return false;
    final target = sideShowTarget(seat);
    return target != null && target.seen && !target.allIn;
  }

  int _costAt(Seat seat, int stake) => seat.seen ? stake * 2 : stake;

  void _pay(Seat seat, int amount) {
    seat.chips -= amount;
    seat.contributed += amount;
    pot += amount;
    // Spending the last chip on any bet means the player is all-in for the rest of the hand.
    if (seat.chips == 0 && seat.status == SeatStatus.active) seat.allIn = true;
  }

  ActionResult _payAndAdvance(Seat seat, int amount) {
    if (seat.chips < amount) return const ActionResult(false, error: ActionError.insufficientChips);
    _pay(seat, amount);
    _afterAction();
    return const ActionResult(true);
  }

  ActionResult _raise(Seat seat, int amount) {
    if (amount <= _stake || amount > config.maxStake) {
      return const ActionResult(false, error: ActionError.invalidRaise);
    }
    final cost = _costAt(seat, amount);
    if (seat.chips < cost) return const ActionResult(false, error: ActionError.insufficientChips);
    _stake = amount;
    return _payAndAdvance(seat, cost);
  }

  ActionResult _allIn(Seat seat) {
    // All-in is for a player who cannot pay the full chaal. It is never a way to go below zero.
    if (seat.chips <= 0 || seat.chips >= chaalCost(seat)) {
      return const ActionResult(false, error: ActionError.allInNotAllowed);
    }
    _pay(seat, seat.chips);
    seat.allIn = true;
    _afterAction();
    return const ActionResult(true);
  }

  ActionResult _show(Seat seat) {
    final contenders = _contenders();
    if (contenders.length != 2) return const ActionResult(false, error: ActionError.showNotAllowed);
    final cost = chaalCost(seat);
    if (seat.chips < cost) return const ActionResult(false, error: ActionError.insufficientChips);
    _pay(seat, cost);
    version++;
    _settleShowdown(contenders, RoundEndReason.show);
    return const ActionResult(true);
  }

  ActionResult _requestSideShow(Seat seat) {
    if (!_canSideShow(seat, _contenders().length)) {
      return const ActionResult(false, error: ActionError.sideShowNotAllowed);
    }
    final target = sideShowTarget(seat)!;
    _pay(seat, chaalCost(seat));
    pendingSideShow = SideShowRequest(seat.index, target.index);
    version++;
    return const ActionResult(true);
  }

  ActionResult _acceptSideShow(SideShowRequest request) {
    final from = seats[request.fromSeat]!;
    final to = seats[request.toSeat]!;
    final cmp = compareHands(evaluateHand(from.cards), evaluateHand(to.cards));
    // Equal hands: the player who asked for the Side Show packs.
    final loser = cmp > 0 ? to : from;
    loser.status = SeatStatus.packed;
    lastSideShow = SideShowOutcome(
      fromSeat: from.index,
      toSeat: to.index,
      accepted: true,
      loserSeat: loser.index,
      fromCards: List.of(from.cards),
      toCards: List.of(to.cards),
    );
    pendingSideShow = null;
    turnSeat = from.index;
    _afterAction();
    return const ActionResult(true);
  }

  ActionResult _rejectSideShow(SideShowRequest request) {
    lastSideShow = SideShowOutcome(fromSeat: request.fromSeat, toSeat: request.toSeat, accepted: false);
    pendingSideShow = null;
    turnSeat = request.fromSeat;
    _afterAction();
    return const ActionResult(true);
  }

  void _afterAction() {
    version++;
    final contenders = _contenders();
    if (contenders.length == 1) {
      _finishLastStanding(contenders[0]);
      return;
    }
    // When fewer than two players can still bet, nobody can be called: go straight to showdown.
    if (contenders.where((s) => !s.allIn).length <= 1) {
      _settleShowdown(contenders, RoundEndReason.allInShowdown);
      return;
    }
    turnSeat = _nextBettorSeat(turnSeat >= 0 ? turnSeat : dealer);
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
      pots: [PotResult(amount: share, eligibleSeats: [winner.index], winners: [RoundWinner(winner.index, winner.playerId, share)])],
    );
    pot = 0;
    _endRound();
  }

  /// Builds the main pot and side pots.
  ///
  /// In Teen Patti players put in different amounts all the time (Seen pays double, Show adds a chaal), and
  /// without an all-in the whole pot goes to the winner. Pots only split at all-in players: an all-in
  /// player can win from each other player at most what they themselves put in. So the layers are cut at
  /// the all-in contributions. Players who are not all-in are eligible for every layer. A layer that
  /// nobody still in the hand can win (only packed players paid that much) joins the layer below.
  List<({int amount, List<Seat> eligible})> buildPots(List<Seat> contenders) {
    final everyone = seats.whereType<Seat>().where((s) => s.contributed > 0).toList();
    final caps = contenders.where((s) => s.allIn).map((s) => s.contributed).toSet().toList()..sort();
    final topContribution = everyone.fold<int>(0, (m, s) => s.contributed > m ? s.contributed : m);
    final levels = [...caps.where((c) => c < topContribution), topContribution];
    final pots = <({int amount, List<Seat> eligible})>[];
    var previous = 0;
    var carry = 0;
    for (final level in levels) {
      var amount = carry;
      for (final s in everyone) {
        final upTo = s.contributed < level ? s.contributed : level;
        final below = s.contributed < previous ? s.contributed : previous;
        amount += upTo - below;
      }
      previous = level;
      final eligible = contenders.where((s) => !s.allIn || s.contributed >= level).toList()
        ..sort((a, b) => a.index.compareTo(b.index));
      if (eligible.isEmpty) {
        // Nobody still in the hand can win this layer: fold it into the pot below.
        if (pots.isNotEmpty) {
          final last = pots.removeLast();
          pots.add((amount: last.amount + amount, eligible: last.eligible));
          carry = 0;
        } else {
          carry = amount;
        }
        continue;
      }
      carry = 0;
      // Merge with the previous pot when the same players are eligible, to keep pots readable.
      if (pots.isNotEmpty && _sameSeats(pots.last.eligible, eligible)) {
        final last = pots.removeLast();
        pots.add((amount: last.amount + amount, eligible: eligible));
      } else {
        pots.add((amount: amount, eligible: eligible));
      }
    }
    return pots;
  }

  static bool _sameSeats(List<Seat> a, List<Seat> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].index != b[i].index) return false;
    }
    return true;
  }

  void _settleShowdown(List<Seat> contenders, RoundEndReason reason) {
    final hands = {for (final s in contenders) s.index: evaluateHand(s.cards)};
    final pots = buildPots(contenders);
    final totals = <int, int>{};
    final potResults = <PotResult>[];
    var distributed = 0;
    for (final p in pots) {
      var best = p.eligible.first;
      for (final s in p.eligible.skip(1)) {
        if (compareHands(hands[s.index]!, hands[best.index]!) > 0) best = s;
      }
      final winners = p.eligible.where((s) => compareHands(hands[s.index]!, hands[best.index]!) == 0).toList()
        ..sort((a, b) => a.index.compareTo(b.index));
      final base = p.amount ~/ winners.length;
      var remainder = p.amount - base * winners.length;
      final records = <RoundWinner>[];
      for (final w in winners) {
        final share = base + (remainder > 0 ? 1 : 0);
        if (remainder > 0) remainder--;
        w.chips += share;
        distributed += share;
        totals[w.index] = (totals[w.index] ?? 0) + share;
        records.add(RoundWinner(w.index, w.playerId, share));
      }
      potResults.add(PotResult(amount: p.amount, eligibleSeats: [for (final s in p.eligible) s.index], winners: records));
    }
    if (distributed != pot) throw StateError('Payout $distributed does not match pot $pot');
    final winnerRecords = [
      for (final e in totals.entries) RoundWinner(e.key, seats[e.key]!.playerId, e.value),
    ]..sort((a, b) => b.share.compareTo(a.share));
    lastResult = RoundResult(
      roundNumber: roundNumber,
      pot: pot,
      winners: winnerRecords,
      revealed: [for (final s in contenders) RevealedHand(s.index, s.playerId, List.of(s.cards), hands[s.index]!)],
      reason: reason,
      pots: potResults,
    );
    pot = 0;
    _endRound();
  }

  void _endRound() {
    phase = TablePhase.roundOver;
    turnSeat = -1;
    pendingSideShow = null;
    version++;
  }

  /// Players still in the hand (including all-in players).
  List<Seat> _contenders() => [
        for (final s in seats)
          if (s != null && s.status == SeatStatus.active) s,
      ];

  /// Next player who can still bet: in the hand and not all-in.
  int _nextBettorSeat(int from) {
    final n = seats.length;
    for (var step = 1; step <= n; step++) {
      final idx = (from + step) % n;
      final s = seats[idx];
      if (s != null && s.status == SeatStatus.active && !s.allIn) return idx;
    }
    throw StateError('No player left who can bet');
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
    this.allIn = false,
    this.cards,
  });
  final int index;
  final String playerId;
  final String displayName;
  final bool isBot;
  final int chips;
  final bool packed;
  final bool seen;
  final bool allIn;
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
    this.pendingSideShow,
    this.lastSideShow,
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
  final SideShowRequest? pendingSideShow;
  final SideShowOutcome? lastSideShow;
}
