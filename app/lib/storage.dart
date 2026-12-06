import 'package:shared_preferences/shared_preferences.dart';

import 'core/practice_chips.dart';

/// On-device storage for practice chips and settings. Nothing here touches the network.
class PreferencesStore implements KeyValueStore {
  PreferencesStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<PreferencesStore> open() async => PreferencesStore(await SharedPreferences.getInstance());

  @override
  int? getInt(String key) => _prefs.getInt(key);

  @override
  Future<void> setInt(String key, int value) => _prefs.setInt(key, value);

  bool? getBool(String key) => _prefs.getBool(key);

  Future<void> setBool(String key, bool value) => _prefs.setBool(key, value);

  double? getDouble(String key) => _prefs.getDouble(key);

  Future<void> setDouble(String key, double value) => _prefs.setDouble(key, value);
}
