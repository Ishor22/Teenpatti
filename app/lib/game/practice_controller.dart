import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/bot.dart';
import '../core/cards.dart';
import '../core/hand_evaluator.dart';
import '../core/practice_chips.dart';
import '../core/table.dart';

/// The player's choice on the home screen before a new game: how many bots to play against. Saved on the device.
class GameSetup {
  GameSetup._(this._store, this.botCount);

  static const String botCountKey = 'setup.botCount';
  static const int minBots = 1;
  static const int maxBots = 4;
  static const int defaultBots = 4;

  final KeyValueStore _store;
  int botCount;

  static GameSetup load(KeyValueStore store) {
    final saved = store.getInt(botCountKey);
    final valid = saved != null && saved >= minBots && saved <= maxBots;
    return GameSetup._(store, valid ? saved : defaultBots);
  }

  Future<void> setBotCount(int bots) async {
    if (bots < minBots || bots > maxBots) throw ArgumentError('bots must be $minBots..$maxBots');
    botCount = bots;
    await _store.setInt(botCountKey, bots);
  }
}

/// Stages of an offline practice match.
enum PracticeStage { dealing, playing, result, finished }

/// What the Game Result panel shows after a round.
class RoundSummary {
  RoundSummary({
    required this.winnerName,
    required this.cards,
    required this.handName,
    required this.net,
    required this.balance,
    required this.youWon,
    this.potLines = const [],
  });
  final String winnerName;
  final List<Card> cards;
  final String handName;

  /// Chips won (positive) or lost (negative) by the human this round.
  final int net;
  final int balance;
  final bool youWon;

  /// One line per pot when there are side pots or a split, for example "Side pot 1: 80 to Asha".
  final List<String> potLines;
}

/// Something that happened at the table, for sounds and animations. The engine has already applied it.
enum GameEventType { deal, seen, blind, chaal, raise, pack, show, sideShowRequest, sideShowAccept, sideShowReject, allIn, win, lose }

class GameEvent {
  const GameEvent(this.type, {this.seat, this.amount = 0});
  final GameEventType type;
  final int? seat;
  final int amount;
}

/// The result of a Side Show, as the human is allowed to see it. Cards appear only if you were one of the two players.
class SideShowNotice {
  SideShowNotice({
    required this.fromName,
    required this.toName,
    required this.accepted,
    required this.youInvolved,
    this.loserName,
    this.yourCards,
    this.theirCards,
    this.opponentName,
    required this.serial,
  });
  final String fromName;
  final String toName;
  final bool accepted;
  final bool youInvolved;
  final String? loserName;
  final List<Card>? yourCards;
  final List<Card>? theirCards;

  /// When you took part: the other player's name.
  final String? opponentName;

  /// Increases with every new Side Show, so the screen knows when to show a new notice.
  final int serial;

  String get message {
    if (!accepted) {
      if (toName == 'You') return 'You refused $fromName\'s Side Show';
      return fromName == 'You' ? '$toName refused your Side Show' : '$toName refused $fromName\'s Side Show';
    }
    final pair = toName == 'You' ? 'You and $fromName' : '$fromName and $toName';
    return '$pair compared cards privately. $loserName packed.';
  }
}

/// Runs one offline practice match: one human plus 1 to 4 computer opponents ([botCount]).
/// Chips are saved when the match ends or the player leaves. Practice chips have no monetary value.
class PracticeController extends ChangeNotifier {
  PracticeController({required this.chips, this.onPlayerWon, this.onRoundDealt, Random? random, this.botCount = GameSetup.defaultBots})
    : assert(botCount >= GameSetup.minBots && botCount <= GameSetup.maxBots),
      _random = random ?? Random();

  /// How many computer opponents sit at the table (1 to 4). The table has exactly botCount + 1 seats.
  final int botCount;

  static const String youId = 'you';
  static const Duration startDelay = Duration(milliseconds: 1400);
  static const Duration resultDelay = Duration(seconds: 5);

  /// Time the deal animation takes on screen; the first bot waits for it.
  static const Duration dealAnimation = Duration(milliseconds: 1400);
  Duration _holdForDeal = Duration.zero;

  final PracticeChips chips;

  /// Called when the human wins a round (for haptics and sound).
  VoidCallback? onPlayerWon;

