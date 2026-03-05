import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/audio/audio_manager.dart';
import 'package:quiz_3_0_app/core/iap/iap_manager.dart';
import 'package:quiz_3_0_app/core/widgets/kumo_app_bar.dart';

/// -----------------------------
/// Settings contract (Data contracts.md)
/// -----------------------------
class AppSettings {
  final String language; // "ru" | "en"
  final bool sfxEnabled;
  final double sfxVolume; // 0..1
  final bool musicEnabled; // BGM
  final double musicVolume; // 0..1
  final bool vibrationEnabled;

  const AppSettings({
    required this.language,
    required this.sfxEnabled,
    required this.sfxVolume,
    required this.musicEnabled,
    required this.musicVolume,
    required this.vibrationEnabled,
  });

  AppSettings copyWith({
    String? language,
    bool? sfxEnabled,
    double? sfxVolume,
    bool? musicEnabled,
    double? musicVolume,
    bool? vibrationEnabled,
  }) {
    return AppSettings(
      language: language ?? this.language,
      sfxEnabled: sfxEnabled ?? this.sfxEnabled,
      sfxVolume: sfxVolume ?? this.sfxVolume,
      musicEnabled: musicEnabled ?? this.musicEnabled,
      musicVolume: musicVolume ?? this.musicVolume,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
    );
  }

  static AppSettings defaults({required String initialLanguage}) {
    return AppSettings(
      language: initialLanguage,
      sfxEnabled: true,
      sfxVolume: 0.8,
      musicEnabled: true,
      musicVolume: 0.6,
      vibrationEnabled: true,
    );
  }
}

/// -----------------------------
/// Local storage (LocalOnly)
/// -----------------------------
class SettingsStore {
  static const _kLanguage = 'settings.language';
  static const _kSfxEnabled = 'settings.sfxEnabled';
  static const _kSfxVolume = 'settings.sfxVolume';
  static const _kMusicEnabled = 'settings.musicEnabled';
  static const _kMusicVolume = 'settings.musicVolume';
  static const _kVibrationEnabled = 'settings.vibrationEnabled';

  // Backward-compat keys (если ранее называли bgm*)
  static const _kBgmEnabledLegacy = 'settings.bgmEnabled';
  static const _kBgmVolumeLegacy = 'settings.bgmVolume';

  final SharedPreferences prefs;
  SettingsStore(this.prefs);

  Future<AppSettings> load() async {
    final hasAny = prefs.containsKey(_kLanguage) ||
        prefs.containsKey(_kSfxEnabled) ||
        prefs.containsKey(_kSfxVolume) ||
        prefs.containsKey(_kMusicEnabled) ||
        prefs.containsKey(_kMusicVolume) ||
        prefs.containsKey(_kVibrationEnabled) ||
        prefs.containsKey(_kBgmEnabledLegacy) ||
        prefs.containsKey(_kBgmVolumeLegacy);

    final initialLanguage = _autoLanguage();

    if (!hasAny) {
      final defaults = AppSettings.defaults(initialLanguage: initialLanguage);
      await save(defaults);
      return defaults;
    }

    final language = prefs.getString(_kLanguage) ?? initialLanguage;

    final sfxEnabled = prefs.getBool(_kSfxEnabled) ?? true;
    final sfxVolume = (prefs.getDouble(_kSfxVolume) ?? 0.8).clamp(0.0, 1.0);

    // music* — canonical, bgm* — legacy fallback
    final musicEnabled = prefs.getBool(_kMusicEnabled) ??
        prefs.getBool(_kBgmEnabledLegacy) ??
        true;
    final musicVolume = (prefs.getDouble(_kMusicVolume) ??
            prefs.getDouble(_kBgmVolumeLegacy) ??
            0.6)
        .clamp(0.0, 1.0);

    final vibrationEnabled = prefs.getBool(_kVibrationEnabled) ?? true;

    return AppSettings(
      language: language,
      sfxEnabled: sfxEnabled,
      sfxVolume: sfxVolume,
      musicEnabled: musicEnabled,
      musicVolume: musicVolume,
      vibrationEnabled: vibrationEnabled,
    );
  }

