import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:teenpatti/core/bot.dart';
import 'package:teenpatti/core/table.dart';

import 'package:teenpatti/core/cards.dart' show seededRandomInt;

/// Plays one hand with [players] bots on full practice stacks. Returns the number of actions taken.
int playHand(int seed, {int players = 5}) {
  final t = Table(TableConfig(boot: 10, maxStake: 640, maxSeats: players), seededRandomInt(seed));
  final rng = Random(seed);
  for (var p = 0; p < players; p++) {
    t.addPlayer('b$p', 'B$p', 5000, isBot: true);
  }
  t.startRound();
  var actions = 0;
  while (t.phase == TablePhase.playing && actions < 2000) {
    final pending = t.pendingSideShow;
    if (pending != null) {
      final s = t.seats[pending.toSeat]!;
      final accept = botAcceptsSideShow(ownCards: s.cards, random: rng.nextDouble, personality: BotPersonality.practiceOpponents[s.index % 4]);
      t.applyAction(s.playerId, GameAction(accept ? ActionType.acceptSideShow : ActionType.rejectSideShow), 'ss$actions');
      actions++;
      continue;
    }
    final seat = t.seats[t.turnSeat]!;
    final action = chooseBotAction(
      ownCards: seat.cards,
      seen: seat.seen,
      chips: seat.chips,
      view: t.viewFor(seat.playerId),
      random: rng.nextDouble,
      personality: BotPersonality.practiceOpponents[seat.index % 4],
    );
    final ok = t.applyAction(seat.playerId, action, 'a$actions').ok;
    expect(ok, isTrue);
    actions++;
  }
  expect(t.phase, TablePhase.roundOver, reason: 'seed $seed never finished');
  return actions;
}

void main() {
  for (final players in [2, 3, 4, 5]) {
    test('$players players: bot hands on full stacks end in a sensible number of actions (regression: endless Chaal)', () {
      final lengths = [for (var seed = 1; seed <= 400; seed++) playHand(seed, players: players)]..sort();
      final mean = lengths.reduce((a, b) => a + b) / lengths.length;
      final p95 = lengths[(lengths.length * 0.95).floor()];
      // ignore: avoid_print
      print('$players players, hand length: mean ${mean.toStringAsFixed(1)}, median ${lengths[lengths.length ~/ 2]}, p95 $p95, max ${lengths.last}');
      expect(mean, lessThan(30));
      expect(p95, lessThan(60));
      expect(lengths.last, lessThan(150));
    });
  }
}
