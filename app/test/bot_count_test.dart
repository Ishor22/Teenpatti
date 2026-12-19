import 'dart:math';
import 'dart:ui' as ui;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card, Table;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teenpatti/core/bot.dart';
import 'package:teenpatti/core/cards.dart' show RandomInt;
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/core/table.dart';
import 'package:teenpatti/game/practice_controller.dart';
import 'package:teenpatti/settings.dart';
import 'package:teenpatti/storage.dart';
import 'package:teenpatti/ui/home_screen.dart';
import 'package:teenpatti/ui/playing_card.dart';
import 'package:teenpatti/ui/table_metrics.dart';
import 'package:teenpatti/ui/table_screen.dart';
import 'package:teenpatti/ui/theme.dart';

import 'fonts_setup.dart';
import 'layout_test.dart' show landscapeScreens;

const botCounts = [1, 2, 3, 4];

bool _insideOval(Offset p, Rect r) {
  final nx = (p.dx - r.center.dx) / (r.width / 2);
  final ny = (p.dy - r.center.dy) / (r.height / 2);
  return nx * nx + ny * ny <= 1.0;
}

/// Starts a controller-driven match with [bots] bots under a fake clock.
PracticeController _controller(FakeAsync async, int bots, {int seed = 1, int? humanChips}) {
  final store = MemoryKeyValueStore();
  PracticeChips? chips;
  PracticeChips.load(store).then((c) => chips = c);
  async.flushMicrotasks();
  if (humanChips != null) {
    chips!.setBalance(humanChips);
    async.flushMicrotasks();
  }
  return PracticeController(chips: chips!, botCount: bots, random: Random(seed));
}

