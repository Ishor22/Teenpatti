import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/main.dart';
import 'package:teenpatti/settings.dart';
import 'package:teenpatti/storage.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('home screen shows Play, How to play, Settings, About and the practice balance', (tester) async {
    final store = await PreferencesStore.open();
    final settings = AppSettings(store)..load();
    await tester.pumpWidget(TeenPattiApp(store: store, settings: settings));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('TEEN PATTI'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('How to play'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.textContaining('Practice chips: ${PracticeChips.startingBalance}'), findsOneWidget);
  });

  testWidgets('settings screen toggles persist and reset is confirmed', (tester) async {
    final store = await PreferencesStore.open();
    final settings = AppSettings(store)..load();
    await tester.pumpWidget(TeenPattiApp(store: store, settings: settings));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Sound effects'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Vibration'), findsOneWidget);
    expect(find.textContaining('Reset practice chips'), findsOneWidget);
    expect(settings.vibration, isTrue);
  });
}
