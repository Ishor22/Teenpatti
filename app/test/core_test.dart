import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:teenpatti/core/bot.dart';
import 'package:teenpatti/core/cards.dart';
import 'package:teenpatti/core/hand_evaluator.dart';
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/core/table.dart';

Card c(int rank, [int suit = 0]) => Card(rank, suit);
HandValue h(List<Card> cards) => evaluateHand(cards);

void main() {
  group('hand rankings', () {
    test('categories are ordered Trail > Pure sequence > Sequence > Colour > Pair > High card', () {
      final order = [
        h([c(2), c(9, 1), c(13, 2)]),
        h([c(4), c(4, 1), c(14, 2)]),
        h([c(2, 3), c(9, 3), c(13, 3)]),
        h([c(5), c(6, 1), c(7, 2)]),
        h([c(5), c(6), c(7)]),
        h([c(9), c(9, 1), c(9, 2)]),
      ];
      for (var i = 1; i < order.length; i++) {
        expect(compareHands(order[i], order[i - 1]), greaterThan(0), reason: 'rank $i beats ${i - 1}');
      }
    });

    test('A-2-3 is the second-highest sequence: below A-K-Q, above K-Q-J; K-A-2 does not wrap', () {
      final akq = h([c(14), c(13, 1), c(12, 2)]);
      final a23 = h([c(14), c(2, 1), c(3, 2)]);
      final kqj = h([c(13), c(12, 1), c(11, 2)]);
      final low = h([c(2), c(3, 1), c(4, 2)]);
      expect(a23.category, HandCategory.sequence);
      expect(akq.category, HandCategory.sequence);
      expect(compareHands(akq, a23), greaterThan(0), reason: 'A-K-Q beats A-2-3');
      expect(compareHands(a23, kqj), greaterThan(0), reason: 'A-2-3 beats K-Q-J');
      expect(compareHands(kqj, low), greaterThan(0), reason: 'K-Q-J beats 4-3-2');
      expect(compareHands(a23, low), greaterThan(0), reason: 'A-2-3 is not the lowest');
      expect(h([c(13), c(14, 1), c(2, 2)]).category, HandCategory.highCard);
    });

    test('the same order holds for pure sequences, and pure sequence beats sequence', () {
      final pureAkq = h([c(14, 1), c(13, 1), c(12, 1)]);
      final pureA23 = h([c(14, 2), c(2, 2), c(3, 2)]);
      final pureKqj = h([c(13, 3), c(12, 3), c(11, 3)]);
      expect(pureA23.category, HandCategory.pureSequence);
      expect(compareHands(pureAkq, pureA23), greaterThan(0));
      expect(compareHands(pureA23, pureKqj), greaterThan(0));
      expect(compareHands(h([c(7), c(8), c(9)]), h([c(7), c(8, 1), c(9, 2)])), greaterThan(0));
      // Every straight, ranked: exactly 12 distinct sequence values, A-K-Q on top and A-2-3 second.
      final values = <int>{};
      for (var top = 4; top <= 14; top++) {
        values.add(h([c(top), c(top - 1, 1), c(top - 2, 2)]).tiebreak[0]);
      }
      values.add(h([c(14), c(2, 1), c(3, 2)]).tiebreak[0]);
      final sorted = values.toList()..sort();
      expect(sorted.length, 12);
      expect(sorted.last, h([c(14), c(13, 1), c(12, 2)]).tiebreak[0]);
      expect(sorted[sorted.length - 2], h([c(14), c(2, 1), c(3, 2)]).tiebreak[0]);
    });

    test('trail of aces beats trail of kings; pair tie-breaks by kicker', () {
      expect(compareHands(h([c(14), c(14, 1), c(14, 2)]), h([c(13), c(13, 1), c(13, 2)])), greaterThan(0));
      expect(compareHands(h([c(10), c(10, 1), c(14, 2)]), h([c(10, 2), c(10, 3), c(12)])), greaterThan(0));
    });

    test('identical strength hands tie; invalid hands are rejected', () {
      expect(compareHands(h([c(2), c(9, 1), c(13, 2)]), h([c(2, 3), c(9, 2), c(13, 1)])), 0);
      expect(() => evaluateHand([c(2), c(3)]), throwsArgumentError);
      expect(() => evaluateHand([c(2), c(2), c(3)]), throwsArgumentError);
    });

    test('all 22,100 three-card hands follow the standard distribution', () {
      final deck = standardDeck();
      final counts = <HandCategory, int>{};
      var total = 0;
      for (var i = 0; i < 52; i++) {
        for (var j = i + 1; j < 52; j++) {
          for (var k = j + 1; k < 52; k++) {
            final v = evaluateHand([deck[i], deck[j], deck[k]]);
            counts[v.category] = (counts[v.category] ?? 0) + 1;
            total++;
          }
        }
      }
      expect(total, 22100);
      expect(counts[HandCategory.trail], 52);
      expect(counts[HandCategory.pureSequence], 48);
      expect(counts[HandCategory.sequence], 720);
      expect(counts[HandCategory.colour], 1096);
      expect(counts[HandCategory.pair], 3744);
      expect(counts[HandCategory.highCard], 16440);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('table money and rounds', () {
    test('boot is collected and three cards are dealt to each funded player', () {
      final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(1));
      t.addPlayer('a', 'A', 1000);
      t.addPlayer('b', 'B', 1000);
      t.addPlayer('c', 'C', 1000);
      t.startRound();
      expect(t.pot, 30);
      for (final s in t.seats.whereType<Seat>()) {
        expect(s.cards.length, 3);
        expect(s.chips, 990);
      }
    });

    test('blind chaal costs the stake; seen chaal costs double', () {
      final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(3));
      t.addPlayer('a', 'A', 1000);
      t.addPlayer('b', 'B', 1000);
      t.startRound();
      final first = t.seats[t.turnSeat]!;
      final before = first.chips;
      expect(t.applyAction(first.playerId, const GameAction(ActionType.chaal), 'x1').ok, isTrue);
      expect(before - first.chips, 10);

      final second = t.seats.whereType<Seat>().firstWhere((s) => s.playerId != first.playerId);
      expect(t.applyAction(second.playerId, const GameAction(ActionType.seen), 'x2').ok, isTrue);
      final secondBefore = second.chips;
      expect(t.applyAction(second.playerId, const GameAction(ActionType.chaal), 'x3').ok, isTrue);
      expect(secondBefore - second.chips, 20);
    });

    test('turn order, duplicate ids and stale versions are handled', () {
      final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(5));
      t.addPlayer('a', 'A', 1000);
      t.addPlayer('b', 'B', 1000);
      t.startRound();
      final other = t.seats.whereType<Seat>().firstWhere((s) => s.index != t.turnSeat).playerId;
      expect(t.applyAction(other, const GameAction(ActionType.chaal), 'k').error, ActionError.notYourTurn);
      final mover = t.seats[t.turnSeat]!.playerId;
      expect(t.applyAction(mover, const GameAction(ActionType.chaal), 'same').ok, isTrue);
      final pot = t.pot;
      final replay = t.applyAction(mover, const GameAction(ActionType.chaal), 'same');
      expect(replay.duplicate, isTrue);
      expect(t.pot, pot);
      expect(t.applyAction(mover, const GameAction(ActionType.pack), 'stale', expectedVersion: t.version - 1).error, ActionError.versionMismatch);
    });

    test('raise must exceed the stake and stay within the cap', () {
      final t = Table(const TableConfig(boot: 10, maxStake: 100), seededRandomInt(7));
      t.addPlayer('a', 'A', 1000);
      t.addPlayer('b', 'B', 1000);
      t.addPlayer('c', 'C', 1000);
      t.startRound();
      final mover = t.seats[t.turnSeat]!.playerId;
      expect(t.applyAction(mover, const GameAction(ActionType.raise, 10), 'r1').error, ActionError.invalidRaise);
      expect(t.applyAction(mover, const GameAction(ActionType.raise, 101), 'r2').error, ActionError.invalidRaise);
      expect(t.applyAction(mover, const GameAction(ActionType.raise, 40), 'r3').ok, isTrue);
      expect(t.stake, 40);
    });

    test('Chaal and Raise are only offered when the player can pay for them (regression)', () {
      final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(21));
      t.addPlayer('a', 'A', 25); // after the boot: 15 chips
      t.addPlayer('b', 'B', 1000);
      t.startRound();
      final a = t.seatOf('a')!;
      // Make it A's turn, then make A seen: chaal costs 20, A has 15.
      if (t.turnSeat != a.index) {
        t.applyAction(t.seats[t.turnSeat]!.playerId, const GameAction(ActionType.chaal), 'b1');
      }
      t.applyAction('a', const GameAction(ActionType.seen), 'a-seen');
      final allowed = t.viewFor('a').allowedActions;
      expect(a.chips, 15);
      expect(allowed, isNot(contains(ActionType.chaal)), reason: 'seen chaal costs 20, more than 15');
      expect(allowed, isNot(contains(ActionType.raise)));
      expect(allowed, contains(ActionType.pack), reason: 'pack is always possible');
    });

    test('last player standing takes the pot and no hands are revealed', () {
      final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(8));
      t.addPlayer('a', 'A', 1000);
      t.addPlayer('b', 'B', 1000);
      t.addPlayer('c', 'C', 1000);
      t.startRound();
      final pot = t.pot;
      var guard = 0;
      while (t.phase == TablePhase.playing && guard++ < 10) {
        final mover = t.seats[t.turnSeat]!.playerId;
        t.applyAction(mover, const GameAction(ActionType.pack), 'pk${t.version}');
      }
      expect(t.phase, TablePhase.roundOver);
      expect(t.lastResult!.reason, RoundEndReason.lastOneStanding);
      expect(t.lastResult!.pot, pot);
      expect(t.lastResult!.revealed, isEmpty);
    });

    test('show pays the call, reveals both hands and pays the stronger hand', () {
      final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(11));
      t.addPlayer('a', 'A', 1000);
      t.addPlayer('b', 'B', 1000);
      t.startRound();
      final mover = t.seats[t.turnSeat]!.playerId;
      expect(t.applyAction(mover, const GameAction(ActionType.show), 's1').ok, isTrue);
      expect(t.phase, TablePhase.roundOver);
      expect(t.lastResult!.reason, RoundEndReason.show);
      expect(t.lastResult!.revealed.length, 2);
      expect(t.lastResult!.winners.fold<int>(0, (s, w) => s + w.share), t.lastResult!.pot);
      expect(t.totalChipsInPlay(), 2000);
    });

    test('a tied showdown splits the pot; odd chip goes to the first winner by seat', () {
      final t = Table(const TableConfig(boot: 5, maxStake: 100), seededRandomInt(12));
      t.addPlayer('a', 'A', 1000);
      t.addPlayer('b', 'B', 1000);
      t.startRound();
      t.seats[0]!.cards = [c(9), c(7, 1), c(2, 2)];
      t.seats[1]!.cards = [c(9, 2), c(7, 3), c(2)];
      final mover = t.seats[t.turnSeat]!.playerId;
      expect(t.applyAction(mover, const GameAction(ActionType.show), 'tie').ok, isTrue);
      expect(t.lastResult!.pot, 15);
      expect(t.lastResult!.winners.length, 2);
      expect(t.lastResult!.winners.fold<int>(0, (s, w) => s + w.share), 15);
      expect(t.totalChipsInPlay(), 2000);
    });

    test('a player sees only their own cards, and only after seeing them', () {
      final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(13));
      t.addPlayer('a', 'A', 1000);
      t.addPlayer('b', 'B', 1000);
      t.startRound();
      final viewA = t.viewFor('a');
      final aSeat = viewA.seats.whereType<SeatView>().firstWhere((s) => s.playerId == 'a');
      final bSeat = viewA.seats.whereType<SeatView>().firstWhere((s) => s.playerId == 'b');
      expect(aSeat.cards, isNull);
      expect(bSeat.cards, isNull);
      expect(bSeat.cardCount, 3);
      t.applyAction('a', const GameAction(ActionType.seen), 'see-a');
      expect(t.viewFor('a').seats.whereType<SeatView>().firstWhere((s) => s.playerId == 'a').cards!.length, 3);
      expect(t.viewFor('b').seats.whereType<SeatView>().firstWhere((s) => s.playerId == 'a').cards, isNull);
    });

    test('chips are conserved across many random full matches with all actions', () {
      for (var seed = 1; seed <= 60; seed++) {
        final t = Table(const TableConfig(boot: 5, maxStake: 200), seededRandomInt(seed));
        for (var p = 0; p < 5; p++) {
          t.addPlayer('p$p', 'P$p', 300);
        }
        final start = t.totalChipsInPlay();
        final pick = Random(seed);
        t.startRound();
        var guard = 0;
        while (t.phase != TablePhase.matchOver && guard++ < 2000000) {
          if (t.phase == TablePhase.playing && t.pendingSideShow != null) {
            // Someone asked for a Side Show: the asked player answers at random.
            final target = t.seats[t.pendingSideShow!.toSeat]!;
            final accept = pick.nextBool();
            final res = t.applyAction(target.playerId, GameAction(accept ? ActionType.acceptSideShow : ActionType.rejectSideShow), 'ss$seed-$guard');
            expect(res.ok, isTrue);
            expect(t.totalChipsInPlay(), start);
          } else if (t.phase == TablePhase.playing) {
            final seat = t.seats[t.turnSeat]!;
            final actions = t.viewFor(seat.playerId).allowedActions;
            final type = actions[pick.nextInt(actions.length)];
            final amount = type == ActionType.raise ? min(t.config.maxStake, t.stake + 5) : 0;
            final res = t.applyAction(seat.playerId, GameAction(type, amount), 's$seed-$guard');
            if (!res.ok) t.applyAction(seat.playerId, const GameAction(ActionType.pack), 'f$seed-$guard');
            expect(t.totalChipsInPlay(), start);
          } else if (t.phase == TablePhase.roundOver) {
            t.nextRound();
            if (t.phase != TablePhase.matchOver) t.startRound();
          }
        }
        expect(t.phase, TablePhase.matchOver, reason: 'seed $seed must finish');
        expect(t.totalChipsInPlay(), start);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('bots only choose legal actions for every personality', () {
      for (final p in BotPersonality.practiceOpponents) {
        for (var seed = 1; seed <= 80; seed++) {
          final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(seed));
          t.addPlayer('me', 'Me', 500);
          t.addPlayer('bot', p.name, 500, isBot: true);
          t.startRound();
          final rng = Random(seed * 13);
          for (var step = 0; step < 60 && t.phase == TablePhase.playing; step++) {
            final seat = t.seats[t.turnSeat]!;
            if (!seat.isBot) {
              t.applyAction(seat.playerId, const GameAction(ActionType.pack), 'h$step');
              break;
            }
            final action = chooseBotAction(
              ownCards: seat.cards,
              seen: seat.seen,
              chips: seat.chips,
              view: t.viewFor(seat.playerId),
              random: () => rng.nextInt(1000) / 1000.0,
              personality: p,
            );
            final res = t.applyAction(seat.playerId, action, '${p.name}$seed-$step', expectedVersion: t.version);
            expect(res.ok, isTrue, reason: '${p.name} seed $seed illegal ${action.type}: ${res.error}');
          }
        }
      }
    });

    test('careful bot looks at its cards more often than the bold bot', () {
      final bold = BotPersonality.practiceOpponents[0];
      final careful = BotPersonality.practiceOpponents[1];
      var blindBold = 0;
      var blindCareful = 0;
      for (var i = 0; i < 2000; i++) {
        final cards = [c(9), c(4, 1), c(2, 2)];
        final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(i + 1));
        t.addPlayer('a', 'A', 1000);
        t.addPlayer('b', 'B', 1000);
        t.startRound();
        final view = t.viewFor('a');
        final r1 = Random(i * 7 + 3);
        if (chooseBotAction(ownCards: cards, seen: false, chips: 1000, view: view, random: () => r1.nextInt(1000) / 1000.0, personality: bold).type ==
            ActionType.seen) {
          blindBold++;
        }
        final r2 = Random(i * 7 + 3);
        if (chooseBotAction(
              ownCards: cards,
              seen: false,
              chips: 1000,
              view: view,
              random: () => r2.nextInt(1000) / 1000.0,
              personality: careful,
            ).type ==
            ActionType.seen) {
          blindCareful++;
        }
      }
      expect(blindCareful, greaterThan(blindBold));
    });
  });

  group('practice chips', () {
    test('start, bet guard, persistence and reset', () async {
      final store = MemoryKeyValueStore();
      final chips = await PracticeChips.load(store);
      expect(chips.balance, PracticeChips.startingBalance);
      expect(chips.canAfford(chips.balance), isTrue);
      expect(chips.canAfford(chips.balance + 1), isFalse);
      expect(() => chips.setBalance(-1), throwsArgumentError);
      await chips.setBalance(1234);
      expect((await PracticeChips.load(store)).balance, 1234);
      await chips.reset();
      expect(chips.balance, PracticeChips.startingBalance);
      expect((await PracticeChips.load(store)).balance, PracticeChips.startingBalance);
    });

    test('a corrupt stored value falls back to the starting balance', () async {
      final store = MemoryKeyValueStore();
      await store.setInt(PracticeChips.balanceKey, -50);
      expect((await PracticeChips.load(store)).balance, PracticeChips.startingBalance);
    });
  });
}
