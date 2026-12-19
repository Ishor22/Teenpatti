import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' hide Card, Table;
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/game/practice_controller.dart';
import 'package:teenpatti/main.dart';
import 'package:teenpatti/settings.dart';
import 'package:teenpatti/storage.dart';
import 'package:teenpatti/ui/format.dart';
import 'package:teenpatti/ui/playing_card.dart';
import 'package:teenpatti/ui/table_screen.dart';

/// Marker the second run uses to prove that chips and the bot count survived an app restart.
const markerKey = 'device_test.expectedChips';

/// Runs on a real Android device or emulator, in release mode (`flutter drive --release`):
/// start-up, landscape, audio, every bot count, a played hand, saved chips, and store screenshots.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Real waiting: pumps frames while real time passes (game timers and animations run on the real clock).
  Future<void> wait(WidgetTester tester, int ms) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> shot(String name) async {
    if (Platform.isAndroid) await binding.takeScreenshot(name);
  }

  Future<void> tapIfPresent(WidgetTester tester, Finder f) async {
    if (f.evaluate().isNotEmpty) {
      await tester.tap(f.first, warnIfMissed: false);
      await tester.pump();
    }
  }

  testWidgets('first run: start-up, audio, every bot count, play, leave and save', (tester) async {
    if (Platform.isAndroid) await binding.convertFlutterSurfaceToImage();
    await lockLandscape();
    final store = await PreferencesStore.open();
    final settings = AppSettings(store)..load();
    await tester.pumpWidget(TeenPattiApp(store: store, settings: settings));
    await settings.preload();
    await settings.startMusic();
    await wait(tester, 2500);

    // Landscape, fresh install defaults.
    final size = tester.view.physicalSize;
    expect(size.width > size.height, isTrue, reason: 'the game runs in landscape ($size)');
    expect(find.text('Number of Bots'), findsOneWidget);
    expect(find.text('Practice against 4 bots'), findsOneWidget, reason: 'default 4 bots');
    expect(find.text(formatChips(PracticeChips.startingBalance)), findsOneWidget);

    // Audio: every sound file is in the release bundle, and the music loop is really playing on the device.
    for (final s in Sfx.values) {
      final data = await rootBundle.load('assets/sounds/${s.file}.wav');
      expect(data.lengthInBytes, greaterThan(1000), reason: '${s.file}.wav bundled');
    }
    expect((await rootBundle.load('assets/sounds/music.ogg')).lengthInBytes, greaterThan(10000));
    expect(settings.musicShouldPlay, isTrue);
    expect(settings.isMusicPlaying, isTrue, reason: 'music playing on the device');
    for (final s in Sfx.values) {
      await settings.play(s);
      await wait(tester, 60);
    }
    await shot('01_home');

    final screenshotsTaken = <String>{};
    for (final bots in [4, 1, 2, 3]) {
      await tester.tap(find.byKey(ValueKey('bots-$bots')));
      await wait(tester, 300);
      expect(GameSetup.load(store).botCount, bots, reason: 'choice saved');
      expect(find.text('Practice against $bots ${bots == 1 ? 'bot' : 'bots'}'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('play-button')));
      await wait(tester, 4500); // start delay + deal animation

      expect(find.byType(TableScreen), findsOneWidget);
      expect(find.byType(Avatar), findsNWidgets(bots + 1), reason: 'you plus $bots bots, no empty seats');
      expect(find.byType(FlipCard), findsNWidgets(3 * (bots + 1)), reason: 'three cards each');
      expect(tester.takeException(), isNull);

      // Look at your cards and play: Seen, then Chaal / Show / Side Show, accepting any Side Show you are asked for.
      await tapIfPresent(tester, find.byKey(const ValueKey('act-see')));
      await wait(tester, 1200);
      if (bots == 4) await shot('02_table_5_players');
      if (bots == 2) await shot('03_table_3_players');
      var resultSeen = false;
      final end = DateTime.now().add(const Duration(seconds: 90));
      while (DateTime.now().isBefore(end)) {
        if (find.text('Accept').evaluate().isNotEmpty) {
          if (!screenshotsTaken.contains('ss')) {
            await shot('04_side_show');
            screenshotsTaken.add('ss');
          }
          await tapIfPresent(tester, find.text('Accept'));
        }
        await tapIfPresent(tester, find.byKey(const ValueKey('act-sideshow')));
        await tapIfPresent(tester, find.byKey(const ValueKey('act-show')));
        await tapIfPresent(tester, find.byKey(const ValueKey('act-chaal')));
        await wait(tester, 700);
        if (find.text('Next round').evaluate().isNotEmpty) {
          resultSeen = true;
          break;
        }
      }
      expect(resultSeen, isTrue, reason: 'a hand with $bots bots reaches the result panel');
      if (!screenshotsTaken.contains('result')) {
        await wait(tester, 900);
        await shot('05_result');
        screenshotsTaken.add('result');
      }
      expect(tester.takeException(), isNull);

      // Leave through the back button and the confirmation dialog.
      await tester.tap(find.byTooltip('Back'));
      await wait(tester, 600);
      if (find.text('Leave').evaluate().isNotEmpty) {
        await tester.tap(find.text('Leave'));
      } else {
        await tapIfPresent(tester, find.text('Home'));
      }
      await wait(tester, 1500);
      expect(find.text('Number of Bots'), findsOneWidget, reason: 'back on the home screen');

      // Chips are saved and shown on the home screen.
      final saved = store.getInt(PracticeChips.balanceKey);
      expect(saved, isNotNull);
      expect(find.byKey(const ValueKey('chip-balance')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('chip-balance'))).data, formatChips(saved!));
    }

    // Leave 3 bots selected and record the chip balance for the second run (after an app restart).
    await tester.tap(find.byKey(const ValueKey('bots-3')));
    await wait(tester, 300);
    await store.setInt(markerKey, store.getInt(PracticeChips.balanceKey)!);
    await shot('06_home_3_bots');
  });
}