  /// Called when cards are dealt (for sound).
  VoidCallback? onRoundDealt;

  /// Called for every table event (deal, bets, Side Show, all-in, win or loss), for sounds and animations.
  void Function(GameEvent event)? onEvent;

  /// The latest Side Show result as you may see it.
  SideShowNotice? sideShowNotice;
  int _sideShowSerial = 0;
  SideShowOutcome? _lastSideShowSeen;
  final Random _random;
  late final List<BotPersonality> _opponents = BotPersonality.practiceOpponents.take(botCount).toList();

  Table? table;

  /// Latest action shown beside each player this round (for example "BLIND", "RAISE 40", "PACKED").
  final Map<String, String> actionLabels = {};

  /// Seat index of the round winner once a round has finished, otherwise null.
  int? winningSeatIndex;
  PracticeStage stage = PracticeStage.finished;
  RoundSummary? summary;
  String? notice;
  bool outOfChips = false;
  Timer? _timer;
  bool _disposed = false;
  bool _saved = false;

  int get youChips => table?.seatOf(youId)?.chips ?? chips.balance;

  void start() {
    _saved = false;
    summary = null;
    notice = null;
    if (chips.balance < GameConfig.boot) {
      table = null;
      outOfChips = true;
      stage = PracticeStage.finished;
      notifyListeners();
      return;
    }
    outOfChips = false;
    final t = Table(TableConfig(boot: GameConfig.boot, maxStake: GameConfig.maxStake, maxSeats: botCount + 1), (max) => _random.nextInt(max));
    t.addPlayer(youId, 'You', chips.balance);
    for (var i = 0; i < _opponents.length; i++) {
      t.addPlayer('bot$i', _opponents[i].name, PracticeChips.startingBalance, isBot: true);
    }
    table = t;
    stage = PracticeStage.dealing;
    _schedule(startDelay, _deal);
    notifyListeners();
  }

  void _deal() {
    final t = table;
    if (t == null || _disposed) return;
    actionLabels.clear();
    winningSeatIndex = null;
    sideShowNotice = null;
    _lastSideShowSeen = null;
    t.startRound();
    stage = PracticeStage.playing;
    onRoundDealt?.call();
    _emit(const GameEvent(GameEventType.deal));
    _holdForDeal = dealAnimation;
    _afterChange();
  }

  void _setLabel(String playerId, String? label) {
    if (label == null) {
      actionLabels.remove(playerId);
    } else {
      actionLabels[playerId] = label;
    }
  }

  void _emit(GameEvent event) => onEvent?.call(event);

  /// Builds the Side Show notice once per Side Show, as the human is allowed to see it.
  void _noticeSideShow() {
    final t = table!;
    final outcome = t.lastSideShow;
    if (outcome == null || identical(outcome, _lastSideShowSeen)) return;
    _lastSideShowSeen = outcome;
    final from = t.seats[outcome.fromSeat]!;
    final to = t.seats[outcome.toSeat]!;
    final you = t.seatOf(youId);
    final youInvolved = you != null && (you.index == from.index || you.index == to.index);
    final yourCards = youInvolved ? (you.index == from.index ? outcome.fromCards : outcome.toCards) : null;
    final theirCards = youInvolved ? (you.index == from.index ? outcome.toCards : outcome.fromCards) : null;
    sideShowNotice = SideShowNotice(
      fromName: from.displayName,
      toName: to.displayName,
      accepted: outcome.accepted,
      youInvolved: youInvolved,
      loserName: outcome.loserSeat == null ? null : t.seats[outcome.loserSeat!]!.displayName,
      yourCards: yourCards,
      theirCards: theirCards,
      opponentName: youInvolved ? (you.index == from.index ? to.displayName : from.displayName) : null,
      serial: ++_sideShowSerial,
    );
    _emit(GameEvent(outcome.accepted ? GameEventType.sideShowAccept : GameEventType.sideShowReject, seat: outcome.toSeat));
  }

  /// The player a pending Side Show is waiting on, if it is you: the name of the player who asked.
  String? get sideShowAskedOfYou {
    final t = table;
    final pending = t?.pendingSideShow;
    if (t == null || pending == null) return null;
    final you = t.seatOf(youId);
    if (you == null || pending.toSeat != you.index) return null;
    return t.seats[pending.fromSeat]!.displayName;
  }

