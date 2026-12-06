import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;

import 'storage.dart';

/// Every sound effect in the game. Files live in assets/sounds and are original audio made for this game
/// (see tools/audio/synth_audio.py).
enum Sfx {
  deal('card_deal', 0.7, 3),
  flip('card_flip', 0.75, 2),
  blind('chip_blind', 0.65, 3),
  chaal('chip_chaal', 0.7, 3),
  raise('chip_raise', 0.8, 2),
  chipsStack('chips_stack', 0.6, 2),
  allIn('all_in', 0.85, 1),
  potCollect('pot_collect', 0.8, 1),
  pack('pack', 0.6, 2),
  show('show', 0.8, 1),
  sideShowRequest('side_show_request', 0.5, 1),
  sideShowAccept('side_show_accept', 0.5, 1),
  sideShowReject('side_show_reject', 0.5, 1),
  win('win', 0.8, 1),
  lose('lose', 0.5, 1),
  tap('tap', 0.5, 3),
  gameStart('game_start', 0.7, 1),
  turn('turn', 0.55, 1);

  const Sfx(this.file, this.gain, this.voices);

  /// File name without extension.
  final String file;

  /// Relative loudness, so chips, cards and chimes sit well together.
  final double gain;

  /// How many copies may play at once (cards are dealt in quick succession).
  final int voices;
}

/// Sound, music and vibration settings, and the audio players that obey them. Settings are stored on the
/// device and restored at start-up. Music pauses when the app goes to the background.
class AppSettings extends ChangeNotifier {
  AppSettings(this._store);

  final PreferencesStore _store;
  bool sound = true;
  bool music = true;
  bool vibration = true;
  double musicVolume = defaultMusicVolume;
  double sfxVolume = defaultSfxVolume;

  /// Music sits well under the effects by default.
  static const double defaultMusicVolume = 0.35;
  static const double defaultSfxVolume = 0.9;

  static const _soundKey = 'settings.sound';
  static const _musicKey = 'settings.music';
  static const _vibrationKey = 'settings.vibration';
  static const _musicVolumeKey = 'settings.musicVolume';
  static const _sfxVolumeKey = 'settings.sfxVolume';

  /// Minimum gap between two plays of the same effect, so rapid events never stack into noise.
  static const Duration _minGap = Duration(milliseconds: 45);

  AudioPlayer? _musicPlayer;
  bool _musicStarted = false;
  bool _appInBackground = false;
  final Map<Sfx, AudioPool> _pools = {};
  final Map<Sfx, Future<AudioPool?>> _loading = {};
  final Map<Sfx, DateTime> _lastPlayed = {};
  bool _disposed = false;

  void load() {
    sound = _store.getBool(_soundKey) ?? true;
    music = _store.getBool(_musicKey) ?? true;
    vibration = _store.getBool(_vibrationKey) ?? true;
    musicVolume = (_store.getDouble(_musicVolumeKey) ?? defaultMusicVolume).clamp(0.0, 1.0);
    sfxVolume = (_store.getDouble(_sfxVolumeKey) ?? defaultSfxVolume).clamp(0.0, 1.0);
  }

  Future<void> setSound(bool v) async {
    sound = v;
    await _store.setBool(_soundKey, v);
    notifyListeners();
  }

  Future<void> setMusic(bool v) async {
    music = v;
    await _store.setBool(_musicKey, v);
    notifyListeners();
    await _applyMusic();
  }

  Future<void> setVibration(bool v) async {
    vibration = v;
    await _store.setBool(_vibrationKey, v);
    notifyListeners();
  }

  Future<void> setMusicVolume(double v) async {
    musicVolume = v.clamp(0.0, 1.0);
    notifyListeners();
    await _store.setDouble(_musicVolumeKey, musicVolume);
    try {
      await _musicPlayer?.setVolume(musicVolume);
    } catch (_) {}
  }

  Future<void> setSfxVolume(double v) async {
    sfxVolume = v.clamp(0.0, 1.0);
    notifyListeners();
    await _store.setDouble(_sfxVolumeKey, sfxVolume);
  }

  // ---------- music ----------

  /// Starts the looping table music if Music is on. Safe to call more than once.
  Future<void> startMusic() async {
    _musicStarted = true;
    await _applyMusic();
  }

  /// Whether the music loop should be audible now: Music on, started, volume above zero and the app in front.
  bool get musicShouldPlay => music && _musicStarted && !_appInBackground && musicVolume > 0;

  /// Tests only: mark the music as started without touching the audio device.
  @visibleForTesting
  void debugMarkMusicStarted() => _musicStarted = true;

  Future<void> _applyMusic() async {
    if (_disposed) return;
    try {
      final shouldPlay = musicShouldPlay;
      if (shouldPlay) {
        final player = _musicPlayer ??= AudioPlayer(playerId: 'tp-music');
        await player.setReleaseMode(ReleaseMode.loop);
        await player.setVolume(musicVolume);
        if (player.state != PlayerState.playing) {
          if (player.source == null) {
            await player.play(AssetSource('sounds/music.ogg'), volume: musicVolume);
          } else {
            await player.resume();
          }
        }
      } else {
        await _musicPlayer?.pause();
      }
    } catch (_) {
      // Audio can be unavailable (no device, tests). The game continues silently.
    }
  }

  /// Pauses music in the background and resumes it, following the user's settings, when the app returns.
  Future<void> onLifecycle(AppLifecycleState state) async {
    final background =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (background == _appInBackground) return;
    _appInBackground = background;
    await _applyMusic();
  }

  bool get isMusicPlaying => _musicPlayer?.state == PlayerState.playing;

  // ---------- sound effects ----------

  /// Loads the frequently used effects so the first play has no delay.
  Future<void> preload() async {
    for (final s in const [Sfx.deal, Sfx.flip, Sfx.blind, Sfx.chaal, Sfx.raise, Sfx.tap, Sfx.turn, Sfx.pack]) {
      await _pool(s);
    }
  }

  Future<AudioPool?> _pool(Sfx effect) {
    final ready = _pools[effect];
    if (ready != null) return Future.value(ready);
    return _loading.putIfAbsent(effect, () async {
      try {
        final pool = await AudioPool.createFromAsset(path: 'sounds/${effect.file}.wav', maxPlayers: effect.voices);
        if (_disposed) {
          await pool.dispose();
          return null;
        }
        _pools[effect] = pool;
        return pool;
      } catch (_) {
        return null;
      }
    });
  }

  /// Plays an effect at the user's effects volume. Repeats inside a few milliseconds are ignored.
  Future<void> play(Sfx effect) async {
    if (!sound || sfxVolume <= 0 || _disposed || _appInBackground) return;
    final now = DateTime.now();
    final last = _lastPlayed[effect];
    if (last != null && now.difference(last) < _minGap) return;
    _lastPlayed[effect] = now;
    try {
      final pool = await _pool(effect);
      await pool?.start(volume: (effect.gain * sfxVolume).clamp(0.0, 1.0));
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

  Future<void> stopMusic() async {
    _musicStarted = false;
    try {
      await _musicPlayer?.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    final player = _musicPlayer;
    _musicPlayer = null;
    if (player != null) unawaited(player.dispose().catchError((_) {}));
    for (final pool in _pools.values) {
      unawaited(pool.dispose().catchError((_) {}));
    }
    _pools.clear();
    super.dispose();
  }
}
