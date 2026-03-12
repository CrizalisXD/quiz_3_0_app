// Centralised audio manager for BGM (background music) and SFX (sound effects).
// Uses audioplayers package.  Gracefully handles missing asset files.
//
// Usage:
//   AudioManager.instance.playBgm('home');        // assets/audio/bgm/home.mp3
//   AudioManager.instance.playSfx('correct');      // assets/audio/sfx/correct.mp3
//   AudioManager.instance.stopBgm();

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

class AudioManager {
  AudioManager._();
  static final AudioManager instance = AudioManager._();

  AudioPlayer? _bgmPlayer;
  bool _masterMuted = false;
  bool _bgmMuted = false;
  bool _sfxMuted = false;
  double _bgmVolume = 0.5;
  double _sfxVolume = 0.7;
  String? _currentBgmKey;
  String? _lastRequestedBgmKey;
  int _bgmRequestId = 0;
  final Set<String> _bgmMissingLogged = <String>{};
  final Set<String> _sfxMissingLogged = <String>{};
  int _lastUiTapMs = 0;

  // ------- BGM -------

  static const Map<String, String> _bgmAliases = <String, String>{
    Bgm.home: 'home',
    Bgm.quiz: 'japan',
    Bgm.results: 'home',
    Bgm.shop: 'home',
  };

  static const Map<String, String> _sfxAliases = <String, String>{
    Sfx.correct: 'The_sound_of_victory_in_the_game_level',
    Sfx.quizFinish: 'The_sound_of_victory_in_the_game_level',
    Sfx.starEarned: 'The_sound_of_victory_in_the_game_level',
    Sfx.levelUp: 'The_sound_of_victory_in_the_game_level',
    Sfx.achievementUnlocked: 'The_sound_of_victory_in_the_game_level',
    Sfx.purchaseSuccess: 'The_sound_of_victory_in_the_game_level',
    Sfx.wrong: 'lost_money_on_the_game_account',
    Sfx.timeout: 'lost_money_on_the_game_account',
    Sfx.buttonTap: 'soft_click_button',
  };

  /// Play a background music track by key.
  /// File expected at `assets/audio/bgm/<key>.mp3`.
  /// If the same key is already playing, does nothing.
  Future<void> playBgm(String key) async {
    final requestId = ++_bgmRequestId;
    _lastRequestedBgmKey = key;
    if (_masterMuted || _bgmMuted) return;
    if (_currentBgmKey == key && _bgmPlayer != null) return;

    await stopBgm();
    if (requestId != _bgmRequestId || _masterMuted || _bgmMuted) return;

    final fileKey = _bgmAliases[key] ?? key;
    try {
      final player = AudioPlayer();
      player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(_bgmVolume);
      await player.play(AssetSource('audio/bgm/$fileKey.mp3'));
      if (requestId != _bgmRequestId || _masterMuted || _bgmMuted) {
        await player.stop();
        await player.dispose();
        return;
      }
      _bgmPlayer = player;
      _currentBgmKey = key;
    } catch (e) {
      final msg = '$e';
      if (msg.contains('Unable to load asset')) {
        if (fileKey != Bgm.home) {
          try {
            final fallback = AudioPlayer();
            fallback.setReleaseMode(ReleaseMode.loop);
            await fallback.setVolume(_bgmVolume);
            await fallback.play(AssetSource('audio/bgm/home.mp3'));
            if (requestId != _bgmRequestId || _masterMuted || _bgmMuted) {
              await fallback.stop();
              await fallback.dispose();
              return;
            }
            _bgmPlayer = fallback;
            _currentBgmKey = key;
            if (_bgmMissingLogged.add(fileKey)) {
              debugPrint(
                  '[AudioManager] BGM alias missing: audio/bgm/$fileKey.mp3, fallback=home.mp3');
            }
            return;
          } catch (_) {}
        }
        if (_bgmMissingLogged.add(fileKey)) {
          debugPrint(
              '[AudioManager] BGM asset missing: audio/bgm/$fileKey.mp3');
        }
      } else {
        debugPrint('[AudioManager] BGM play error ($key): $e');
      }
    }
  }

