import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'storage.dart';

enum Sfx { deal, chip, pack, turn, win }

/// Sound, music and vibration switches. Defaults are on. Settings are stored on the device.
class AppSettings extends ChangeNotifier {
  AppSettings(this._store);

  final PreferencesStore _store;
  bool sound = true;
  bool music = true;
  bool vibration = true;

  static const _soundKey = 'settings.sound';
  static const _musicKey = 'settings.music';
  static const _vibrationKey = 'settings.vibration';

  final AudioPlayer _musicPlayer = AudioPlayer();
  final Map<Sfx, AudioPlayer> _sfx = {};

  void load() {
    sound = _store.getBool(_soundKey) ?? true;
    music = _store.getBool(_musicKey) ?? true;
    vibration = _store.getBool(_vibrationKey) ?? true;
  }

  Future<void> setSound(bool v) => _set(_soundKey, () => sound = v);
  Future<void> setMusic(bool v) async {
    await _set(_musicKey, () => music = v);
    await _applyMusic();
  }

  Future<void> setVibration(bool v) => _set(_vibrationKey, () => vibration = v);

  Future<void> _set(String key, VoidCallback apply) async {
    apply();
    await _store.setBool(key, _lastValue(key));
    notifyListeners();
  }

  bool _lastValue(String key) => switch (key) {
        _soundKey => sound,
        _musicKey => music,
        _ => vibration,
      };

  /// Starts the table music loop when enabled, stops it when disabled.
  Future<void> startMusic() async {
    try {
      await _musicPlayer.setReleaseMode(ReleaseMode.loop);
      await _musicPlayer.setVolume(0.35);
    } catch (_) {
      // Audio unavailable: the game continues silently.
    }
    await _applyMusic();
  }

  Future<void> _applyMusic() async {
    try {
      if (music) {
        await _musicPlayer.play(AssetSource('sounds/music.wav'));
      } else {
        await _musicPlayer.stop();
      }
    } catch (_) {
      // Audio can be unavailable on some devices; the game continues silently.
    }
  }

  Future<void> stopMusic() => _musicPlayer.stop();

  Future<void> play(Sfx effect) async {
    if (!sound) return;
    try {
      final player = _sfx.putIfAbsent(effect, () => AudioPlayer());
      await player.stop();
      await player.play(AssetSource('sounds/${effect.name}.wav'), volume: 0.7);
    } catch (_) {
      // A missing or busy audio device must never break the game.
    }
  }

  /// Short haptic tap, only when vibration is on.
  void haptic({bool strong = false}) {
    if (!vibration) return;
    if (strong) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  @override
  void dispose() {
    _musicPlayer.dispose();
    for (final p in _sfx.values) {
      p.dispose();
    }
    super.dispose();
  }
}