  void _afterChange() {
    final t = table!;
    final hold = _holdForDeal;
    _holdForDeal = Duration.zero;
    _noticeSideShow();
    final pending = t.pendingSideShow;
    if (t.phase == TablePhase.playing && pending != null) {
      final target = t.seats[pending.toSeat]!;
      if (target.isBot) {
        _schedule(Duration(milliseconds: 900 + _random.nextInt(700)), () => _botAnswerSideShow(target.index));
      }
      // When you are asked, the screen shows Accept and Reject; nothing moves until you answer.
      notifyListeners();
      return;
    }
    if (t.phase == TablePhase.roundOver) {
      _enterResult();
    } else if (t.phase == TablePhase.playing && t.turnSeat >= 0) {
      final seat = t.seats[t.turnSeat]!;
      if (seat.isBot) {
        final delay = Duration(milliseconds: 700 + _random.nextInt(900)) + hold;
        _schedule(delay, () => _botMove(seat.index));
      }
    }
    notifyListeners();
  }

  void _botMove(int seatIndex) {
    final t = table;
    if (t == null || _disposed || t.phase != TablePhase.playing || t.turnSeat != seatIndex) return;
    final seat = t.seats[seatIndex]!;
    final personality = _opponents[int.parse(seat.playerId.substring(3))];
    final action = chooseBotAction(
      ownCards: seat.cards,
      seen: seat.seen,
      chips: seat.chips,
      view: t.viewFor(seat.playerId),
      random: () => _random.nextDouble(),
      personality: personality,
    );
    final wasSeen = seat.seen;
    final res = t.applyAction(seat.playerId, action, 'bot-${t.version}-${_random.nextInt(1 << 30)}', expectedVersion: t.version);
    if (!res.ok) {
      t.applyAction(seat.playerId, const GameAction(ActionType.pack), 'fallback-${t.version}-${_random.nextInt(1 << 30)}');
      _setLabel(seat.playerId, actionLabel(ActionType.pack, seen: wasSeen));
      _emit(GameEvent(GameEventType.pack, seat: seat.index));
    } else {
      _setLabel(seat.playerId, actionLabel(action.type, seen: wasSeen, amount: action.amount));
      _emitAction(action.type, seat.index, wasSeen, action.amount);
    }
    _afterChange();
  }

  void _emitAction(ActionType type, int seat, bool wasSeen, int amount) {
    final event = switch (type) {
      ActionType.seen => GameEventType.seen,
      ActionType.chaal => wasSeen ? GameEventType.chaal : GameEventType.blind,
      ActionType.raise => GameEventType.raise,
      ActionType.pack => GameEventType.pack,
      ActionType.show => GameEventType.show,
      ActionType.sideShow => GameEventType.sideShowRequest,
      ActionType.acceptSideShow => GameEventType.sideShowAccept,
      ActionType.rejectSideShow => GameEventType.sideShowReject,
      ActionType.allIn => GameEventType.allIn,
    };
    // Side Show answers are announced by the notice, once.
    if (event == GameEventType.sideShowAccept || event == GameEventType.sideShowReject) return;
    _emit(GameEvent(event, seat: seat, amount: amount));
  }

  void _botAnswerSideShow(int seatIndex) {
    final t = table;
    final pending = t?.pendingSideShow;
    if (t == null || _disposed || pending == null || pending.toSeat != seatIndex) return;
    final seat = t.seats[seatIndex]!;
    final personality = _opponents[int.parse(seat.playerId.substring(3))];
    final accept = botAcceptsSideShow(ownCards: seat.cards, random: () => _random.nextDouble(), personality: personality);
    t.applyAction(
      seat.playerId,
      GameAction(accept ? ActionType.acceptSideShow : ActionType.rejectSideShow),
      'bot-ss-${t.version}-${_random.nextInt(1 << 30)}',
    );
    _setLabel(seat.playerId, accept ? 'ACCEPTED' : 'REFUSED');
    _afterChange();
  }

