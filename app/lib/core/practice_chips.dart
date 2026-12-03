/// Storage for one integer. The app uses shared_preferences; tests use memory.
abstract class KeyValueStore {
  int? getInt(String key);
  Future<void> setInt(String key, int value);
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, int> _values = {};
  @override
  int? getInt(String key) => _values[key];
  @override
  Future<void> setInt(String key, int value) async => _values[key] = value;
}

/// Virtual practice chips. Game points with no monetary value. Never sent anywhere; cannot go below zero.
class PracticeChips {
  PracticeChips._(this._store, this.balance);

  static const String balanceKey = 'practice.chips';
  static const int startingBalance = 5000;

  final KeyValueStore _store;
  int balance;

  /// The storage these chips are saved in (used by Settings to reset the same store).
  KeyValueStore get store => _store;

  static Future<PracticeChips> load(KeyValueStore store) async {
    final saved = store.getInt(balanceKey);
    return PracticeChips._(store, saved != null && saved >= 0 ? saved : startingBalance);
  }

  Future<void> setBalance(int value) async {
    if (value < 0) throw ArgumentError('practice chips cannot be negative');
    balance = value;
    await _store.setInt(balanceKey, value);
  }

  Future<void> reset() => setBalance(startingBalance);

  bool canAfford(int amount) => amount >= 0 && amount <= balance;
}
