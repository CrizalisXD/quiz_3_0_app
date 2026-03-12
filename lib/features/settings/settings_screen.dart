import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/audio/audio_manager.dart';
import 'package:quiz_3_0_app/core/iap/iap_manager.dart';
import 'package:quiz_3_0_app/core/widgets/kumo_app_bar.dart';

final ValueNotifier<Locale> appLocaleNotifier =
    ValueNotifier<Locale>(const Locale('ru'));

Locale _localeFromCode(String code) =>
    code.toLowerCase() == 'ru' ? const Locale('ru') : const Locale('en');

void setGlobalLocaleCode(String code) {
  appLocaleNotifier.value = _localeFromCode(code);
}

Future<void> bootstrapAppSettings() async {
  final prefs = await SharedPreferences.getInstance();
  final store = SettingsStore(prefs);
  final settings = await store.load();
  final applier = RealSettingsApplier();
  applier.applyLanguage(language: settings.language);
  applier.applySfx(enabled: settings.sfxEnabled, volume: settings.sfxVolume);
  applier.applyMusic(
      enabled: settings.musicEnabled, volume: settings.musicVolume);
}

class AppSettings {
  final String language; // ru|en
  final bool sfxEnabled;
  final double sfxVolume; // 0..1
  final bool musicEnabled;
  final double musicVolume; // 0..1

  const AppSettings({
    required this.language,
    required this.sfxEnabled,
    required this.sfxVolume,
    required this.musicEnabled,
    required this.musicVolume,
  });

  AppSettings copyWith({
    String? language,
    bool? sfxEnabled,
    double? sfxVolume,
    bool? musicEnabled,
    double? musicVolume,
  }) {
    return AppSettings(
      language: language ?? this.language,
      sfxEnabled: sfxEnabled ?? this.sfxEnabled,
      sfxVolume: sfxVolume ?? this.sfxVolume,
      musicEnabled: musicEnabled ?? this.musicEnabled,
      musicVolume: musicVolume ?? this.musicVolume,
    );
  }

  static AppSettings defaults({required String initialLanguage}) {
    return AppSettings(
      language: initialLanguage,
      sfxEnabled: true,
      sfxVolume: 0.8,
      musicEnabled: true,
      musicVolume: 0.6,
    );
  }
}

class SettingsStore {
  static const kLanguage = 'settings.language';
  static const kSfxEnabled = 'settings.sfxEnabled';
  static const kSfxVolume = 'settings.sfxVolume';
  static const kMusicEnabled = 'settings.musicEnabled';
  static const kMusicVolume = 'settings.musicVolume';

  static const _kBgmEnabledLegacy = 'settings.bgmEnabled';
  static const _kBgmVolumeLegacy = 'settings.bgmVolume';

  final SharedPreferences prefs;
  SettingsStore(this.prefs);

  Future<AppSettings> load() async {
    final hasAny = prefs.containsKey(kLanguage) ||
        prefs.containsKey(kSfxEnabled) ||
        prefs.containsKey(kSfxVolume) ||
        prefs.containsKey(kMusicEnabled) ||
        prefs.containsKey(kMusicVolume) ||
        prefs.containsKey(_kBgmEnabledLegacy) ||
        prefs.containsKey(_kBgmVolumeLegacy);

    final initialLanguage = _autoLanguage();
    if (!hasAny) {
      final defaults = AppSettings.defaults(initialLanguage: initialLanguage);
      await save(defaults);
      return defaults;
    }

    return AppSettings(
      language: prefs.getString(kLanguage) ?? initialLanguage,
      sfxEnabled: prefs.getBool(kSfxEnabled) ?? true,
      sfxVolume: (prefs.getDouble(kSfxVolume) ?? 0.8).clamp(0.0, 1.0),
      musicEnabled: prefs.getBool(kMusicEnabled) ??
          prefs.getBool(_kBgmEnabledLegacy) ??
          true,
      musicVolume: (prefs.getDouble(kMusicVolume) ??
              prefs.getDouble(_kBgmVolumeLegacy) ??
              0.6)
          .clamp(0.0, 1.0),
    );
  }

