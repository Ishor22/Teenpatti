import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/bot.dart';
import '../core/cards.dart';
import '../core/hand_evaluator.dart';
import '../core/practice_chips.dart';
import '../core/table.dart';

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
  });
  final String winnerName;
  final List<Card> cards;
  final String handName;
  /// Chips won (positive) or lost (negative) by the human this round.
  final int net;
  final int balance;
  final bool youWon;
}

/// Runs one offline practice match: one human plus four computer opponents.
/// Chips are saved when the match ends or the player leaves. Practice chips have no monetary value.
class PracticeController extends ChangeNotifier {
  PracticeController({
    required this.chips,
    this.onPlayerWon,
    this.onRoundDealt,
    Random? random,
  }) : _random = random ?? Random();

  static const String youId = 'you';
  static const Duration startDelay = Duration(milliseconds: 1400);
  static const Duration resultDelay = Duration(seconds: 5);

  final PracticeChips chips;
  /// Called when the human wins a round (for haptics and sound).
  VoidCallback? onPlayerWon;
  /// Called when cards are dealt (for sound).
  VoidCallback? onRoundDealt;
  final Random _random;
  final List<BotPersonality> _opponents = BotPersonality.practiceOpponents;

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
    final t = Table(TableConfig(boot: GameConfig.boot, maxStake: GameConfig.maxStake), (max) => _random.nextInt(max));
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
    t.startRound();
    stage = PracticeStage.playing;
    onRoundDealt?.call();
    _afterChange();
  }

  void _setLabel(String playerId, String? label) {
    if (label == null) {
      actionLabels.remove(playerId);
    } else {
      actionLabels[playerId] = label;
    }
  }

  void _afterChange() {
    final t = table!;
    if (t.phase == TablePhase.roundOver) {
      _enterResult();
    } else if (t.phase == TablePhase.playing && t.turnSeat >= 0) {
      final seat = t.seats[t.turnSeat]!;
      if (seat.isBot) {
        final delay = Duration(milliseconds: 700 + _random.nextInt(900));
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
    } else {
      _setLabel(seat.playerId, actionLabel(action.type, seen: wasSeen, amount: action.amount));
    }
    _afterChange();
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
    final revealed = winnerSeat == null
        ? null
        : last.revealed.where((r) => r.playerId == winnerSeat.playerId).firstOrNull;
    summary = RoundSummary(
      winnerName: winnerSeat?.displayName ?? '',
      cards: revealed?.cards ?? const [],
      handName: revealed == null ? 'Everyone else packed' : describeHand(revealed.cards),
      net: net,
      balance: you?.chips ?? 0,
      youWon: youWinner != null,
    );
    if (youWinner != null) onPlayerWon?.call();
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
    return <int>{stake + t.config.boot, stake * 2, t.config.maxStake}
        .where((v) => v > stake && v <= t.config.maxStake && cost(v) <= you.chips)
        .toList()
      ..sort();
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
    final wasSeen = you.seen;
    final res = t.applyAction(youId, GameAction(type, amount), 'you-${t.version}-${_random.nextInt(1 << 30)}', expectedVersion: t.version);
    if (!res.ok) return 'That move is not allowed right now.';
    _setLabel(youId, actionLabel(type, seen: wasSeen, amount: amount));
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
      ActionType.chaal => 'CHAAL',
      ActionType.raise => 'RAISE $amount',
      ActionType.pack => 'PACKED',
      ActionType.show => 'SHOW',
    };

/// Short text for the winning hand, for example "Pair of Kings" or "Trail of Sevens".
String describeHand(List<Card> cards) {
  if (cards.length != 3) return '';
  final hand = evaluateHand(cards);
  String plural(int r) => switch (r) { 14 => 'Aces', 13 => 'Kings', 12 => 'Queens', 11 => 'Jacks', _ => '${r}s' };
  String single(int r) => switch (r) { 14 => 'Ace', 13 => 'King', 12 => 'Queen', 11 => 'Jack', _ => '$r' };
  final top = hand.tiebreak[0];
  return switch (hand.category) {
    HandCategory.trail => 'Trail of ${plural(top)}',
    HandCategory.pureSequence => 'Pure sequence, high ${single(top)}',
    HandCategory.sequence => 'Sequence, high ${single(top)}',
    HandCategory.colour => 'Colour, high ${single(top)}',
    HandCategory.pair => 'Pair of ${plural(top)}',
    HandCategory.highCard => 'High card ${single(top)}',
  };
}