  /// Your answer to a Side Show you were asked for. Returns an error message, or null on success.
  String? respondSideShow(bool accept) {
    final t = table;
    if (t == null || sideShowAskedOfYou == null) return 'No Side Show is waiting for you.';
    final res = t.applyAction(
      youId,
      GameAction(accept ? ActionType.acceptSideShow : ActionType.rejectSideShow),
      'you-ss-${t.version}-${_random.nextInt(1 << 30)}',
    );
    if (!res.ok) return 'That answer is not possible right now.';
    _setLabel(youId, accept ? 'ACCEPTED' : 'REFUSED');
    _afterChange();
    return null;
  }

  void _enterResult() {
    final t = table!;
    stage = PracticeStage.result;
    final last = t.lastResult!;
    final you = t.seatOf(youId);
    final youWinner = last.winners.where((w) => w.playerId == youId).firstOrNull;
    final net = (youWinner?.share ?? 0) - (you?.contributed ?? 0);

    final winnerRecord = last.winners.isNotEmpty ? last.winners.first : null;
    winningSeatIndex = winnerRecord?.seat;
    final winnerSeat = winnerRecord != null ? t.seats[winnerRecord.seat] : null;
    final revealed = winnerSeat == null ? null : last.revealed.where((r) => r.playerId == winnerSeat.playerId).firstOrNull;
    String nameOf(int seat) => t.seats[seat]!.displayName;
    final potLines = <String>[];
    final showPots = last.pots.length > 1 || last.pots.any((p) => p.winners.length > 1);
    if (showPots) {
      for (var i = 0; i < last.pots.length; i++) {
        final p = last.pots[i];
        final label = i == 0 ? 'Main pot' : 'Side pot $i';
        final names = p.winners.map((w) => nameOf(w.seat)).join(' & ');
        final split = p.winners.length > 1 ? ' (split)' : '';
        potLines.add('$label ${p.amount}: $names$split');
      }
    }
    final allWinners = last.winners.map((w) => nameOf(w.seat)).toList();
    summary = RoundSummary(
      winnerName: allWinners.join(' & '),
      cards: revealed?.cards ?? const [],
      handName: revealed == null ? 'Everyone else packed' : describeHand(revealed.cards),
      net: net,
      balance: you?.chips ?? 0,
      youWon: youWinner != null,
      potLines: potLines,
    );
    if (youWinner != null) {
      onPlayerWon?.call();
      _emit(GameEvent(GameEventType.win, seat: you?.index, amount: youWinner.share));
    } else if (net < 0) {
      _emit(GameEvent(GameEventType.lose, seat: you?.index, amount: net));
    }
    _schedule(resultDelay, continueNow);
    notifyListeners();
  }

  /// Moves on from the Game Result panel: next round, or the end of the match.
  void continueNow() {
    final t = table;
    if (t == null || _disposed || stage != PracticeStage.result) return;
    _timer?.cancel();
    t.nextRound();
    summary = null;
    if (t.phase == TablePhase.matchOver || t.finalChips(youId) < GameConfig.boot) {
      finishMatch();
      return;
    }
    stage = PracticeStage.dealing;
    _schedule(startDelay, _deal);
    notifyListeners();
  }

  /// Saves the final chips and ends the match.
  Future<void> finishMatch() async {
    _timer?.cancel();
    stage = PracticeStage.finished;
    final t = table;
    if (t != null) {
      await _saveChips(t.finalChips(youId));
    }
    notifyListeners();
  }

  Future<void> playAgain() async {
    if (chips.balance < GameConfig.boot) await chips.reset();
    start();
  }

  /// Resets practice chips to the starting amount. During a match the table restarts with the fresh chips,
  /// so the old table balance can never be saved over the reset.
  Future<void> resetChips() async {
    _timer?.cancel();
    await chips.reset();
    if (table != null && stage != PracticeStage.finished) {
      _saved = true; // the abandoned table must not overwrite the reset
      start();
    } else {
      notifyListeners();
    }
  }

  /// Raise amounts you can choose right now: above the stake, within the cap, and affordable
  /// (a Seen player pays double, so the cost is checked, not just the amount).
  List<int> raiseOptions() {
    final t = table;
    final you = t?.seatOf(youId);
    if (t == null || you == null) return const [];
    final stake = t.stake;
    int cost(int amount) => you.seen ? amount * 2 : amount;
    return <int>{
      stake + t.config.boot,
      stake * 2,
      t.config.maxStake,
    }.where((v) => v > stake && v <= t.config.maxStake && cost(v) <= you.chips).toList()..sort();
  }

