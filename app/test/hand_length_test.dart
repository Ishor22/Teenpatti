import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:teenpatti/core/bot.dart';
import 'package:teenpatti/core/table.dart';

import 'package:teenpatti/core/cards.dart' show seededRandomInt;

/// Plays one hand with five bots on full practice stacks. Returns the number of actions taken.
int playHand(int seed) {
  final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(seed));
  final rng = Random(seed);
  for (var p = 0; p < 5; p++) {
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
  test('bot hands on full stacks end in a sensible number of actions (regression: endless Chaal)', () {
    final lengths = [for (var seed = 1; seed <= 400; seed++) playHand(seed)]..sort();
    final mean = lengths.reduce((a, b) => a + b) / lengths.length;
    final p95 = lengths[(lengths.length * 0.95).floor()];
    // ignore: avoid_print
    print('hand length: mean ${mean.toStringAsFixed(1)}, median ${lengths[lengths.length ~/ 2]}, p95 $p95, max ${lengths.last}');
    expect(mean, lessThan(30));
    expect(p95, lessThan(60));
    expect(lengths.last, lessThan(150));
  });
}
