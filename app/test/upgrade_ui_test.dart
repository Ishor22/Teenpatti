import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Card, Table;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/core/table.dart';
import 'package:teenpatti/game/practice_controller.dart';
import 'package:teenpatti/settings.dart';
import 'package:teenpatti/storage.dart';
import 'package:teenpatti/ui/playing_card.dart';
import 'package:teenpatti/ui/settings_screen.dart';
import 'package:teenpatti/ui/table_screen.dart';
import 'package:teenpatti/ui/theme.dart';

import 'fonts_setup.dart';

class _Rig {
  _Rig(this.controller, this.settings, this.store);
  final PracticeController controller;
  final AppSettings settings;
  final PreferencesStore store;
  Table get t => controller.table!;
}

/// Opens the real table screen at phone landscape size and waits until the first hand is dealt.
Future<_Rig> _openTable(WidgetTester tester, {int seed = 5, int? startingChips}) async {
  tester.view.physicalSize = const ui.Size(915, 412);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
  final chips = await PracticeChips.load(store);
  if (startingChips != null) await chips.setBalance(startingChips);
  final controller = PracticeController(chips: chips, random: Random(seed));
  final settings = AppSettings(store)..load();
  await precacheHall(tester);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: teenPattiTheme(),
      home: TableScreen(controller: controller, settings: settings),
    ),
  );
  for (var i = 0; i < 8 && controller.stage != PracticeStage.playing; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  expect(controller.stage, PracticeStage.playing);
  addTearDown(() async {
    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
  return _Rig(controller, settings, store);
}

int _ids = 0;
void _apply(Table t, Seat s, ActionType type) {
  final r = t.applyAction(s.playerId, GameAction(type), 'test-${_ids++}');
  expect(r.ok, isTrue, reason: '${s.displayName} $type: ${r.error}');
}

/// Everyone looks at their cards, then the table plays Chaal until it is [seat]'s turn.
void _seenAndChaalUntil(Table t, Seat seat) {
  for (final s in t.seats.whereType<Seat>()) {
    if (!s.seen) _apply(t, s, ActionType.seen);
  }
  var guard = 0;
  while (t.turnSeat != seat.index && guard++ < 10) {
    _apply(t, t.seats[t.turnSeat]!, ActionType.chaal);
  }
  expect(t.turnSeat, seat.index);
}

void main() {
  setUpAll(loadRoboto);

  group('audio settings', () {
    test('music and effects switches and volumes are saved and restored', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await PreferencesStore.open();
      final a = AppSettings(store)..load();
      expect(a.music, isTrue);
      expect(a.sound, isTrue);
      expect(a.musicVolume, AppSettings.defaultMusicVolume);
      expect(a.sfxVolume, AppSettings.defaultSfxVolume);
      expect(a.musicVolume < a.sfxVolume, isTrue, reason: 'music sits under the effects by default');

      await a.setMusic(false);
      await a.setSound(false);
      await a.setMusicVolume(0.2);
      await a.setSfxVolume(0.65);
      final b = AppSettings(store)..load();
      expect(b.music, isFalse);
      expect(b.sound, isFalse);
      expect(b.musicVolume, closeTo(0.2, 1e-9));
      expect(b.sfxVolume, closeTo(0.65, 1e-9));
    });

    test('volumes are clamped to 0..1', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await PreferencesStore.open();
      final a = AppSettings(store)..load();
      await a.setMusicVolume(3);
      await a.setSfxVolume(-1);
      expect(a.musicVolume, 1);
      expect(a.sfxVolume, 0);
    });

    testWidgets('music pauses in the background and resumes in front, following the settings', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
      final a = AppSettings(store)..load();
      expect(a.musicShouldPlay, isFalse, reason: 'not started yet');
      a.debugMarkMusicStarted();
      expect(a.musicShouldPlay, isTrue);
      a.music = false;
      expect(a.musicShouldPlay, isFalse, reason: 'Music switched off');
      a.music = true;
      a.musicVolume = 0;
      expect(a.musicShouldPlay, isFalse, reason: 'volume at zero');
      a.musicVolume = 0.4;
      a.onLifecycle(AppLifecycleState.paused); // state changes at once; the audio call finishes later
      expect(a.musicShouldPlay, isFalse, reason: 'app in the background');
      a.onLifecycle(AppLifecycleState.resumed);
      expect(a.musicShouldPlay, isTrue, reason: 'back in front');
      a.dispose();
    });

    testWidgets('settings screen shows music and effects switches with volume sliders', (tester) async {
      tester.view.physicalSize = const ui.Size(915, 412);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
      final settings = AppSettings(store)..load();
      await tester.pumpWidget(
        MaterialApp(
          theme: teenPattiTheme(),
          home: SettingsScreen(settings: settings, store: store),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('music-switch')), findsOneWidget);
      expect(find.byKey(const ValueKey('sfx-switch')), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));

      // Drag the music slider to the far left: volume 0, saved.
      final slider = find.descendant(of: find.byKey(const ValueKey('music-volume')), matching: find.byType(Slider));
      await tester.drag(slider, const Offset(-600, 0));
      await tester.pump();
      expect(settings.musicVolume, 0);
      final reloaded = AppSettings(store)..load();
      expect(reloaded.musicVolume, 0);

      // Turning music off disables its slider.
      await tester.tap(find.byKey(const ValueKey('music-switch')));
      await tester.pump();
      expect(settings.music, isFalse);
      final s = tester.widget<Slider>(slider);
      expect(s.onChanged, isNull);
      settings.dispose();
    });
  });

  group('Side Show on the table screen', () {
    Future<(_Rig, Seat, Seat)> askYou(WidgetTester tester) async {
      final rig = await _openTable(tester);
      final t = rig.t;
      final you = t.seatOf(PracticeController.youId)!;
      final requester = t.seats.whereType<Seat>().firstWhere((s) => s.isBot && t.sideShowTarget(s)?.index == you.index);
      _seenAndChaalUntil(t, requester);
      _apply(t, requester, ActionType.sideShow);
      rig.controller.debugSync();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return (rig, you, requester);
    }

    testWidgets('a bot asks you: the prompt shows, nothing moves until you answer, Accept compares privately', (tester) async {
      final (rig, you, requester) = await askYou(tester);
      expect(find.byKey(const ValueKey('side-show-prompt')), findsOneWidget);
      expect(find.text('${requester.displayName} asks for a Side Show'), findsOneWidget);
      expect(rig.controller.sideShowAskedOfYou, requester.displayName);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100)); // let the deal and chip flights finish for the golden
      }
      await expectLater(find.byType(TableScreen), matchesGoldenFile('goldens/side_show_prompt_915x412.png'));

      // Waiting does not answer for you.
      await tester.pump(const Duration(seconds: 5));
      expect(rig.t.pendingSideShow, isNotNull);

      final before = rig.t.totalChipsInPlay();
      await tester.tap(find.text('Accept'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(rig.t.pendingSideShow, isNull);
      expect(find.byKey(const ValueKey('side-show-prompt')), findsNothing);
      expect(find.byKey(const ValueKey('side-show-banner')), findsOneWidget);
      final packed = [you, requester].where((s) => s.status == SeatStatus.packed).toList();
      expect(packed.length, 1, reason: 'exactly one of the two packs');
      final notice = rig.controller.sideShowNotice!;
      expect(notice.youInvolved, isTrue);
      expect(notice.yourCards, isNotNull, reason: 'you see both hands because you took part');
      expect(notice.theirCards, isNotNull);
      expect(rig.t.totalChipsInPlay(), before, reason: 'a Side Show moves no chips');
      expect(tester.takeException(), isNull);

      // The banner disappears on its own.
      await tester.pump(const Duration(seconds: 5));
      expect(find.byKey(const ValueKey('side-show-banner')), findsNothing);
    });

    testWidgets('Refuse keeps both players in the hand and play continues', (tester) async {
      final (rig, you, requester) = await askYou(tester);
      await tester.tap(find.text('Refuse'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(rig.t.pendingSideShow, isNull);
      expect(you.status, SeatStatus.active);
      expect(requester.status, SeatStatus.active);
      expect(find.textContaining('refused'), findsOneWidget);
      expect(rig.controller.sideShowNotice!.yourCards, isNull, reason: 'no cards are shown after a refusal');
    });

    testWidgets('you can ask for a Side Show from the action bar; a bot answers', (tester) async {
      final rig = await _openTable(tester, seed: 9);
      final t = rig.t;
      final you = t.seatOf(PracticeController.youId)!;
      _seenAndChaalUntil(t, you);
      rig.controller.debugSync();
      await tester.pump();
      final target = t.sideShowTarget(you)!;
      final button = tester.widget<ActionButton>(find.byKey(const ValueKey('act-sideshow')));
      expect(button.enabled, isTrue);
      expect(button.semanticsHint, 'with ${target.displayName}');
      // Your turn with your cards seen: every button is lit, as in the table mockup.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await expectLater(find.byType(TableScreen), matchesGoldenFile('goldens/your_turn_915x412.png'));
      await tester.tap(find.byKey(const ValueKey('act-sideshow')));
      await tester.pump();
      expect(t.pendingSideShow?.toSeat, target.index);
      // The bot answers within about two seconds.
      await tester.pump(const Duration(seconds: 2));
      expect(t.pendingSideShow, isNull);
      expect(t.lastSideShow, isNotNull);
      expect(find.byKey(const ValueKey('side-show-banner')), findsOneWidget);
    });
  });

  testWidgets('opponents who play Seen keep their cards hidden from you (regression: card leak)', (tester) async {
    final rig = await _openTable(tester, seed: 6);
    final t = rig.t;
    for (final s in t.seats.whereType<Seat>().where((s) => s.isBot)) {
      _apply(t, s, ActionType.seen);
    }
    rig.controller.debugSync();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final flips = tester.widgetList<FlipCard>(find.byType(FlipCard)).toList();
    expect(flips.length, 15, reason: 'three cards for each of the five seats');
    expect(flips.where((f) => f.faceUp), isEmpty, reason: 'you have not looked and no bot card may be shown');

    // You look: exactly your own three cards turn face up.
    _apply(t, t.seatOf(PracticeController.youId)!, ActionType.seen);
    rig.controller.debugSync();
    await tester.pump();
    expect(tester.widgetList<FlipCard>(find.byType(FlipCard)).where((f) => f.faceUp).length, 3);
  });

  testWidgets('All-in replaces Chaal when you cannot pay, and the seat shows ALL-IN', (tester) async {
    final rig = await _openTable(tester, seed: 4, startingChips: 25);
    final t = rig.t;
    final you = t.seatOf(PracticeController.youId)!;
    expect(you.chips, 15, reason: '25 less the boot of 10');
    _seenAndChaalUntil(t, you);
    rig.controller.debugSync();
    await tester.pump();
    // Seen chaal costs 2 x stake = 20 > 15.
    expect(find.byKey(const ValueKey('act-allin')), findsOneWidget);
    expect(find.byKey(const ValueKey('act-chaal')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('act-allin')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(you.allIn, isTrue);
    expect(you.chips, 0);
    expect(find.text('ALL-IN'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving the table mid-deal leaves no timers, tickers or audio callbacks behind', (tester) async {
    tester.view.physicalSize = const ui.Size(915, 412);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
    final chips = await PracticeChips.load(store);
    final controller = PracticeController(chips: chips, random: Random(2));
    final settings = AppSettings(store)..load();
    await precacheHall(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: teenPattiTheme(),
        home: TableScreen(controller: controller, settings: settings),
      ),
    );
    // Stop in the middle of the deal: cards in flight, deal sounds queued.
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(DealIn), findsWidgets);
    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    expect(controller.onEvent, isNull, reason: 'the screen unhooks its event handler');
    expect(tester.binding.transientCallbackCount, 0, reason: 'no animation tickers left running');
    // No pump with time here: the test framework fails if any Timer is still pending.
  });

  testWidgets('reduced motion: the table still deals and plays without flights or confetti', (tester) async {
    tester.view.physicalSize = const ui.Size(915, 412);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
    final chips = await PracticeChips.load(store);
    final controller = PracticeController(chips: chips, random: Random(2));
    final settings = AppSettings(store)..load();
    await precacheHall(tester);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(915, 412), disableAnimations: true),
        child: MaterialApp(
          theme: teenPattiTheme(),
          home: TableScreen(controller: controller, settings: settings),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(controller.stage, PracticeStage.playing);
    expect(find.byType(PlayingCard), findsWidgets);
    expect(tester.takeException(), isNull);
    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