  Future<void> save(AppSettings s) async {
    await prefs.setString(kLanguage, s.language);
    await prefs.setBool(kSfxEnabled, s.sfxEnabled);
    await prefs.setDouble(kSfxVolume, s.sfxVolume);
    await prefs.setBool(kMusicEnabled, s.musicEnabled);
    await prefs.setDouble(kMusicVolume, s.musicVolume);
  }

  String _autoLanguage() {
    final locale = PlatformDispatcher.instance.locale;
    return locale.languageCode.toLowerCase() == 'ru' ? 'ru' : 'en';
  }
}

abstract class SettingsApplier {
  void applySfx({required bool enabled, required double volume});
  void applyMusic({required bool enabled, required double volume});
  void applyLanguage({required String language});
}

class RealSettingsApplier implements SettingsApplier {
  @override
  void applyLanguage({required String language}) {
    setGlobalLocaleCode(language);
  }

  @override
  void applyMusic({required bool enabled, required double volume}) {
    final am = AudioManager.instance;
    am.setBgmMuted(!enabled);
    am.setBgmVolume(volume);
  }

  @override
  void applySfx({required bool enabled, required double volume}) {
    final am = AudioManager.instance;
    am.setSfxMuted(!enabled);
    am.setSfxVolume(volume);
  }
}

class SettingsController extends StateNotifier<AsyncValue<AppSettings>> {
  final SettingsApplier applier;
  SettingsStore? _store;

  SettingsController({required this.applier})
      : super(const AsyncValue.loading()) {
    _init();
  }

  Future<void> _init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _store = SettingsStore(prefs);
      final s = await _store!.load();
      if (!mounted) return;
      state = AsyncValue.data(s);
      applier.applyLanguage(language: s.language);
      applier.applySfx(enabled: s.sfxEnabled, volume: s.sfxVolume);
      applier.applyMusic(enabled: s.musicEnabled, volume: s.musicVolume);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> _set(AppSettings next) async {
    if (!mounted || _store == null) return;
    state = AsyncValue.data(next);
    await _store!.save(next);
    if (!mounted) return;
    applier.applyLanguage(language: next.language);
    applier.applySfx(enabled: next.sfxEnabled, volume: next.sfxVolume);
    applier.applyMusic(enabled: next.musicEnabled, volume: next.musicVolume);
  }

  Future<void> setLanguage(String lang) async {
    final s = state.valueOrNull;
    if (s == null || (lang != 'ru' && lang != 'en')) return;
    await _set(s.copyWith(language: lang));
  }

  Future<void> setSfxEnabled(bool v) async {
    final s = state.valueOrNull;
    if (s == null) return;
    await _set(s.copyWith(sfxEnabled: v));
  }

  Future<void> setSfxVolume(double v) async {
    final s = state.valueOrNull;
    if (s == null) return;
    await _set(s.copyWith(sfxVolume: v.clamp(0.0, 1.0)));
  }

  Future<void> setMusicEnabled(bool v) async {
    final s = state.valueOrNull;
    if (s == null) return;
    await _set(s.copyWith(musicEnabled: v));
  }

  Future<void> setMusicVolume(double v) async {
    final s = state.valueOrNull;
    if (s == null) return;
    await _set(s.copyWith(musicVolume: v.clamp(0.0, 1.0)));
  }
}

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AsyncValue<AppSettings>>((ref) {
  return SettingsController(applier: RealSettingsApplier());
});

abstract class AuthFacade {
  bool get isGuest;
  String? get accountLabel;
  Future<void> signOut();
  Future<void> linkWithApple();
  Future<void> linkWithGoogle();
}

final authFacadeProvider = Provider<AuthFacade>((ref) => _NoopAuthFacade());

class _NoopAuthFacade implements AuthFacade {
  @override
  String? get accountLabel => null;

  @override
  bool get isGuest => true;

  @override
  Future<void> linkWithApple() async {}

  @override
  Future<void> linkWithGoogle() async {}

