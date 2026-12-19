import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:teenpatti/core/practice_chips.dart';
import 'package:teenpatti/game/practice_controller.dart';
import 'package:teenpatti/main.dart';
import 'package:teenpatti/settings.dart';
import 'package:material_ui/material_ui.dart' show Text, ValueKey;
import 'package:teenpatti/storage.dart';
import 'package:teenpatti/ui/format.dart';

import 'device_flow_test.dart' show markerKey;

/// Second on-device run, after the app process was restarted and reinstalled over itself:
/// the chips and the bot count from the first run must still be there.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('second run: chips and bot count survive an app restart', (tester) async {
    final store = await PreferencesStore.open();
    final expected = store.getInt(markerKey);
    expect(expected, isNotNull, reason: 'the first run left its marker');
    expect(store.getInt(PracticeChips.balanceKey), expected);
    expect(GameSetup.load(store).botCount, 3);

    final settings = AppSettings(store)..load();
    await tester.pumpWidget(TeenPattiApp(store: store, settings: settings));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.widget<Text>(find.byKey(const ValueKey('chip-balance'))).data, formatChips(expected!));
    expect(find.text('Practice against 3 bots'), findsOneWidget);
  });
}