  /// Human action. Returns an error message, or null on success.
  String? act(ActionType type, {int amount = 0}) {
    final t = table;
    if (t == null || stage != PracticeStage.playing) return 'Wait for the next round.';
    final you = t.seatOf(youId);
    if (you == null) return 'Wait for the next round.';
    // Looking at your cards (Seen) is allowed at any time; every other move needs your turn.
    if (type != ActionType.seen && t.turnSeat != you.index) return 'Wait for your turn.';
    if (type == ActionType.raise && !raiseOptions().contains(amount)) return 'Not enough chips for that raise.';
    if (t.pendingSideShow != null && type != ActionType.seen) return 'Waiting for the Side Show answer.';
    final wasSeen = you.seen;
    final res = t.applyAction(youId, GameAction(type, amount), 'you-${t.version}-${_random.nextInt(1 << 30)}', expectedVersion: t.version);
    if (!res.ok) return 'That move is not allowed right now.';
    _setLabel(youId, actionLabel(type, seen: wasSeen, amount: amount));
    _emitAction(type, you.index, wasSeen, amount);
    _afterChange();
    return null;
  }

  /// Leaves the table. Chips already in this round's pot are forfeited, the same as packing.
  Future<void> leave() async {
    _timer?.cancel();
    if (!_saved && table != null && stage != PracticeStage.finished) {
      await _saveChips(youChips);
    }
    stage = PracticeStage.finished;
  }

  Future<void> _saveChips(int value) async {
    if (_saved) return;
    _saved = true;
    await chips.setBalance(value);
  }

  /// Tests only: after changing [table] directly, cancel the pending timer and let the controller react.
  @visibleForTesting
  void debugSync() {
    _timer?.cancel();
    _afterChange();
  }

  void _schedule(Duration delay, VoidCallback action) {
    _timer?.cancel();
    _timer = Timer(delay, () {
      if (!_disposed) action();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// Virtual table settings used by the app. Boot and maximum stake for practice matches.
class GameConfig {
  static const int boot = 10;
  static const int maxStake = 640;
}

/// Text shown beside a player after an action.
/// Null for Seen: looking at your cards is shown by the Blind/Seen badge, not as an action.
String? actionLabel(ActionType type, {required bool seen, int amount = 0}) => switch (type) {
  ActionType.seen => null,
  ActionType.chaal => seen ? 'CHAAL' : 'BLIND',
  ActionType.raise => 'RAISE $amount',
  ActionType.pack => 'PACKED',
  ActionType.show => 'SHOW',
  ActionType.sideShow => 'SIDE SHOW',
  ActionType.acceptSideShow => 'ACCEPTED',
  ActionType.rejectSideShow => 'REFUSED',
  ActionType.allIn => 'ALL-IN',
};

/// Short text for the winning hand, for example "Pair of Kings" or "Trail of Sevens".
String describeHand(List<Card> cards) {
  if (cards.length != 3) return '';
  final hand = evaluateHand(cards);
  String plural(int r) => switch (r) {
    14 => 'Aces',
    13 => 'Kings',
    12 => 'Queens',
    11 => 'Jacks',
    _ => '${r}s',
  };
  String single(int r) => switch (r) {
    14 => 'Ace',
    13 => 'King',
    12 => 'Queen',
    11 => 'Jack',
    _ => '$r',
  };
  final top = hand.tiebreak[0];
  String run(int t) => switch (t) {
    sequenceAkq => 'A-K-Q',
    sequenceA23 => 'A-2-3',
    _ => 'high ${single(t)}',
  };
  return switch (hand.category) {
    HandCategory.trail => 'Trail of ${plural(top)}',
    HandCategory.pureSequence => 'Pure sequence, ${run(top)}',
    HandCategory.sequence => 'Sequence, ${run(top)}',
    HandCategory.colour => 'Colour, high ${single(top)}',
    HandCategory.pair => 'Pair of ${plural(top)}',
    HandCategory.highCard => 'High card ${single(top)}',
  };
}