  Future<void> stopBgm() async {
    try {
      await _bgmPlayer?.stop();
      await _bgmPlayer?.dispose();
    } catch (_) {}
    _bgmPlayer = null;
    _currentBgmKey = null;
  }

  Future<void> pauseBgm() async {
    try {
      await _bgmPlayer?.pause();
    } catch (_) {}
  }

  Future<void> resumeBgm() async {
    if (_masterMuted || _bgmMuted) return;
    try {
      await _bgmPlayer?.resume();
    } catch (_) {}
  }

  // ------- SFX -------

  /// Play a one-shot sound effect.
  /// File expected at `assets/audio/sfx/<key>.mp3`.
  Future<void> playSfx(String key) async {
    if (_masterMuted || _sfxMuted) return;
    final fileKey = _sfxAliases[key] ?? key;
    try {
      final player = AudioPlayer();
      await player.setVolume(_sfxVolume);
      await player.play(AssetSource('audio/sfx/$fileKey.mp3'));
      // Auto-dispose after playback
      player.onPlayerComplete.listen((_) => player.dispose());
    } catch (e) {
      final msg = '$e';
      if (msg.contains('Unable to load asset')) {
        if (_sfxMissingLogged.add(fileKey)) {
          debugPrint(
              '[AudioManager] SFX asset missing: audio/sfx/$fileKey.mp3');
        }
      } else {
        debugPrint('[AudioManager] SFX play error ($key): $e');
      }
    }
  }

  // ------- Controls -------

  bool get isMuted => _masterMuted;
  bool get isBgmMuted => _bgmMuted;
  bool get isSfxMuted => _sfxMuted;
  double get bgmVolume => _bgmVolume;
  double get sfxVolume => _sfxVolume;

  void setMuted(bool value) {
    if (_masterMuted == value) return;
    _masterMuted = value;
    if (_masterMuted) {
      _bgmRequestId++;
      stopBgm();
    } else if (_lastRequestedBgmKey != null &&
        !_bgmMuted &&
        _bgmPlayer == null) {
      playBgm(_lastRequestedBgmKey!);
    }
  }

  void setBgmMuted(bool value) {
    if (_bgmMuted == value) return;
    _bgmMuted = value;
    if (_bgmMuted) {
      _bgmRequestId++;
      stopBgm();
    } else if (!_masterMuted &&
        _lastRequestedBgmKey != null &&
        _bgmPlayer == null) {
      playBgm(_lastRequestedBgmKey!);
    }
  }

  void setSfxMuted(bool value) => _sfxMuted = value;

  Future<void> setBgmVolume(double v) async {
    _bgmVolume = v.clamp(0.0, 1.0);
    await _bgmPlayer?.setVolume(_bgmVolume);
  }

  void setSfxVolume(double v) => _sfxVolume = v.clamp(0.0, 1.0);

  /// Global UI click sound. Debounced to avoid audio spam during rapid taps.
  void playUiTap() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastUiTapMs < 70) return;
    _lastUiTapMs = now;
    playSfx(Sfx.buttonTap);
  }

  /// Convenience: mute/unmute all audio
  void toggleMute() => setMuted(!_masterMuted);

  /// Dispose everything (call on app exit if needed)
  Future<void> dispose() async {
    await stopBgm();
  }
}

/// Common SFX key constants for type safety.
class Sfx {
  Sfx._();
  static const correct = 'correct';
  static const wrong = 'wrong';
  static const timeout = 'timeout';
  static const starEarned = 'star_earned';
  static const levelUp = 'level_up';
  static const buttonTap = 'button_tap';
  static const quizFinish = 'quiz_finish';
  static const achievementUnlocked = 'achievement_unlocked';
  static const purchaseSuccess = 'purchase_success';
}

/// Common BGM key constants.
class Bgm {
  Bgm._();
  static const home = 'home';
  static const quiz = 'quiz';
  static const results = 'results';
  static const shop = 'shop';
}
