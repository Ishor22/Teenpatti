import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Card, Table;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/game/practice_controller.dart';
import 'package:teenpatti/settings.dart';
import 'package:teenpatti/storage.dart';
import 'package:teenpatti/ui/playing_card.dart';
import 'package:teenpatti/ui/table_screen.dart';
import 'package:teenpatti/ui/theme.dart';

import 'fonts_setup.dart';

/// Renders the real table screen at a given landscape size with a seeded, deterministic match.
Future<PracticeController> _pumpTable(WidgetTester tester, Size size, {int seed = 7, double dpr = 1}) async {
  tester.view.physicalSize = ui.Size(size.width * dpr, size.height * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final store = await tester.runAsync(PreferencesStore.open) as PreferencesStore;
  final chips = await PracticeChips.load(store);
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
  // Let the deal animations and the first bot turns run.
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  // Tear down after the test: stop the controller's timers so nothing is left pending.
  addTearDown(() async {
    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
  return controller;
}

void main() {
  setUpAll(loadRoboto);

  for (final size in const [Size(1280, 720), Size(915, 412), Size(1024, 768), Size(2400, 1000)]) {
    testWidgets('table renders without overflow at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      await _pumpTable(tester, size);
      expect(tester.takeException(), isNull, reason: 'no overflow or paint errors');
      expect(find.text('TEEN PATTI'), findsOneWidget);
      expect(find.textContaining('POT'), findsWidgets);
      // Five seats: one human and four computer opponents, each with an avatar.
      expect(find.byType(Avatar), findsNWidgets(5));
      // Your three cards are always built (face-up or face-down).
      expect(find.byType(PlayingCard), findsWidgets);
    });
  }

  testWidgets('golden: landscape table 1280x720', (tester) async {
    await _pumpTable(tester, const Size(1280, 720));
    await expectLater(find.byType(TableScreen), matchesGoldenFile('goldens/table_1280x720.png'));
  });

  testWidgets('golden: landscape table 915x412 (phone)', (tester) async {
    await _pumpTable(tester, const Size(915, 412));
    await expectLater(find.byType(TableScreen), matchesGoldenFile('goldens/table_915x412.png'));
  });

  testWidgets('golden: landscape table 1024x768 (tablet)', (tester) async {
    await _pumpTable(tester, const Size(1024, 768));
    await expectLater(find.byType(TableScreen), matchesGoldenFile('goldens/table_1024x768.png'));
  });
}
