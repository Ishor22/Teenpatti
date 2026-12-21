import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'settings.dart';
import 'storage.dart';
import 'ui/home_screen.dart';
import 'ui/info_screens.dart';
import 'ui/playing_card.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The Cinzel title font is open source; its licence appears in About > licences.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Cinzel'], await rootBundle.loadString('assets/fonts/Cinzel-OFL.txt'));
  });
  // Version 1.0 is offline: nothing here opens a network connection.
  // Teen Patti is a landscape game: lock the orientation and hide the system bars.
  await lockLandscape();
  final store = await PreferencesStore.open();
  final settings = AppSettings(store)..load();
  runApp(TeenPattiApp(store: store, settings: settings));
  // Load the common effects and start the music loop after the first frame, so start-up stays fast.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    settings.preload();
    settings.startMusic();
  });
}

class TeenPattiApp extends StatefulWidget {
  const TeenPattiApp({super.key, required this.store, required this.settings});
  final PreferencesStore store;
  final AppSettings settings;

  @override
  State<TeenPattiApp> createState() => _TeenPattiAppState();
}

/// Pauses music and effects while the app is in the background, and resumes them when it returns.
class _TeenPattiAppState extends State<TeenPattiApp> with WidgetsBindingObserver {
  PreferencesStore get store => widget.store;
  AppSettings get settings => widget.settings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => settings.onLifecycle(state);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Teen Patti Offline',
      debugShowCheckedModeBanner: false,
      theme: teenPattiTheme(),
      routes: {'/how-to-play': (_) => const HowToPlayScreen(), '/about': (_) => const AboutScreen()},
      home: HomeScreen(store: store, settings: settings),
    );
  }
}