  @override
  Future<void> signOut() async {}
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const routeName = '/settings';
  static const String _kSessionJson = 'localStorage.session';
  static const String _kJustSignedOut = 'localStorage.justSignedOut';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AudioManager.instance.playBgm(Bgm.home);

    final appState = ref.watch(appStateProvider);
    if (appState == AppState.quizActive || appState == AppState.results) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      return const Scaffold(body: SizedBox.shrink());
    }

    final settingsAsync = ref.watch(settingsControllerProvider);
    final auth = ref.watch(authFacadeProvider);
    final lang = settingsAsync.valueOrNull?.language ?? 'ru';

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      extendBodyBehindAppBar: true,
      appBar: KumoAppBar(
        title: _t(lang, 'settings_title'),
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/bg/home/home.png',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          Positioned.fill(
            child: Container(
                color: const Color(0xFF111522).withValues(alpha: 0.58)),
          ),
          settingsAsync.when(
            data: (s) {
              final topInset =
                  MediaQuery.of(context).padding.top + kToolbarHeight + 12;
              return ListView(
                padding: EdgeInsets.fromLTRB(16, topInset, 16, 24),
                children: [
                  _sectionTitle(context, _t(lang, 'sound')),
                  _soundItem(
                    context,
                    title: _t(lang, 'sfx'),
                    subtitle: _t(lang, 'sfx_hint'),
                    enabled: s.sfxEnabled,
                    volume: s.sfxVolume,
                    onEnabledChanged: ref
                        .read(settingsControllerProvider.notifier)
                        .setSfxEnabled,
                    onVolumeChanged: ref
                        .read(settingsControllerProvider.notifier)
                        .setSfxVolume,
                  ),
                  const SizedBox(height: 10),
                  _soundItem(
                    context,
                    title: _t(lang, 'music'),
                    subtitle: _t(lang, 'music_hint'),
                    enabled: s.musicEnabled,
                    volume: s.musicVolume,
                    onEnabledChanged: ref
                        .read(settingsControllerProvider.notifier)
                        .setMusicEnabled,
                    onVolumeChanged: ref
                        .read(settingsControllerProvider.notifier)
                        .setMusicVolume,
                  ),
                  const SizedBox(height: 16),
                  _sectionTitle(context, _t(lang, 'language')),
                  _languageCard(context, ref, s, lang),
                  const SizedBox(height: 16),
                  _sectionTitle(context, _t(lang, 'account')),
                  _accountCard(context, auth, lang),
                  const SizedBox(height: 16),
                  _sectionTitle(context, _t(lang, 'system')),
                  _systemCard(context, lang),
                ],
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '${_t(lang, 'settings_error')}: $e',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w900,
            ),
      ),
    );
  }

  Widget _soundItem(
    BuildContext context, {
    required String title,
    required String subtitle,
    required bool enabled,
    required double volume,
    required ValueChanged<bool> onEnabledChanged,
    required ValueChanged<double> onVolumeChanged,
  }) {
    return Card(
      color: const Color(0xFF0F1320),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: const TextStyle(
                              color: Colors.white54,
                              fontWeight: FontWeight.w600,
                              fontSize: 12)),
                    ],
                  ),
                ),
                Switch(value: enabled, onChanged: onEnabledChanged),
              ],
            ),
            Opacity(
              opacity: enabled ? 1 : 0.4,
              child: Slider(
                value: volume,
                onChanged: enabled ? onVolumeChanged : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _languageCard(
      BuildContext context, WidgetRef ref, AppSettings s, String lang) {
    final ctrl = ref.read(settingsControllerProvider.notifier);
    return Card(
      color: const Color(0xFF0F1320),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ChoiceChip(
              label: Text(_t(lang, 'ru')),
              selected: s.language == 'ru',
              onSelected: (_) => ctrl.setLanguage('ru'),
            ),
            ChoiceChip(
              label: Text(_t(lang, 'en')),
              selected: s.language == 'en',
              onSelected: (_) => ctrl.setLanguage('en'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountCard(BuildContext context, AuthFacade auth, String lang) {
    return Card(
      color: const Color(0xFF0F1320),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                auth.isGuest
                    ? _t(lang, 'guest')
                    : (auth.accountLabel ?? _t(lang, 'account')),
                style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            if (auth.isGuest) ...[
              ElevatedButton(
                onPressed: () => auth.linkWithApple(),
                child: Text(_t(lang, 'link_apple')),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () => auth.linkWithGoogle(),
                child: Text(_t(lang, 'link_google')),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton(
              onPressed: () async {
                final ok = await _confirm(
                  context,
                  auth.isGuest
                      ? _t(lang, 'sign_out_guest_confirm')
                      : _t(lang, 'sign_out_confirm'),
                  lang,
                );
                if (!ok) return;

                final prefs = await SharedPreferences.getInstance();
                await prefs.remove(_kSessionJson);
                await prefs.setBool(_kJustSignedOut, true);
                await auth.signOut();

                if (context.mounted) {
                  Navigator.of(context).pushNamedAndRemoveUntil(
                    '/login',
                    (r) => false,
                    arguments: const {'skipAutoLogin': true},
                  );
                }
              },
              child: Text(_t(lang, 'sign_out')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _systemCard(BuildContext context, String lang) {
    return Card(
      color: const Color(0xFF0F1320),
      child: Column(
        children: [
          ListTile(
            title: Text(_t(lang, 'app_version'),
                style: const TextStyle(color: Colors.white)),
            subtitle:
                const Text('v1.0.0', style: TextStyle(color: Colors.white70)),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.restore, color: Colors.white70),
            title: Text(_t(lang, 'restore_purchases'),
                style: const TextStyle(color: Colors.white)),
            onTap: () async {
              try {
                await IapManager.instance.restorePurchases();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_t(lang, 'restore_success'))),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('${_t(lang, 'restore_fail')}: $e')),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm(BuildContext context, String text, String lang) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(_t(lang, 'confirm')),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_t(lang, 'cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_t(lang, 'ok')),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  String _t(String lang, String key) {
    return _l10n[lang]?[key] ?? _l10n['ru']![key] ?? key;
  }
}

const Map<String, Map<String, String>> _l10n = {
  'ru': {
    'settings_title': 'Настройки',
    'sound': 'Звук',
    'sfx': 'Эффекты',
    'sfx_hint': 'Клики, ответы, уведомления',
    'music': 'Музыка',
    'music_hint': 'Фоновая музыка экранов',
    'language': 'Язык',
    'ru': 'Русский',
    'en': 'English',
    'account': 'Аккаунт',
    'guest': 'Гость',
    'link_apple': 'Привязать Apple',
    'link_google': 'Привязать Google',
    'sign_out': 'Выйти',
    'system': 'Система',
    'app_version': 'Версия приложения',
    'restore_purchases': 'Восстановить покупки',
    'restore_success': 'Покупки восстановлены',
    'restore_fail': 'Не удалось восстановить покупки',
    'confirm': 'Подтверждение',
    'cancel': 'Отмена',
    'ok': 'ОК',
    'sign_out_guest_confirm': 'Выйти из гостевого режима?',
    'sign_out_confirm': 'Выйти из аккаунта?',
    'settings_error': 'Ошибка загрузки настроек',
  },
  'en': {
    'settings_title': 'Settings',
    'sound': 'Sound',
    'sfx': 'Effects',
    'sfx_hint': 'Clicks, answers, notifications',
    'music': 'Music',
    'music_hint': 'Background music on screens',
    'language': 'Language',
    'ru': 'Russian',
    'en': 'English',
    'account': 'Account',
    'guest': 'Guest',
    'link_apple': 'Link Apple',
    'link_google': 'Link Google',
    'sign_out': 'Sign out',
    'system': 'System',
    'app_version': 'App version',
    'restore_purchases': 'Restore purchases',
    'restore_success': 'Purchases restored',
    'restore_fail': 'Failed to restore purchases',
    'confirm': 'Confirm',
    'cancel': 'Cancel',
    'ok': 'OK',
    'sign_out_guest_confirm': 'Sign out of guest mode?',
    'sign_out_confirm': 'Sign out of account?',
    'settings_error': 'Failed to load settings',
  },
};
