import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:teenpatti/core/bot.dart';
import 'package:teenpatti/core/cards.dart';
import 'package:teenpatti/core/table.dart';

Card c(int rank, [int suit = 0]) => Card(rank, suit);

/// Strong to weak hands used to force showdown results.
final trailAces = [c(14, 0), c(14, 1), c(14, 2)];
final pureSeq = [c(9, 1), c(10, 1), c(11, 1)];
final pairFives = [c(5, 0), c(5, 1), c(9, 2)];
final highKing = [c(13, 3), c(9, 2), c(4, 1)];
final highSeven = [c(7, 3), c(5, 2), c(2, 1)];

Table newTable(List<int> stacks, {int boot = 10, int maxStake = 640}) {
  final t = Table(TableConfig(boot: boot, maxStake: maxStake), seededRandomInt(1));
  for (var i = 0; i < stacks.length; i++) {
    t.addPlayer('p$i', 'P$i', stacks[i]);
  }
  return t;
}

var _id = 0;
ActionResult act(Table t, int seat, ActionType type, [int amount = 0]) =>
    t.applyAction(t.seats[seat]!.playerId, GameAction(type, amount), 'a${_id++}');

void main() {
  group('all-in and side pots', () {
    test('one player all-in: main pot to the all-in winner, side pot to the best other hand', () {
      final t = newTable([25, 1000, 1000]);
      final total = t.totalBuyIns;
      t.startRound(); // everyone pays the boot of 10
      expect(t.turnSeat, 1);
      expect(act(t, 1, ActionType.raise, 40).ok, isTrue); // P1 blind raise to 40
      expect(act(t, 2, ActionType.chaal).ok, isTrue); // P2 pays 40
      // P0 has 15 chips and the chaal costs 40: only all-in or pack.
      final allowed = t.viewFor('p0').allowedActions;
      expect(allowed, contains(ActionType.allIn));
      expect(allowed, isNot(contains(ActionType.chaal)));
      t.seats[0]!.cards = trailAces;
      t.seats[1]!.cards = pureSeq;
      t.seats[2]!.cards = highKing;
      expect(act(t, 0, ActionType.allIn).ok, isTrue);
      expect(t.seats[0]!.chips, 0, reason: 'all-in never goes below zero');
      expect(t.seats[0]!.allIn, isTrue);
      expect(t.viewFor('p1').seats[0]!.allIn, isTrue, reason: 'everyone can see the all-in');
      // The all-in player is skipped in the turn order.
      expect(t.turnSeat, 1);
      expect(act(t, 1, ActionType.chaal).ok, isTrue);
      expect(act(t, 2, ActionType.chaal).ok, isTrue);
      expect(t.turnSeat, 1, reason: 'turn skips the all-in seat');
      expect(act(t, 1, ActionType.pack).ok, isTrue); // only P2 can still bet: straight to showdown
      expect(t.phase, TablePhase.roundOver);
      final r = t.lastResult!;
      expect(r.reason, RoundEndReason.allInShowdown);
      // Contributions: P0 25, P1 90, P2 90. Main pot 3 x 25 = 75 (P0, P2). Side pot 65 + 65 = 130 (P2 only).
      expect(r.pots.length, 2);
      expect(r.pots[0].amount, 75);
      expect(r.pots[0].eligibleSeats, [0, 2]);
      expect(r.pots[0].winners.single.seat, 0);
      expect(r.pots[1].amount, 130);
      expect(r.pots[1].eligibleSeats, [2]);
      expect(r.pots[1].winners.single.seat, 2);
      expect(t.seats[0]!.chips, 75);
      expect(t.seats[1]!.chips, 910);
      expect(t.seats[2]!.chips, 1040);
      expect(t.totalChipsInPlay(), total);
      expect(r.pots.fold<int>(0, (s, p) => s + p.amount), r.pot);
    });

    test('multiple all-in players: three pots, each won only by eligible players', () {
      final t = newTable([25, 55, 1000, 1000]);
      final total = t.totalBuyIns;
      t.startRound();
      t.seats[0]!.cards = trailAces;
      t.seats[1]!.cards = pureSeq;
      t.seats[2]!.cards = highKing;
      t.seats[3]!.cards = highSeven;
      expect(t.turnSeat, 1);
      expect(act(t, 1, ActionType.chaal).ok, isTrue); // P1 blind 10
      expect(act(t, 2, ActionType.raise, 100).ok, isTrue); // P2 to 100
      expect(act(t, 3, ActionType.chaal).ok, isTrue); // P3 100
      expect(act(t, 0, ActionType.allIn).ok, isTrue); // P0 all-in 15 (total 25)
      expect(act(t, 1, ActionType.allIn).ok, isTrue); // P1 all-in 35 (total 55)
      expect(act(t, 2, ActionType.chaal).ok, isTrue); // P2 total 210
      expect(act(t, 3, ActionType.pack).ok, isTrue); // P3 packs: only P2 can bet, showdown
      final r = t.lastResult!;
      // Contributions: P0 25 (all-in), P1 55 (all-in), P2 210, P3 110 (packed).
      expect(r.pots.map((p) => p.amount).toList(), [100, 90, 210]);
      expect(r.pots.map((p) => p.eligibleSeats).toList(), [
        [0, 1, 2],
        [1, 2],
        [2],
      ]);
      expect(r.pots[0].winners.single.seat, 0, reason: 'trail wins the main pot');
      expect(r.pots[1].winners.single.seat, 1, reason: 'P0 cannot win the side pot it did not pay into');
      expect(r.pots[2].winners.single.seat, 2);
      expect(t.seats[0]!.chips, 100);
      expect(t.seats[1]!.chips, 90);
      expect(t.seats[2]!.chips, 790 + 210);
      expect(t.seats[3]!.chips, 890);
      expect(t.totalChipsInPlay(), total);
    });

    test('uncalled excess goes back to the player who bet it, even when they lose the main pot', () {
      final t = newTable([25, 1000]);
      t.startRound();
      t.seats[0]!.cards = trailAces;
      t.seats[1]!.cards = highSeven;
      expect(act(t, 1, ActionType.raise, 200).ok, isTrue); // P1 pays 200, total 210
      expect(act(t, 0, ActionType.allIn).ok, isTrue); // P0 can only add 15, total 25
      final r = t.lastResult!;
      expect(r.pots[0].amount, 50);
      expect(r.pots[0].winners.single.seat, 0);
      expect(r.pots[1].amount, 185, reason: 'the uncalled 185');
      expect(r.pots[1].winners.single.seat, 1);
      expect(t.seats[1]!.chips, 975, reason: 'P1 loses only the 25 that P0 could match');
      expect(t.seats[0]!.chips, 50);
    });

    test('money a packed player put in above everyone still in the hand joins the pot below', () {
      final t = newTable([1000, 1000, 1000]);
      t.startRound();
      // Arrange contributions directly: P0 all-in 25, P1 put in 100 and packed, P2 put in 60.
      final s0 = t.seats[0]!, s1 = t.seats[1]!, s2 = t.seats[2]!;
      s0.contributed = 25;
      s0.allIn = true;
      s1.contributed = 100;
      s1.status = SeatStatus.packed;
      s2.contributed = 60;
      final pots = t.buildPots([s0, s2]);
      expect(pots.length, 2);
      expect(pots[0].amount, 75);
      expect(pots[0].eligible.map((s) => s.index).toList(), [0, 2]);
      expect(pots[1].amount, 35 + 35 + 40, reason: "P1's 40 above P2 is folded into P2's pot");
      expect(pots[1].eligible.map((s) => s.index).toList(), [2]);
      expect(pots.fold<int>(0, (s, p) => s + p.amount), 185);
    });

    test('all-in is refused when the player can afford the chaal, and stacks never go negative', () {
      final t = newTable([1000, 1000]);
      t.startRound();
      expect(act(t, 1, ActionType.allIn).error, ActionError.allInNotAllowed);
      expect(t.viewFor('p1').allowedActions, isNot(contains(ActionType.allIn)));
    });

    test('spending the last chip on a chaal makes the player all-in instead of stuck with zero', () {
      final t = newTable([20, 1000]);
      t.startRound(); // P0 has 10 left
      act(t, 1, ActionType.chaal); // P1 blind 10
      expect(act(t, 0, ActionType.chaal).ok, isTrue); // P0 pays exactly 10
      expect(t.seats[0]!.chips, 0);
      // P0 had no chips left, so it was marked all-in and the hand went to showdown.
      expect(t.phase, TablePhase.roundOver);
      expect(t.lastResult!.reason, RoundEndReason.allInShowdown);
    });
  });

  group('pots without an all-in', () {
    test('a Seen player who put in more than a Blind player still loses everything when beaten', () {
      final t = newTable([1000, 1000]);
      t.startRound();
      t.seats[0]!.cards = trailAces;
      t.seats[1]!.cards = highSeven;
      act(t, 1, ActionType.seen);
      act(t, 1, ActionType.chaal); // P1 seen: pays 20
      act(t, 0, ActionType.chaal); // P0 blind: pays 10
      act(t, 1, ActionType.show); // P1 pays 20 and shows
      final r = t.lastResult!;
      expect(r.pots.length, 1, reason: 'no all-in, so one pot');
      expect(r.pot, 70);
      expect(r.winners.single.seat, 0);
      expect(r.winners.single.share, 70);
      expect(t.seats[1]!.chips, 1000 - 50);
    });
  });

  group('tied show and odd chips', () {
    test('equal hands split the pot; the odd chip goes to the first winner by seat', () {
      final t = newTable([1000, 1000], boot: 5, maxStake: 100);
      t.startRound();
      t.seats[0]!.cards = [c(9), c(7, 1), c(2, 2)];
      t.seats[1]!.cards = [c(9, 2), c(7, 3), c(2)];
      expect(act(t, t.turnSeat, ActionType.show).ok, isTrue);
      final shares = {for (final w in t.lastResult!.winners) w.seat: w.share};
      expect(t.lastResult!.pot, 15);
      expect(shares[0], 8);
      expect(shares[1], 7);
      expect(t.totalChipsInPlay(), 2000);
    });
  });

  group('side show', () {
    /// Three players; P0 and P1 have both played Seen; it is P1's turn and P0 is the previous player.
    Table setup() {
      final t = newTable([1000, 1000, 1000]);
      t.startRound();
      expect(t.turnSeat, 1);
      act(t, 0, ActionType.seen);
      act(t, 1, ActionType.seen);
      return t;
    }

    test('accepted: the weaker hand packs and only the two players see the cards', () {
      final t = setup();
      t.seats[1]!.cards = trailAces;
      t.seats[0]!.cards = highSeven;
      expect(t.viewFor('p1').allowedActions, contains(ActionType.sideShow));
      final before = t.seats[1]!.chips;
      expect(act(t, 1, ActionType.sideShow).ok, isTrue);
      expect(before - t.seats[1]!.chips, 20, reason: 'Side Show costs the Seen chaal');
      expect(t.pendingSideShow!.toSeat, 0);
      expect(t.viewFor('p0').allowedActions, containsAll([ActionType.acceptSideShow, ActionType.rejectSideShow]));
      expect(act(t, 2, ActionType.chaal).error, ActionError.sideShowPending, reason: 'play waits for the answer');
      expect(act(t, 2, ActionType.acceptSideShow).error, ActionError.notYourTurn, reason: 'only the asked player answers');
      expect(act(t, 0, ActionType.acceptSideShow).ok, isTrue);
      expect(t.seats[0]!.status, SeatStatus.packed);
      expect(t.lastSideShow!.loserSeat, 0);
      expect(t.turnSeat, 2, reason: 'play continues after the player who asked');
      // Privacy: the two players see the compared cards; the third player does not.
      expect(t.viewFor('p1').lastSideShow!.toCards, isNotNull);
      expect(t.viewFor('p0').lastSideShow!.fromCards, isNotNull);
      expect(t.viewFor('p2').lastSideShow!.fromCards, isNull);
      expect(t.viewFor('p2').lastSideShow!.toCards, isNull);
      expect(t.viewFor('p2').lastSideShow!.loserSeat, 0, reason: 'everyone sees who packed');
    });

    test('rejected: nobody packs, the cost stays in the pot, and play continues', () {
      final t = setup();
      final pot = t.pot;
      expect(act(t, 1, ActionType.sideShow).ok, isTrue);
      expect(act(t, 0, ActionType.rejectSideShow).ok, isTrue);
      expect(t.seats[0]!.status, SeatStatus.active);
      expect(t.seats[1]!.status, SeatStatus.active);
      expect(t.pot, pot + 20);
      expect(t.lastSideShow!.accepted, isFalse);
      expect(t.turnSeat, 2);
    });

    test('equal hands: the player who asked for the Side Show packs', () {
      final t = setup();
      t.seats[1]!.cards = [c(9), c(7, 1), c(2, 2)];
      t.seats[0]!.cards = [c(9, 2), c(7, 3), c(2)];
      act(t, 1, ActionType.sideShow);
      act(t, 0, ActionType.acceptSideShow);
      expect(t.seats[1]!.status, SeatStatus.packed);
      expect(t.seats[0]!.status, SeatStatus.active);
    });

    test('invalid requests are refused', () {
      // Blind requester.
      var t = newTable([1000, 1000, 1000]);
      t.startRound();
      act(t, 0, ActionType.seen);
      expect(t.viewFor('p1').allowedActions, isNot(contains(ActionType.sideShow)));
      expect(act(t, 1, ActionType.sideShow).error, ActionError.sideShowNotAllowed);
      // Blind target.
      t = newTable([1000, 1000, 1000]);
      t.startRound();
      act(t, 1, ActionType.seen);
      expect(act(t, 1, ActionType.sideShow).error, ActionError.sideShowNotAllowed);
      // Only two players left: use Show instead.
      t = newTable([1000, 1000]);
      t.startRound();
      act(t, 0, ActionType.seen);
      act(t, 1, ActionType.seen);
      expect(act(t, 1, ActionType.sideShow).error, ActionError.sideShowNotAllowed);
      // Target is all-in.
      t = newTable([1000, 1000, 1000]);
      t.startRound();
      act(t, 0, ActionType.seen);
      act(t, 1, ActionType.seen);
      t.seats[0]!.allIn = true;
      expect(act(t, 1, ActionType.sideShow).error, ActionError.sideShowNotAllowed);
      // Answering when nothing was asked.
      t = newTable([1000, 1000, 1000]);
      t.startRound();
      expect(act(t, 0, ActionType.acceptSideShow).error, ActionError.noPendingSideShow);
    });

    test('the previous active player skips packed seats', () {
      final t = newTable([1000, 1000, 1000, 1000]);
      t.startRound();
      expect(t.turnSeat, 1);
      act(t, 1, ActionType.pack);
      act(t, 2, ActionType.seen);
      act(t, 0, ActionType.seen);
      // P2's previous player is P1, who packed, so the target is P0.
      expect(t.sideShowTarget(t.seats[2]!)!.index, 0);
    });

    test('bots accept with strong hands and usually refuse with weak ones', () {
      final r = Random(3);
      var strongAccepts = 0;
      var weakAccepts = 0;
      for (var i = 0; i < 500; i++) {
        if (botAcceptsSideShow(ownCards: trailAces, random: r.nextDouble, personality: BotPersonality.practiceOpponents[i % 4])) strongAccepts++;
        if (botAcceptsSideShow(ownCards: highSeven, random: r.nextDouble, personality: BotPersonality.practiceOpponents[i % 4])) weakAccepts++;
      }
      expect(strongAccepts, 500);
      expect(weakAccepts, lessThan(50));
    });
  });

  group('bots with the new rules', () {
    test('bots only choose legal actions, including Side Show and all-in, and every hand finishes', () {
      for (var seed = 1; seed <= 300; seed++) {
        final t = Table(const TableConfig(boot: 10, maxStake: 640), seededRandomInt(seed));
        final rng = Random(seed);
        // Short stacks make all-in situations common.
        for (var p = 0; p < 5; p++) {
          t.addPlayer('b$p', 'B$p', 30 + rng.nextInt(200), isBot: true);
        }
        final total = t.totalBuyIns;
        t.startRound();
        var guard = 0;
        while (t.phase == TablePhase.playing && guard++ < 500) {
          final pending = t.pendingSideShow;
          if (pending != null) {
            final s = t.seats[pending.toSeat]!;
            final accept = botAcceptsSideShow(ownCards: s.cards, random: rng.nextDouble);
            expect(
              t.applyAction(s.playerId, GameAction(accept ? ActionType.acceptSideShow : ActionType.rejectSideShow), 'ss$seed-$guard').ok,
              isTrue,
            );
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
          final res = t.applyAction(seat.playerId, action, 'b$seed-$guard', expectedVersion: t.version);
          expect(res.ok, isTrue, reason: 'seed $seed: illegal ${action.type} (${res.error})');
          expect(t.totalChipsInPlay(), total);
        }
        expect(t.phase, TablePhase.roundOver, reason: 'seed $seed must finish the hand');
        for (final s in t.seats.whereType<Seat>()) {
          expect(s.chips >= 0, isTrue);
        }
      }
    });
  });
}