void main() {
  setUpAll(loadRoboto);

  group('Number of Bots setting', () {
    test('defaults to 4 bots, is saved, and survives a reload', () async {
      final store = MemoryKeyValueStore();
      final setup = GameSetup.load(store);
      expect(setup.botCount, 4, reason: 'default keeps the original five-player game');
      await setup.setBotCount(2);
      expect(GameSetup.load(store).botCount, 2);
      await setup.setBotCount(1);
      expect(GameSetup.load(store).botCount, 1);
    });

    test('an invalid saved value falls back to 4, and invalid choices are refused', () async {
      final store = MemoryKeyValueStore();
      await store.setInt(GameSetup.botCountKey, 9);
      expect(GameSetup.load(store).botCount, 4);
      await store.setInt(GameSetup.botCountKey, 0);
      expect(GameSetup.load(store).botCount, 4);
      expect(() => GameSetup.load(store).setBotCount(5), throwsArgumentError);
      expect(() => GameSetup.load(store).setBotCount(0), throwsArgumentError);
    });

    test('the controller default is 4 bots', () {
      fakeAsync((async) {
        final c = _controller(async, 4);
        final d = PracticeController(chips: c.chips);
        expect(d.botCount, 4);
      });
    });
  });

  for (final bots in botCounts) {
    final players = bots + 1;
    group('$bots bot${bots == 1 ? '' : 's'} ($players players)', () {
      test('the table has exactly you plus $bots bots, with no empty seats', () {
        fakeAsync((async) {
          final c = _controller(async, bots)..start();
          final t = c.table!;
          expect(t.seats.length, players);
          expect(t.seats.every((s) => s != null), isTrue, reason: 'no empty seats');
          expect(t.seats.whereType<Seat>().where((s) => s.isBot).length, bots);
          expect(t.seats[0]!.playerId, PracticeController.youId);
          expect(
            t.seats.whereType<Seat>().where((s) => s.isBot).map((s) => s.displayName).toList(),
            BotPersonality.practiceOpponents.take(bots).map((p) => p.name).toList(),
          );
          c.dispose();
        });
      });

      test('dealing: three cards each, boot from everyone, turn passes clockwise through every player', () {
        final t = Table(TableConfig(boot: 10, maxStake: 640, maxSeats: players), (m) => 0);
        for (var i = 0; i < players; i++) {
          t.addPlayer('p$i', 'P$i', 5000, isBot: i > 0);
        }
        t.startRound();
        expect(t.seats.whereType<Seat>().every((s) => s.cards.length == 3), isTrue);
        final dealt = t.seats.whereType<Seat>().expand((s) => s.cards).toSet();
        expect(dealt.length, players * 3, reason: 'no card dealt twice');
        expect(t.pot, 10 * players);
        // One full lap of Blind chaal visits every seat once, in seat order after the dealer.
        final order = <int>[];
        for (var i = 0; i < players; i++) {
          order.add(t.turnSeat);
          expect(t.applyAction(t.seats[t.turnSeat]!.playerId, const GameAction(ActionType.chaal), 'c$i').ok, isTrue);
        }
        expect(order.toSet().length, players, reason: 'everyone gets a turn');
        for (var i = 1; i < order.length; i++) {
          expect(order[i], (order[i - 1] + 1) % players, reason: 'clockwise order');
        }
        expect(t.turnSeat, order.first, reason: 'back to the first player after a lap');
        expect(t.pot, 10 * players * 2);
        expect(t.totalChipsInPlay(), 5000 * players);
      });

      test('betting rules: Show only heads-up, Side Show only with 3+ players, Pack ends the hand correctly', () {
        final t = Table(TableConfig(boot: 10, maxStake: 640, maxSeats: players), (m) => m - 1);
        for (var i = 0; i < players; i++) {
          t.addPlayer('p$i', 'P$i', 5000, isBot: i > 0);
        }
        t.startRound();
        for (final s in t.seats.whereType<Seat>()) {
          expect(t.applyAction(s.playerId, const GameAction(ActionType.seen), 'seen${s.index}').ok, isTrue);
        }
        final turn = t.seats[t.turnSeat]!;
        final allowed = t.viewFor(turn.playerId).allowedActions;
        expect(allowed.contains(ActionType.show), players == 2);
        expect(allowed.contains(ActionType.sideShow), players >= 3);
        expect(allowed, containsAll([ActionType.chaal, ActionType.raise, ActionType.pack]));
        // Everyone but one packs: the last player takes the whole pot.
        var guard = 0;
        while (t.phase == TablePhase.playing && guard++ < 10) {
          expect(t.applyAction(t.seats[t.turnSeat]!.playerId, const GameAction(ActionType.pack), 'pk$guard').ok, isTrue);
        }
        expect(t.phase, TablePhase.roundOver);
        expect(t.lastResult!.winners.length, 1);
        expect(t.lastResult!.reason, RoundEndReason.lastOneStanding);
        expect(t.totalChipsInPlay(), 5000 * players);
      });

      test('a Show between the last two decides the winner and pays the whole pot', () {
        final t = Table(TableConfig(boot: 10, maxStake: 640, maxSeats: players), (m) => 0);
        for (var i = 0; i < players; i++) {
          t.addPlayer('p$i', 'P$i', 5000, isBot: i > 0);
        }
        t.startRound();
        var guard = 0;
        while (t.seats.whereType<Seat>().where((s) => s.status == SeatStatus.active).length > 2 && guard++ < 10) {
          t.applyAction(t.seats[t.turnSeat]!.playerId, const GameAction(ActionType.pack), 'pk$guard');
        }
        final pot = t.pot;
        final shower = t.seats[t.turnSeat]!;
        expect(t.applyAction(shower.playerId, const GameAction(ActionType.show), 'show').ok, isTrue);
        expect(t.phase, TablePhase.roundOver);
        expect(t.lastResult!.reason, RoundEndReason.show);
        expect(t.lastResult!.revealed.length, 2);
        final paid = t.lastResult!.winners.fold<int>(0, (a, w) => a + w.share);
        expect(t.lastResult!.pot, greaterThan(pot), reason: 'the Show is paid into the pot first');
        expect(paid, t.lastResult!.pot, reason: 'winners are paid exactly the final pot');
        expect(t.totalChipsInPlay(), 5000 * players);
      });

      test('bots play only legal moves and every hand finishes, 300 seeds', () {
        for (var seed = 1; seed <= 300; seed++) {
          final t = Table(TableConfig(boot: 10, maxStake: 640, maxSeats: players), seededRandomIntFor(seed));
          final rng = Random(seed);
          for (var p = 0; p < players; p++) {
            // Mixed stacks, some short, so all-in and side pots occur.
            t.addPlayer('b$p', 'B$p', seed.isEven ? 40 + rng.nextInt(300) : 5000, isBot: true);
          }
          final total = t.totalBuyIns;
          t.startRound();
          var guard = 0;
          while (t.phase == TablePhase.playing && guard++ < 500) {
            final pending = t.pendingSideShow;
            if (pending != null) {
              expect(players, greaterThanOrEqualTo(3), reason: 'no Side Show heads-up');
              final s = t.seats[pending.toSeat]!;
              final accept = botAcceptsSideShow(ownCards: s.cards, random: rng.nextDouble);
              expect(t.applyAction(s.playerId, GameAction(accept ? ActionType.acceptSideShow : ActionType.rejectSideShow), 'ss$guard').ok, isTrue);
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
            final res = t.applyAction(seat.playerId, action, 'a$guard', expectedVersion: t.version);
            expect(res.ok, isTrue, reason: 'seed $seed: illegal ${action.type} (${res.error})');
            expect(t.totalChipsInPlay(), total);
          }
          expect(t.phase, TablePhase.roundOver, reason: 'seed $seed must finish');
          final paid = t.lastResult!.winners.fold<int>(0, (a, w) => a + w.share);
          expect(paid, t.lastResult!.pot, reason: 'pot paid out exactly');
          expect(t.seats.whereType<Seat>().every((s) => s.chips >= 0), isTrue);
        }
      });

      test('a whole match through the controller completes and saves your chips', () {
        fakeAsync((async) {
          final c = _controller(async, bots, seed: 20 + bots, humanChips: 300);
          final startingTotal = 300 + PracticeChips.startingBalance * bots;
          final rng = Random(bots);
          c.start();
          var hands = 0;
          var lastRound = 0;
          var guard = 0;
          while (c.stage != PracticeStage.finished && guard++ < 40000) {
            async.elapse(const Duration(milliseconds: 400));
            final t = c.table!;
            if (t.roundNumber != lastRound) {
              lastRound = t.roundNumber;
              hands++;
            }
            if (c.sideShowAskedOfYou != null) {
              c.respondSideShow(rng.nextBool());
              continue;
            }
            if (c.stage == PracticeStage.playing && t.phase == TablePhase.playing) {
              final you = t.seatOf(PracticeController.youId)!;
              if (t.turnSeat == you.index) {
                final allowed = t.viewFor(PracticeController.youId).allowedActions;
                // Mostly pack, sometimes play on, so the match ends but betting, Show and Side Show are exercised.
                final r = rng.nextDouble();
                final type = r < 0.55
                    ? ActionType.pack
                    : r < 0.7 && allowed.contains(ActionType.show)
                    ? ActionType.show
                    : r < 0.78 && allowed.contains(ActionType.sideShow)
                    ? ActionType.sideShow
                    : allowed.contains(ActionType.chaal)
                    ? ActionType.chaal
                    : ActionType.pack;
                if (!you.seen && rng.nextBool()) c.act(ActionType.seen);
                c.act(type);
              }
            }
          }
          expect(c.stage, PracticeStage.finished, reason: 'the match ends');
          expect(hands, greaterThan(1));
          expect(c.table!.totalChipsInPlay(), startingTotal, reason: 'chips conserved across the match');
          async.flushMicrotasks();
          expect(c.chips.balance, c.table!.finalChips(PracticeController.youId), reason: 'your chips are saved');
          c.dispose();
        });
      });

      for (final size in landscapeScreens) {
        test('positions fit, stay on the table and never overlap at ${size.width.toInt()}x${size.height.toInt()}', () {
          final m = TableMetrics(size);
          final positions = TableMetrics.opponentPositions(bots);
          expect(positions.length, bots);
          expect(positions.toSet().length, bots, reason: 'each bot has its own place');
          final screen = Offset.zero & size;
          final rects = <String, Rect>{'you (info)': m.humanInfo, 'you (cards)': m.humanCards, for (final p in positions) p.name: m.seatRectAt(p)};
          for (final p in positions) {
            final r = m.seatRectAt(p);
            expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight), isTrue, reason: '${p.name} on screen');
            expect(_insideOval(r.center, m.table), isTrue, reason: '${p.name} on the table');
            expect(r.overlaps(m.potArea), isFalse, reason: '${p.name} overlaps the pot');
            expect(r.overlaps(m.topBar), isFalse, reason: '${p.name} overlaps the top bar');
            expect(r.overlaps(m.actionBar), isFalse, reason: '${p.name} overlaps the buttons');
          }
          final names = rects.keys.toList();
          for (var a = 0; a < names.length; a++) {
            for (var b = a + 1; b < names.length; b++) {
              if (names[a] == 'you (info)' && names[b] == 'you (cards)') continue;
              expect(rects[names[a]]!.overlaps(rects[names[b]]!), isFalse, reason: '${names[a]} overlaps ${names[b]}');
            }
          }
          final pill = m.statusPillFor(bots);
          for (final e in rects.entries) {
            expect(pill.overlaps(e.value), isFalse, reason: 'status pill overlaps ${e.key}');
          }
          expect(pill.overlaps(m.potArea), isFalse);
          // Symmetric: the layout mirrors about the centre line, and the bots are spread above you.
          final centres = positions.map((p) => m.seatRectAt(p).center).toList();
          for (var i = 0; i < centres.length; i++) {
            final mirror = centres[centres.length - 1 - i];
            expect((centres[i].dx + mirror.dx - size.width).abs() < 1, isTrue, reason: 'mirror x');
            expect((centres[i].dy - mirror.dy).abs() < 1, isTrue, reason: 'mirror y');
            expect(centres[i].dy < m.humanCards.center.dy, isTrue, reason: 'bots sit above you');
          }
          // Clockwise from you: left side first, right side last.
          for (var i = 1; i < centres.length; i++) {
            expect(centres[i].dx >= centres[i - 1].dx, isTrue, reason: 'clockwise order');
          }
        });
      }

      testWidgets('table screen shows exactly $players players, in their places, without overflow', (tester) async {
        for (final size in const [Size(915, 412), Size(1280, 720), Size(1024, 768)]) {
          tester.view.physicalSize = ui.Size(size.width, size.height);
          tester.view.devicePixelRatio = 1;
          SharedPreferences.setMockInitialValues({});
          final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
          final chips = await PracticeChips.load(store);
          final controller = PracticeController(chips: chips, botCount: bots, random: Random(3));
          final settings = AppSettings(store)..load();
          await precacheHall(tester);
          await tester.pumpWidget(
            MaterialApp(
              theme: teenPattiTheme(),
              home: TableScreen(controller: controller, settings: settings),
            ),
          );
          for (var i = 0; i < 16; i++) {
            await tester.pump(const Duration(milliseconds: 250));
          }
          expect(tester.takeException(), isNull, reason: 'no overflow at $size');
          expect(find.byType(Avatar), findsNWidgets(players), reason: 'no empty or fake seats');
          expect(find.textContaining('· CPU'), findsNWidgets(bots));
          expect(find.byType(FlipCard), findsNWidgets(3 * players), reason: 'three cards per player, none for unused seats');
          // Each bot is drawn inside its layout position.
          final m = TableMetrics(size);
          final t = controller.table!;
          final positions = TableMetrics.opponentPositions(bots);
          for (var i = 1; i <= bots; i++) {
            final name = t.seats[i]!.displayName;
            final at = tester.getCenter(find.text('$name · CPU'));
            expect(m.seatRectAt(positions[i - 1]).inflate(2).contains(at), isTrue, reason: '$name at ${positions[i - 1].name} ($size)');
          }
          // You stay at the bottom.
          expect(tester.getCenter(find.text('You')).dy > size.height * 0.55, isTrue);
          controller.dispose();
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
        }
        tester.view.reset();
      });

      testWidgets('golden: $players-player table 915x412', (tester) async {
        tester.view.physicalSize = const ui.Size(915, 412);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
        final chips = await PracticeChips.load(store);
        final controller = PracticeController(chips: chips, botCount: bots, random: Random(7));
        final settings = AppSettings(store)..load();
        await precacheHall(tester);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: teenPattiTheme(),
            home: TableScreen(controller: controller, settings: settings),
          ),
        );
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        await expectLater(find.byType(TableScreen), matchesGoldenFile('goldens/table_${players}p_915x412.png'));
        controller.dispose();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
      });
    });
  }

  testWidgets('home: pick a bot count, play with it, and the choice is kept when you come back', (tester) async {
    tester.view.physicalSize = const ui.Size(915, 412);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
    final settings = AppSettings(store)..load();
    await tester.pumpWidget(
      MaterialApp(
        theme: teenPattiTheme(),
        home: HomeScreen(store: store, settings: settings),
      ),
    );
    await tester.pump();
    expect(find.text('Number of Bots'), findsOneWidget);
    for (final b in botCounts) {
      expect(find.byKey(ValueKey('bots-$b')), findsOneWidget);
    }
    expect(find.text('Practice against 4 bots'), findsOneWidget, reason: 'default 4 bots');

    await tester.tap(find.byKey(const ValueKey('bots-2')));
    await tester.pump();
    expect(find.text('Practice against 2 bots'), findsOneWidget);
    expect(GameSetup.load(store).botCount, 2, reason: 'saved straight away');

    await tester.tap(find.byKey(const ValueKey('play-button')));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.byType(TableScreen), findsOneWidget);
    expect(find.byType(Avatar), findsNWidgets(3), reason: 'you plus 2 bots');

    // Back to the setup screen: the choice is still 2.
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.pop();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('Practice against 2 bots'), findsOneWidget);

    // A fresh home screen (app restart) also remembers it.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: teenPattiTheme(),
        home: HomeScreen(store: store, settings: settings),
      ),
    );
    await tester.pump();
    expect(find.text('Practice against 2 bots'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}

RandomInt seededRandomIntFor(int seed) {
  final r = Random(seed);
  return (max) => r.nextInt(max);
}