  Future<void> save(AppSettings s) async {
    await prefs.setString(_kLanguage, s.language);
    await prefs.setBool(_kSfxEnabled, s.sfxEnabled);
    await prefs.setDouble(_kSfxVolume, s.sfxVolume);
    await prefs.setBool(_kMusicEnabled, s.musicEnabled);
    await prefs.setDouble(_kMusicVolume, s.musicVolume);
    await prefs.setBool(_kVibrationEnabled, s.vibrationEnabled);
  }

  String _autoLanguage() {
    // Setting screen.md + Data contracts.md:
    // если systemLocale == ru-* -> ru, иначе en
    final locale = PlatformDispatcher.instance.locale;
    final lang = locale.languageCode.toLowerCase();
    return lang == 'ru' ? 'ru' : 'en';
    // Примечание: en — дефолт для всех прочих локалей.
  }
}

/// -----------------------------
/// Apply hooks (реальное применение)
/// -----------------------------
/// В проекте у вас уже есть аудио-система (по коду в переписке видно BGM/SFX ключи).
/// Здесь оставлены хуки: подключите к вашему AudioService/AudioController.
abstract class SettingsApplier {
  void applySfx({required bool enabled, required double volume});
  void applyMusic({required bool enabled, required double volume});
  void applyVibration({required bool enabled});
  void applyLanguage({required String language});
}

class NoopSettingsApplier implements SettingsApplier {
  @override
  void applyLanguage({required String language}) {}

  @override
  void applyMusic({required bool enabled, required double volume}) {}

  @override
  void applySfx({required bool enabled, required double volume}) {}

  @override
  void applyVibration({required bool enabled}) {}
}

// FIX #6/#8: Real applier that connects to AudioManager
class RealSettingsApplier implements SettingsApplier {
  @override
  void applyLanguage({required String language}) {
    // TODO: wire to localization system when implemented
  }

  @override
  void applyMusic({required bool enabled, required double volume}) {
    final am = AudioManager.instance;
    am.setMuted(!enabled);
    am.setBgmVolume(volume);
  }

  @override
  void applySfx({required bool enabled, required double volume}) {
    final am = AudioManager.instance;
    am.setSfxMuted(!enabled);
    am.setSfxVolume(volume);
  }

  @override
  void applyVibration({required bool enabled}) {
    // TODO: wire to HapticFeedback service
  }
}

/// -----------------------------
/// Controller (Riverpod)
/// -----------------------------
final settingsStoreProvider = FutureProvider<SettingsStore>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  return SettingsStore(prefs);
});

final settingsApplierProvider = Provider<SettingsApplier>((ref) {
  return RealSettingsApplier();
});

class SettingsController extends StateNotifier<AsyncValue<AppSettings>> {
  final SettingsStore store;
  final SettingsApplier applier;

  SettingsController({required this.store, required this.applier})
      : super(const AsyncValue.loading()) {
    _init();
  }

