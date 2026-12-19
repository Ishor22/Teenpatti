import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Card, Table;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/settings.dart';
import 'package:teenpatti/storage.dart';
import 'package:teenpatti/ui/home_screen.dart';
import 'package:teenpatti/ui/info_screens.dart';
import 'package:teenpatti/ui/settings_screen.dart';
import 'package:teenpatti/ui/theme.dart';

import 'fonts_setup.dart';

Future<void> _size(WidgetTester tester, Size size) async {
  tester.view.physicalSize = ui.Size(size.width, size.height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<PreferencesStore> _store(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  return (await tester.runAsync(PreferencesStore.open))!;
}

void main() {
  setUpAll(loadRoboto);

  for (final size in const [Size(915, 412), Size(1280, 720)]) {
    final tag = '${size.width.toInt()}x${size.height.toInt()}';

    testWidgets('home screen is landscape, fits the screen and has the main actions: $tag', (tester) async {
      await _size(tester, size);
      final store = await _store(tester);
      final settings = AppSettings(store)..load();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: teenPattiTheme(),
          home: HomeScreen(store: store, settings: settings),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'no overflow on the home screen');
      expect(find.text('TEEN PATTI'), findsOneWidget);
      expect(find.text('CLASSIC TEEN PATTI'), findsOneWidget);
      expect(find.text('PLAY NOW'), findsOneWidget);
      expect(find.byKey(const ValueKey('chip-balance')), findsOneWidget);
      expect(find.text('5,000'), findsOneWidget, reason: 'practice chips shown with a separator, no currency sign');
      // Every main control is on screen: play, rules, about and settings.
      final screen = Offset.zero & size;
      for (final f in [
        find.text('PLAY NOW'),
        find.byTooltip('How to play'),
        find.byTooltip('About'),
        find.byTooltip('Settings'),
        find.text('Number of Bots'),
      ]) {
        final rect = tester.getRect(f);
        expect(screen.contains(rect.topLeft) && screen.contains(rect.bottomRight), isTrue, reason: '$f is fully visible');
      }
      // Features that need internet are shown as Coming soon and only explain that.
      for (final label in [
        'MUFLIS /\nAK47',
        'HIGH ROLLER\nTOURNAMENT',
        'PRIVATE\nTABLE',
        'LEADERBOARDS',
        'FACEBOOK',
        'VOICE ROOM',
        'DAILY REWARDS',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('COMING SOON'), findsNWidgets(3));
      await tester.tap(find.text('LEADERBOARDS'));
      await tester.pumpAndSettle();
      expect(find.text('Leaderboards'), findsOneWidget, reason: 'dialog title');
      expect(find.textContaining('Coming soon.'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Coming soon.'), findsNothing);
      // Nothing else happens: still on the lobby.
      expect(find.text('PLAY NOW'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('settings screen has the switches and the chip reset, without overflow: $tag', (tester) async {
      await _size(tester, size);
      final store = await _store(tester);
      final settings = AppSettings(store)..load();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: teenPattiTheme(),
          home: SettingsScreen(settings: settings, store: store),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('Sound effects'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
      expect(find.text('Vibration'), findsOneWidget);
      expect(find.textContaining('Reset chips'), findsOneWidget);
    });

    testWidgets('how to play screen shows the rules and example cards, without overflow: $tag', (tester) async {
      await _size(tester, size);
      await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: teenPattiTheme(), home: const HowToPlayScreen()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('Goal'), findsOneWidget);
      expect(find.text('Boot'), findsOneWidget);
    });
  }

  testWidgets('Settings reset from the home screen changes the saved chips (regression)', (tester) async {
    await _size(tester, const Size(915, 412));
    final store = await _store(tester);
    await tester.runAsync(() => store.setInt(PracticeChips.balanceKey, 120));
    final settings = AppSettings(store)..load();
    await tester.pumpWidget(
      MaterialApp(
        theme: teenPattiTheme(),
        home: SettingsScreen(settings: settings, store: store),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.textContaining('Reset chips'));
    await tester.tap(find.textContaining('Reset chips'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(store.getInt(PracticeChips.balanceKey), PracticeChips.startingBalance);
  });

  testWidgets('golden: home screen 915x412', (tester) async {
    await _size(tester, const Size(915, 412));
    final store = await _store(tester);
    final settings = AppSettings(store)..load();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: teenPattiTheme(),
        home: HomeScreen(store: store, settings: settings),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(HomeScreen), matchesGoldenFile('goldens/home_915x412.png'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
