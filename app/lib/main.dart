import 'package:material_ui/material_ui.dart';

import 'settings.dart';
import 'storage.dart';
import 'ui/home_screen.dart';
import 'ui/info_screens.dart';
import 'ui/playing_card.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Version 1.0 is offline: nothing here opens a network connection.
  // Teen Patti is a landscape game: lock the orientation and hide the system bars.
  await lockLandscape();
  final store = await PreferencesStore.open();
  final settings = AppSettings(store)..load();
  runApp(TeenPattiApp(store: store, settings: settings));
}

class TeenPattiApp extends StatelessWidget {
  const TeenPattiApp({super.key, required this.store, required this.settings});
  final PreferencesStore store;
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Teen Patti',
      debugShowCheckedModeBanner: false,
      theme: teenPattiTheme(),
      routes: {
        '/how-to-play': (_) => const HowToPlayScreen(),
        '/about': (_) => const AboutScreen(),
      },
      home: HomeScreen(store: store, settings: settings),
    );
  }
}