  Future<void> _init() async {
    try {
      final s = await store.load();
      if (!mounted) return;
      state = AsyncValue.data(s);
      if (!mounted) return;

      // Мгновенно применяем при загрузке (чтобы соответствовало "применяется без перезапуска")
      applier.applyLanguage(language: s.language);
      applier.applySfx(enabled: s.sfxEnabled, volume: s.sfxVolume);
      applier.applyMusic(enabled: s.musicEnabled, volume: s.musicVolume);
      applier.applyVibration(enabled: s.vibrationEnabled);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> _set(AppSettings next) async {
    if (!mounted) return;
    state = AsyncValue.data(next);
    await store.save(next);
    if (!mounted) return;

    // Применение мгновенно (Setting screen.md)
    applier.applyLanguage(language: next.language);
    applier.applySfx(enabled: next.sfxEnabled, volume: next.sfxVolume);
    applier.applyMusic(enabled: next.musicEnabled, volume: next.musicVolume);
    applier.applyVibration(enabled: next.vibrationEnabled);
  }

  Future<void> setLanguage(String lang) async {
    final s = state.valueOrNull;
    if (s == null) return;
    if (lang != 'ru' && lang != 'en') return;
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

  Future<void> setVibrationEnabled(bool v) async {
    final s = state.valueOrNull;
    if (s == null) return;
    await _set(s.copyWith(vibrationEnabled: v));
  }
}

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AsyncValue<AppSettings>>((ref) {
  final storeAsync = ref.watch(settingsStoreProvider);
  final applier = ref.watch(settingsApplierProvider);

  // В Riverpod нельзя напрямую await внутри provider без AsyncValue,
  // поэтому строим контроллер только когда store готов.
  return storeAsync.when(
    data: (store) => SettingsController(store: store, applier: applier),
    loading: () => SettingsController(
      store: SettingsStore(ThrowingSharedPreferences()),
      applier: applier,
    ),
    error: (e, st) => SettingsController(
      store: SettingsStore(ThrowingSharedPreferences()),
      applier: applier,
    ),
  );
});

/// Вспомогательный prefs-объект, который падает,
/// если контроллер создан раньше, чем реальный prefs.
/// Это упрощает код провайдера без лишних фабрик.
class ThrowingSharedPreferences implements SharedPreferences {
  Never _no() => throw StateError('SharedPreferences not ready');

  @override
  bool containsKey(String key) => _no();
  @override
  Object? get(String key) => _no();
  @override
  bool? getBool(String key) => _no();
  @override
  double? getDouble(String key) => _no();
  @override
  int? getInt(String key) => _no();
  @override
  Set<String> getKeys() => _no();
  @override
  String? getString(String key) => _no();
  @override
  List<String>? getStringList(String key) => _no();
  @override
  Future<bool> clear() => Future.value(_no());
  @override
  Future<bool> commit() => Future.value(_no());
  @override
  Future<void> reload() async => _no();
  @override
  Future<bool> remove(String key) => Future.value(_no());
  @override
  Future<bool> setBool(String key, bool value) => Future.value(_no());
  @override
  Future<bool> setDouble(String key, double value) => Future.value(_no());
  @override
  Future<bool> setInt(String key, int value) => Future.value(_no());
  @override
  Future<bool> setString(String key, String value) => Future.value(_no());
  @override
  Future<bool> setStringList(String key, List<String> value) =>
      Future.value(_no());
}

/// -----------------------------
/// Account actions
/// -----------------------------
/// В документах: гостю показать "Привязать email (Apple/Google)",
/// авторизованному — инфо и "Выйти".
/// Здесь оставлены точки интеграции, т.к. ваш Auth слой уже существует (current_user.dart и т.п.).
abstract class AuthFacade {
  bool get isGuest;
  String? get accountLabel; // email или имя
  Future<void> signOut();
  Future<void> linkWithApple();
  Future<void> linkWithGoogle();
}

/// По умолчанию — заглушка. Подмените на вашу реализацию.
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

/// -----------------------------
/// SettingsScreen UI
/// -----------------------------
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const routeName = '/settings';

  // NEW: ключи должны совпадать с login_screen.dart
  static const String _kSessionJson = 'localStorage.session';
  static const String _kJustSignedOut = 'localStorage.justSignedOut';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Service screen audio: always home track.
    AudioManager.instance.playBgm(Bgm.home);

    final appState = ref.watch(appStateProvider);

    // Жёсткое правило: Settings запрещён во время Quiz (Setting screen.md, AppStateRules.md)
    if (appState == AppState.quizActive || appState == AppState.results) {
      // В идеале сюда вообще не попадать, т.к. ⚙️ не показывается,
      // но на случай deep-link/бага — no-op + возврат.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      return const Scaffold(body: SizedBox.shrink());
    }

    final settingsAsync = ref.watch(settingsControllerProvider);
    final auth = ref.watch(authFacadeProvider);

    return Scaffold(
      appBar: const KumoAppBar(title: 'Настройки'),
      body: settingsAsync.when(
        data: (s) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _sectionTitle(context, 'Звук'),
            _soundCard(context, ref, s),
            const SizedBox(height: 16),
            _sectionTitle(context, 'Вибрация'),
            _vibrationCard(context, ref, s),
            const SizedBox(height: 16),
            _sectionTitle(context, 'Язык'),
            _languageCard(context, ref, s),
            const SizedBox(height: 16),
            _sectionTitle(context, 'Аккаунт'),
            _accountCard(context, ref, auth),
            const SizedBox(height: 16),
            _sectionTitle(context, 'Система'),
            _systemCard(context),
          ],
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Ошибка загрузки настроек: $e'),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }

  Widget _soundCard(BuildContext context, WidgetRef ref, AppSettings s) {
    final ctrl = ref.read(settingsControllerProvider.notifier);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          children: [
            // SFX
            Row(
              children: [
                const Expanded(child: Text('Эффекты')),
                Switch(
                  value: s.sfxEnabled,
                  onChanged: (v) => ctrl.setSfxEnabled(v),
                ),
              ],
            ),
            Opacity(
              opacity: s.sfxEnabled ? 1 : 0.4,
              child: Slider(
                value: s.sfxVolume,
                onChanged: s.sfxEnabled ? (v) => ctrl.setSfxVolume(v) : null,
              ),
            ),
            const Divider(),

            // Music/BGM
            Row(
              children: [
                const Expanded(child: Text('Музыка')),
                Switch(
                  value: s.musicEnabled,
                  onChanged: (v) => ctrl.setMusicEnabled(v),
                ),
              ],
            ),
            Opacity(
              opacity: s.musicEnabled ? 1 : 0.4,
              child: Slider(
                value: s.musicVolume,
                onChanged:
                    s.musicEnabled ? (v) => ctrl.setMusicVolume(v) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _vibrationCard(BuildContext context, WidgetRef ref, AppSettings s) {
    final ctrl = ref.read(settingsControllerProvider.notifier);

    return Card(
      child: ListTile(
        title: const Text('Вибрация'),
        trailing: Switch(
          value: s.vibrationEnabled,
          onChanged: (v) => ctrl.setVibrationEnabled(v),
        ),
      ),
    );
  }

  Widget _languageCard(BuildContext context, WidgetRef ref, AppSettings s) {
    final ctrl = ref.read(settingsControllerProvider.notifier);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          children: [
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'ru',
              groupValue: s.language,
              onChanged: (v) {
                if (v != null) ctrl.setLanguage(v);
              },
              title: const Text('Русский'),
            ),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'en',
              groupValue: s.language,
              onChanged: (v) {
                if (v != null) ctrl.setLanguage(v);
              },
              title: const Text('Английский'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountCard(BuildContext context, WidgetRef ref, AuthFacade auth) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (auth.isGuest) ...[
              const Text('Гость'),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () => auth.linkWithApple(),
                child: const Text('Привязать Apple'),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () => auth.linkWithGoogle(),
                child: const Text('Привязать Google'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  final ok =
                      await _confirm(context, 'Выйти из гостевого режима?');
                  if (!ok) return;

                  // NEW: гарантированная очистка local session + флаг для LoginScreen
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
                child: const Text('Выйти'),
              ),
            ] else ...[
              Text(auth.accountLabel ?? 'Аккаунт'),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  final ok = await _confirm(context, 'Выйти из аккаунта?');
                  if (!ok) return;

                  // NEW: гарантированная очистка local session + флаг для LoginScreen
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
                child: const Text('Выйти'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _systemCard(BuildContext context) {
    return Card(
      child: Column(
        children: [
          const ListTile(
            title: Text('Версия приложения'),
            subtitle: Text('v1.0.0'),
          ),
          const Divider(height: 1),
          // FIX #8: Restore purchases button (App Store guideline)
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('Восстановить покупки'),
            onTap: () async {
              try {
                await IapManager.instance.restorePurchases();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Покупки восстановлены')),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text('Не удалось восстановить покупки: $e')),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm(BuildContext context, String text) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Подтверждение'),
        content: Text(text),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('ОК')),
        ],
      ),
    );
    return res ?? false;
  }
}
