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
  bool _muted = false;
  bool _sfxMuted = false;
  double _bgmVolume = 0.5;
  double _sfxVolume = 0.7;
  String? _currentBgmKey;

  // ------- BGM -------

  /// Play a background music track by key.
  /// File expected at `assets/audio/bgm/<key>.mp3`.
  /// If the same key is already playing, does nothing.
  Future<void> playBgm(String key) async {
    if (_muted) return;
    if (_currentBgmKey == key && _bgmPlayer != null) return;

    await stopBgm();

    try {
      final player = AudioPlayer();
      player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(_bgmVolume);
      await player.play(AssetSource('audio/bgm/$key.mp3'));
      _bgmPlayer = player;
      _currentBgmKey = key;
    } catch (e) {
      debugPrint('[AudioManager] BGM play error ($key): $e');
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
    if (_muted) return;
    try {
      await _bgmPlayer?.resume();
    } catch (_) {}
  }

  // ------- SFX -------

  /// Play a one-shot sound effect.
  /// File expected at `assets/audio/sfx/<key>.mp3`.
  Future<void> playSfx(String key) async {
    if (_sfxMuted || _muted) return;
    try {
      final player = AudioPlayer();
      await player.setVolume(_sfxVolume);
      await player.play(AssetSource('audio/sfx/$key.mp3'));
      // Auto-dispose after playback
      player.onPlayerComplete.listen((_) => player.dispose());
    } catch (e) {
      debugPrint('[AudioManager] SFX play error ($key): $e');
    }
  }

  // ------- Controls -------

  bool get isMuted => _muted;
  bool get isSfxMuted => _sfxMuted;
  double get bgmVolume => _bgmVolume;
  double get sfxVolume => _sfxVolume;

  void setMuted(bool value) {
    _muted = value;
    if (_muted) {
      stopBgm();
    }
  }

  void setSfxMuted(bool value) => _sfxMuted = value;

  Future<void> setBgmVolume(double v) async {
    _bgmVolume = v.clamp(0.0, 1.0);
    await _bgmPlayer?.setVolume(_bgmVolume);
  }

  void setSfxVolume(double v) => _sfxVolume = v.clamp(0.0, 1.0);

  /// Convenience: mute/unmute all audio
  void toggleMute() => setMuted(!_muted);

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
  static const quizStart = 'quiz_start';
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
