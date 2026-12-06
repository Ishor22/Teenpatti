import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/core/table.dart';
import 'package:teenpatti/game/practice_controller.dart';

/// Drives a full practice match through the real controller with a fake clock:
/// the human always packs when it is their turn, bots play on their own.
void main() {
  test('a full practice match finishes and saves the final chips', () {
    fakeAsync((async) {
      final store = MemoryKeyValueStore();
      PracticeChips? chips;
      PracticeController? controller;
      PracticeChips.load(store).then((c) => chips = c);
      async.flushMicrotasks();
      // A player who always packs loses one boot per hand; start short so the match ends in a few dozen hands.
      chips!.setBalance(300);
      async.flushMicrotasks();
      controller = PracticeController(chips: chips!, random: Random(11));

      final startingTotal = chips!.balance + PracticeChips.startingBalance * 4;
      controller.start();
      expect(controller.stage, PracticeStage.dealing);
      expect(controller.table!.seats.whereType<Seat>().length, 5, reason: 'you plus four computer opponents');
      expect(controller.table!.seats.whereType<Seat>().where((s) => s.isBot).length, 4);

      var guard = 0;
      while (controller.stage != PracticeStage.finished && guard++ < 20000) {
        async.elapse(const Duration(milliseconds: 500));
        final t = controller.table!;
        if (controller.stage == PracticeStage.playing && t.phase == TablePhase.playing) {
          final you = t.seatOf(PracticeController.youId)!;
          if (t.turnSeat == you.index) {
            controller.act(ActionType.pack);
          }
        }
        if (controller.stage == PracticeStage.result) {
          expect(controller.summary, isNotNull);
          expect(controller.summary!.balance, controller.table!.seatOf(PracticeController.youId)!.chips);
        }
      }
      expect(controller.stage, PracticeStage.finished, reason: 'match must end');
      expect(controller.table!.totalChipsInPlay(), startingTotal, reason: 'table chips conserved');
      async.flushMicrotasks();
      final savedFinal = controller.table!.finalChips(PracticeController.youId);
      expect(chips!.balance, savedFinal, reason: 'final chips are saved');
      expect(chips!.balance >= 0, isTrue);
    });
  });

  test('reset starts a fresh match with the starting chips after running out', () {
    fakeAsync((async) {
      final store = MemoryKeyValueStore();
      PracticeChips? chips;
      PracticeChips.load(store).then((c) => chips = c);
      async.flushMicrotasks();
      chips!.setBalance(3); // below the boot: the player is out
      async.flushMicrotasks();
      final controller = PracticeController(chips: chips!, random: Random(3));
      controller.start();
      expect(controller.outOfChips, isTrue);
      expect(controller.stage, PracticeStage.finished);

      controller.playAgain();
      async.flushMicrotasks();
      expect(chips!.balance, PracticeChips.startingBalance);
      expect(controller.outOfChips, isFalse);
      expect(controller.stage, PracticeStage.dealing);
    });
  });

  test('leaving mid-round saves the chips you hold, and not twice', () {
    fakeAsync((async) {
      final store = MemoryKeyValueStore();
      PracticeChips? chips;
      PracticeChips.load(store).then((c) => chips = c);
      async.flushMicrotasks();
      final controller = PracticeController(chips: chips!, random: Random(5));
      controller.start();
      async.elapse(const Duration(seconds: 2));
      final held = controller.table!.seatOf(PracticeController.youId)!.chips;
      controller.leave();
      async.flushMicrotasks();
      expect(chips!.balance, held);
      controller.leave();
      async.flushMicrotasks();
      expect(chips!.balance, held);
    });
  });

  test('Seen works when it is not your turn (regression)', () {
    fakeAsync((async) {
      final store = MemoryKeyValueStore();
      PracticeChips? chips;
      PracticeChips.load(store).then((c) => chips = c);
      async.flushMicrotasks();
      final controller = PracticeController(chips: chips!, random: Random(2));
      controller.start();
      async.elapse(const Duration(seconds: 2));
      final t = controller.table!;
      final you = t.seatOf(PracticeController.youId)!;
      // Find a moment when it is not your turn.
      var guard = 0;
      while (t.turnSeat == you.index && guard++ < 50) {
        controller.act(ActionType.chaal);
        async.elapse(const Duration(milliseconds: 100));
      }
      if (t.phase == TablePhase.playing && t.turnSeat != you.index && !you.seen) {
        expect(controller.act(ActionType.seen), isNull);
        expect(you.seen, isTrue);
      }
      controller.dispose();
    });
  });

  test('raise options never include an amount a Seen player cannot pay (regression)', () {
    fakeAsync((async) {
      final store = MemoryKeyValueStore();
      PracticeChips? chips;
      PracticeChips.load(store).then((c) => chips = c);
      async.flushMicrotasks();
      chips!.setBalance(100);
      async.flushMicrotasks();
      final controller = PracticeController(chips: chips!, random: Random(4));
      controller.start();
      async.elapse(const Duration(seconds: 2));
      final you = controller.table!.seatOf(PracticeController.youId)!;
      controller.table!.applyAction(PracticeController.youId, const GameAction(ActionType.seen), 'look');
      for (final amount in controller.raiseOptions()) {
        expect(amount * 2 <= you.chips, isTrue, reason: 'raise to $amount costs ${amount * 2}, you have ${you.chips}');
      }
      controller.dispose();
    });
  });

  test('Reset chips during a match restarts with fresh chips and is not undone on leave (regression)', () {
    fakeAsync((async) {
      final store = MemoryKeyValueStore();
      PracticeChips? chips;
      PracticeChips.load(store).then((c) => chips = c);
      async.flushMicrotasks();
      chips!.setBalance(300);
      async.flushMicrotasks();
      final controller = PracticeController(chips: chips!, random: Random(6));
      controller.start();
      async.elapse(const Duration(seconds: 3));
      controller.resetChips();
      async.flushMicrotasks();
      expect(chips!.balance, PracticeChips.startingBalance);
      expect(
        controller.table!.seatOf(PracticeController.youId)!.chips,
        PracticeChips.startingBalance,
        reason: 'the new match starts with the reset chips',
      );
      controller.leave();
      async.flushMicrotasks();
      expect(chips!.balance, PracticeChips.startingBalance, reason: 'leaving does not save old table chips over the reset');
      controller.dispose();
    });
  });
}
