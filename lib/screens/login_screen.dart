import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'; // ADD
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:quiz_3_0_app/validation/asset_validation.dart'; // ADD

import 'package:quiz_3_0_app/features/home/home_screen.dart' as home;
import 'package:quiz_3_0_app/features/profile/profile_screen.dart' as prof;
import 'package:quiz_3_0_app/features/profile/country_stats_screen.dart';
import 'package:quiz_3_0_app/core/app_state.dart' as appst; // ADD: for AppState
import 'package:quiz_3_0_app/features/profile/create_character_screen.dart'
    as cc;
import 'package:quiz_3_0_app/screens/registration_screen.dart' as reg;
import 'package:quiz_3_0_app/features/settings/settings_screen.dart';
import 'package:quiz_3_0_app/features/roles/role_skill_tree_screen.dart';
import 'package:quiz_3_0_app/features/city/city_screen.dart';
import 'package:quiz_3_0_app/features/levels/level_screen.dart';
import 'package:quiz_3_0_app/features/quiz/quiz_screen.dart';
import 'package:quiz_3_0_app/features/shop/shop_screen.dart';
import 'package:quiz_3_0_app/features/achievements/achievements_screen.dart'; // ADD
import 'package:quiz_3_0_app/core/navigation/navigation_guard.dart';
import 'package:quiz_3_0_app/core/audio/audio_manager.dart';

/// =======================
/// ROUTES (см. "Общая схема маршрутов")
/// =======================
class AppRoutes {
  static const login = '/login';
  static const register = '/register';
  static const createCharacter = '/create-character';
  static const home = '/home';
  static const roleSkillTree = '/role-skill-tree';
  static const countryStats = '/country-stats';
  static const collections = '/collections';

  // для HomeScreenDeps (пример)
  static const settings = '/settings';
  static const shop = '/shop';
  static const achievements = '/achievements';
  static const profile = '/profile';
  static const city = '/city';
}

/// =======================
/// MODELS (см. Data contracts.md + SyncPolicy_LocalOnly.md)
/// =======================
class SessionModel {
  final String accountType; // guest | linked
  final String localProfileId;
  final String? guestLocalId;
  final String? serverUserId;
  final String authProvider; // none | email_local | google | apple
  final String? accessToken;
  final String? refreshToken;
  final int? tokenExpiresAt; // unix ms
  final int lastLoginAt; // unix ms
  final String? deviceId;

  const SessionModel({
    required this.accountType,
    required this.localProfileId,
    required this.guestLocalId,
    required this.serverUserId,
    required this.authProvider,
    required this.accessToken,
    required this.refreshToken,
    required this.tokenExpiresAt,
    required this.lastLoginAt,
    required this.deviceId,
  });

  Map<String, dynamic> toJson() => {
        'accountType': accountType,
        'localProfileId': localProfileId,
        'guestLocalId': guestLocalId,
        'serverUserId': serverUserId,
        'authProvider': authProvider,
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'tokenExpiresAt': tokenExpiresAt,
        'lastLoginAt': lastLoginAt,
        'deviceId': deviceId,
      };

  static SessionModel? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final at = raw['accountType'];
    final lp = raw['localProfileId'];
    final ap = raw['authProvider'];
    final ll = raw['lastLoginAt'];
    if (at is! String || lp is! String || ap is! String || ll is! int)
      return null;

    return SessionModel(
      accountType: at,
      localProfileId: lp,
      guestLocalId: raw['guestLocalId'] as String?,
      serverUserId: raw['serverUserId'] as String?,
      authProvider: ap,
      accessToken: raw['accessToken'] as String?,
      refreshToken: raw['refreshToken'] as String?,
      tokenExpiresAt: raw['tokenExpiresAt'] as int?,
      lastLoginAt: ll,
      deviceId: raw['deviceId'] as String?,
    );
  }

  bool isValidNow(int nowMs) {
    // guest валиден по guestLocalId; linked_local валиден по localProfileId (local-only)
    if (accountType == 'guest') {
      return (guestLocalId != null && guestLocalId!.isNotEmpty);
    }
    if (accountType == 'linked_local') {
      return localProfileId.isNotEmpty;
    }
    if (accountType == 'linked') {
      if (accessToken == null || accessToken!.isEmpty) return false;
      if (tokenExpiresAt == null) return false;
      return tokenExpiresAt! > nowMs;
    }
    return false;
  }
}

/// =======================
/// LOCAL STORAGE KEYS (SyncPolicy_LocalOnly.md)
/// =======================
class LocalKeys {
  // Храним целиком "localStorage.session" как JSON
  static const sessionJson = 'localStorage.session';
  // "localStorage.profileSnapshot" как JSON (в MVP это source of truth)
  static const profileSnapshotJson = 'localStorage.profileSnapshot';

  // NEW: одноразовый флаг "только что вышли" — чтобы не сработал auto-login
  static const justSignedOut = 'localStorage.justSignedOut';
}

/// =======================
/// LOCAL STORE (MVP)
/// =======================
class LocalAuthStore {
  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();

  Future<SessionModel?> readSession() async {
    final p = await _prefs;
    final s = p.getString(LocalKeys.sessionJson);
    if (s == null || s.isEmpty) return null;
    try {
      final raw = jsonDecode(s);
      if (raw is Map && raw['session'] is Map) {
        return SessionModel.fromJson(
            Map<String, dynamic>.from(raw['session'] as Map));
      }
      if (raw is Map<String, dynamic>) {
        // на случай если кто-то сохранил без обертки
        return SessionModel.fromJson(raw);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> writeSession(SessionModel session) async {
    final p = await _prefs;
    final wrapped = {'session': session.toJson()};
    await p.setString(LocalKeys.sessionJson, jsonEncode(wrapped));
  }

  Future<void> clearSession() async {
    final p = await _prefs;
    await p.remove(LocalKeys.sessionJson);
  }

  /// Проверка наличия персонажа:
  /// профиль хранится как profileSnapshot.character.characterId (см. Data contracts.md)
  Future<bool> hasCharacter() async {
    final p = await _prefs;
    final s = p.getString(LocalKeys.profileSnapshotJson);
    if (s == null || s.isEmpty) return false;
    try {
      final raw = jsonDecode(s);
      if (raw is! Map) return false;
      final snap =
          (raw['profileSnapshot'] is Map) ? raw['profileSnapshot'] as Map : raw;
      final character = snap['character'];
      if (character is! Map) return false;
      final characterId = character['characterId'];
      return (characterId is String && characterId.isNotEmpty);
    } catch (_) {
      return false;
    }
  }
}

/// =======================
/// AUTH "API" (заглушка под LocalOnly)
/// - пароль НЕ храним
/// - имитируем сервер: выдаем dummy accessToken на 30 дней
/// =======================
class LocalOnlyAuthApi {
  Future<SessionModel> loginEmail(String email, String password) async {
    // имитация запроса (loadingLogin)
    await Future<void>.delayed(const Duration(milliseconds: 450));

    // можно заменить на реальный backend позже
    final now = DateTime.now().millisecondsSinceEpoch;
    return SessionModel(
      accountType: 'linked_local',
      localProfileId: 'lp_${_shortId()}',
      guestLocalId: null,
      serverUserId: null,
      authProvider: 'email_local',
      accessToken: null,
      refreshToken: null,
      tokenExpiresAt: null,
      lastLoginAt: now,
      deviceId: null,
    );
  }

  Future<SessionModel> loginGuest() async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final now = DateTime.now().millisecondsSinceEpoch;
    return SessionModel(
      accountType: 'guest',
      localProfileId: 'lp_${_shortId()}',
      guestLocalId: 'guest_${_shortId()}',
      serverUserId: null,
      authProvider: 'none',
      accessToken: null,
      refreshToken: null,
      tokenExpiresAt: null,
      lastLoginAt: now,
      deviceId: null,
    );
  }

  Future<SessionModel> loginOAuth(String provider /* google|apple */) async {
    await Future<void>.delayed(const Duration(milliseconds: 650));
    final now = DateTime.now().millisecondsSinceEpoch;
    return SessionModel(
      accountType: 'linked_local',
      localProfileId: 'lp_${_shortId()}',
      guestLocalId: null,
      serverUserId: null,
      authProvider: provider,
      accessToken: null,
      refreshToken: null,
      tokenExpiresAt: null,
      lastLoginAt: now,
      deviceId: null,
    );
  }

  String _shortId() {
    final r = Random();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(10, (_) => chars[r.nextInt(chars.length)]).join();
  }
}

/// =======================
/// LOGIN UI STATE (см. LoginScreen.md)
/// =======================
enum LoginUiState {
  init,
  autoLoginCheck,
  idle,
  loadingLogin,
  loadingGuest,
  loadingOAuth,
  error,
}

/// =======================
/// LOGIN SCREEN
/// =======================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _store = LocalAuthStore();
  final _api = LocalOnlyAuthApi();

  LoginUiState _state = LoginUiState.init;

  // NEW
  bool _bootstrapped = false;
  bool _skipAutoLogin = false;

  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;

  String? _emailError;
  String? _passwordError;
  String? _topInfo; // “Сессия истекла. Войдите снова.”

  bool get _busy =>
      _state == LoginUiState.autoLoginCheck ||
      _state == LoginUiState.loadingLogin ||
      _state == LoginUiState.loadingGuest ||
      _state == LoginUiState.loadingOAuth;

  @override
  void initState() {
    super.initState();
    // было: _state = LoginUiState.autoLoginCheck; WidgetsBinding..._autoLoginCheck()
    _state = LoginUiState.autoLoginCheck;

    _email.addListener(_revalidate);
    _password.addListener(_revalidate);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_bootstrapped) return;
    _bootstrapped = true;

    // 1) аргумент навигации: пропустить auto-login (после signOut)
    final rawArgs = ModalRoute.of(context)?.settings.arguments;
    if (rawArgs is Map) {
      final m = rawArgs.cast<String, dynamic>();
      _skipAutoLogin = m['skipAutoLogin'] == true;
    }

    // 2) старт: либо пропускаем, либо делаем autoLoginCheck
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      // если попросили skip — остаёмся на логине
      if (_skipAutoLogin) {
        setState(() => _state = LoginUiState.idle);
        return;
      }

      // если выставлен флаг "justSignedOut" — сбросить и не делать auto-login
      final p = await SharedPreferences.getInstance();
      final justSignedOut = p.getBool(LocalKeys.justSignedOut) ?? false;
      if (justSignedOut) {
        await p.remove(LocalKeys.justSignedOut);
        if (!mounted) return;
        setState(() => _state = LoginUiState.idle);
        return;
      }

      await _autoLoginCheck();
    });
  }

  Future<void> _autoLoginCheck() async {
    final now = DateTime.now().millisecondsSinceEpoch;

    // NEW safety: если флаг всё ещё стоит — не автологиниться
    final p = await SharedPreferences.getInstance();
    final justSignedOut = p.getBool(LocalKeys.justSignedOut) ?? false;
    if (justSignedOut) {
      await p.remove(LocalKeys.justSignedOut);
      if (!mounted) return;
      setState(() => _state = LoginUiState.idle);
      return;
    }

    final session = await _store.readSession();

    if (!mounted) return;

    if (session != null && session.isValidNow(now)) {
      // UX-правило: 200–400мс перед редиректом
      await Future<void>.delayed(const Duration(milliseconds: 280));
      if (!mounted) return;

      final hasChar = await _store.hasCharacter();
      if (!mounted) return;

      _redirectAfterAuth(hasChar);
      return;
    }

    // токен невалиден → удалить токен → остаться на Login
    if (session != null && !session.isValidNow(now)) {
      await _store.clearSession();
      if (!mounted) return;
      _topInfo = 'Сессия истекла. Войдите снова.';
    }

    setState(() => _state = LoginUiState.idle);
  }

  void _redirectAfterAuth(bool hasCharacter) {
    final target = hasCharacter ? AppRoutes.home : AppRoutes.createCharacter;

    // LoginScreen НЕ остаётся в стеке
    Navigator.of(context).pushNamedAndRemoveUntil(target, (r) => false);
  }

  void _revalidate() {
    if (!mounted) return;

    // пока автологин/лоадинг — не дергаем ошибки
    if (_busy) return;

    final email = _email.text.trim();
    final pass = _password.text;

    final emailOk = _isValidEmail(email);
    final passOk = pass.length >= 6;

    setState(() {
      _emailError =
          (email.isEmpty || emailOk) ? null : 'Введите корректный email';
      _passwordError =
          (pass.isEmpty || passOk) ? null : 'Пароль минимум 6 символов';
    });
  }

  bool get _canSubmitEmail {
    final email = _email.text.trim();
    final pass = _password.text;
    return _isValidEmail(email) && pass.length >= 6 && !_busy;
  }

  bool _isValidEmail(String s) {
    // базовая проверка формата (LoginScreen.md)
    final re = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    return re.hasMatch(s);
  }

  Future<void> _onLoginEmail() async {
    if (!_canSubmitEmail) return;

    setState(() {
      _state = LoginUiState.loadingLogin;
      _topInfo = null;
      _emailError = null;
      _passwordError = null;
    });

    try {
      final session = await _api.loginEmail(_email.text.trim(), _password.text);
      await _store.writeSession(session);

      if (!mounted) return;

      final hasChar = await _store.hasCharacter();
      if (!mounted) return;

      _redirectAfterAuth(hasChar);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = LoginUiState.idle;
        _topInfo = 'Неверный email или пароль';
      });
    }
  }

  Future<void> _onLoginGuest() async {
    if (_busy) return;

    setState(() {
      _state = LoginUiState.loadingGuest;
      _topInfo = null;
    });

    try {
      final session = await _api.loginGuest();
      await _store.writeSession(session);

      if (!mounted) return;

      final hasChar = await _store.hasCharacter();
      if (!mounted) return;

      // гость обязан создать персонажа, но если уже есть — Home
      _redirectAfterAuth(hasChar);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = LoginUiState.idle;
        _topInfo = 'Ошибка гостевого входа';
      });
    }
  }

  Future<void> _onOAuth(String provider) async {
    if (_busy) return;

    setState(() {
      _state = LoginUiState.loadingOAuth;
      _topInfo = null;
    });

    try {
      final session = await _api.loginOAuth(provider);
      await _store.writeSession(session);

      if (!mounted) return;

      final hasChar = await _store.hasCharacter();
      if (!mounted) return;

      _redirectAfterAuth(hasChar);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = LoginUiState.idle;
        _topInfo =
            'Ошибка входа через ${provider == 'google' ? 'Google' : 'Apple'}';
      });
    }
  }

  void _goRegister() {
    if (_busy) return;
    Navigator.of(context)
        .pushNamed(AppRoutes.register, arguments: _email.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    // UI-правила: кастомные иконки/PNG — здесь оставлены места под Image.asset
    final media = MediaQuery.of(context);

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding:
                EdgeInsets.fromLTRB(20, 20, 20, 20 + media.viewInsets.bottom),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: _Card(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 6),
                    const Text(
                      'Вход',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_topInfo != null) ...[
                      _InfoText(_topInfo!),
                      const SizedBox(height: 10),
                    ],
                    _Field(
                      label: 'Email',
                      controller: _email,
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      errorText: _emailError,
                    ),
                    const SizedBox(height: 10),
                    _Field(
                      label: 'Пароль',
                      controller: _password,
                      enabled: !_busy,
                      obscure: _obscure,
                      errorText: _passwordError,
                      suffix: IconButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure ? Icons.visibility_off : Icons.visibility,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _PrimaryButton(
                      text: _state == LoginUiState.loadingLogin
                          ? 'Входим…'
                          : 'Войти',
                      onTap: _canSubmitEmail ? _onLoginEmail : null,
                    ),
                    const SizedBox(height: 10),
                    _SecondaryButton(
                      text: _state == LoginUiState.loadingGuest
                          ? 'Подключаем…'
                          : 'Войти как гость',
                      onTap: _busy ? null : _onLoginGuest,
                    ),
                    const SizedBox(height: 12),
                    _OAuthButton(
                      text: _state == LoginUiState.loadingOAuth
                          ? 'Загрузка…'
                          : 'Продолжить с Google',
                      leftIcon: const Icon(Icons.g_mobiledata,
                          color: Colors.white70, size: 22),
                      onTap: _busy ? null : () => _onOAuth('google'),
                    ),
                    const SizedBox(height: 10),
                    _OAuthButton(
                      text: _state == LoginUiState.loadingOAuth
                          ? 'Загрузка…'
                          : 'Продолжить с Apple',
                      leftIcon: const Icon(Icons.apple,
                          color: Colors.white70, size: 18),
                      onTap: _busy ? null : () => _onOAuth('apple'),
                    ),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: _busy ? null : _goRegister,
                      child: const Text(
                        'Создать аккаунт',
                        style: TextStyle(
                          color: Color(0xFFB9A6FF),
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                          decorationColor: Color(0xFFB9A6FF),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_state == LoginUiState.autoLoginCheck) ...[
                      const SizedBox(height: 14),
                      const _InlineLoader(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// =======================
/// UI PARTS (минимальные, iOS-like)
/// =======================
class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x22FFFFFF)),
        boxShadow: const [
          BoxShadow(
            blurRadius: 18,
            spreadRadius: 0,
            offset: Offset(0, 10),
            color: Color(0x66000000),
          )
        ],
      ),
      child: child,
    );
  }
}

class _InfoText extends StatelessWidget {
  final String text;
  const _InfoText(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1C2130),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Text(
        text,
        style:
            const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final bool enabled;
  final bool obscure;
  final TextInputType? keyboardType;
  final String? errorText;
  final Widget? suffix;

  const _Field({
    required this.label,
    required this.controller,
    required this.enabled,
    this.obscure = false,
    this.keyboardType,
    this.errorText,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Color(0x22FFFFFF)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                color: Colors.white70, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          enabled: enabled,
          obscureText: obscure,
          keyboardType: keyboardType,
          style:
              const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFF0F1320),
            border: border,
            enabledBorder: border,
            disabledBorder: border,
            focusedBorder: border.copyWith(
                borderSide: const BorderSide(color: Color(0x44B9A6FF))),
            errorBorder: border.copyWith(
                borderSide: const BorderSide(color: Color(0x66FF6B6B))),
            focusedErrorBorder: border.copyWith(
                borderSide: const BorderSide(color: Color(0x66FF6B6B))),
            suffixIcon: suffix,
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 6),
          Text(
            errorText!,
            style: const TextStyle(
                color: Color(0xFFFF6B6B), fontWeight: FontWeight.w700),
          ),
        ],
      ],
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  const _PrimaryButton({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              colors: [Color(0xFFB9A6FF), Color(0xFF7F5CFF)],
            ),
            boxShadow: const [
              BoxShadow(
                blurRadius: 18,
                offset: Offset(0, 10),
                color: Color(0x33000000),
              )
            ],
          ),
          child: Center(
            child: Text(
              text,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  const _SecondaryButton({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: const Color(0xFF101427),
            border: Border.all(color: const Color(0x22FFFFFF)),
          ),
          child: Center(
            child: Text(
              text,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}

class _OAuthButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final Widget? leftIcon;

  const _OAuthButton({required this.text, required this.onTap, this.leftIcon});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: const Color(0xFF0F1320),
            border: Border.all(color: const Color(0x22FFFFFF)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (leftIcon != null) ...[
                leftIcon!,
                const SizedBox(width: 10),
              ],
              Text(
                text,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w900),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineLoader extends StatelessWidget {
  const _InlineLoader();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: const [
        SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2)),
        SizedBox(width: 10),
        Text('Проверяем сессию…',
            style:
                TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

// NOTE: Если `flutter run` пишет "not supported by this project" для ios/macos —
// у проекта нет платформенных папок. В корне выполните:
//   flutter create --platforms=ios,macos .
// затем:
//   flutter pub get
//   cd ios && pod install && cd ..

/// Корневой виджет приложения (под ваш snippet MaterialApp/routes)
class QuizApp extends StatelessWidget {
  const QuizApp({super.key});

  static final Future<void> _assetValidationFuture = runAssetValidationOrThrow(
    levelAssetPaths: const [
      'assets/content/question_bank/japan.json',
      // TODO: раскомментировать когда файлы будут созданы:
      // 'assets/content/question_bank/egypt.json',
      // 'assets/content/question_bank/france.json',
      // 'assets/content/question_bank/brazil.json',
      // 'assets/content/question_bank/norway.json',
    ],
    skillTreePath: 'assets/skill_tree/role_skill_tree.json',
  );

  Route<dynamic> _routeWithGuard({
    required RouteSettings settings,
    required WidgetBuilder builder,
  }) {
    return MaterialPageRoute(
      settings: settings,
      builder: (ctx) {
        final state = ProviderScope.containerOf(ctx, listen: false)
            .read(appst.appStateProvider);
        if (!NavigationGuard.canOpenRoute(state, settings.name)) {
          return const GuardBlockedScreen();
        }
        return builder(ctx);
      },
    );
  }

  Widget _buildApp() {
    return ValueListenableBuilder<Locale>(
      valueListenable: appLocaleNotifier,
      builder: (context, locale, _) => MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('ru'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) {
          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => AudioManager.instance.playUiTap(),
            child: child ?? const SizedBox.shrink(),
          );
        },
        navigatorObservers: <NavigatorObserver>[
          home.routeObserver,
        ],
        // FIX: use `home` instead of `initialRoute` to avoid
        // _WidgetsAppState._onGenerateRoute null-check crash on '/'.
        home: const LoginScreen(),
        onGenerateRoute: (settings) {
          final name = settings.name;

          switch (name) {
            case AppRoutes.login:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const LoginScreen(),
              );

            case AppRoutes.register:
              final initialEmail = settings.arguments as String?;
              return _routeWithGuard(
                settings: settings,
                builder: (_) =>
                    reg.RegistrationScreen(initialEmail: initialEmail),
              );

            case AppRoutes.createCharacter:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const cc.CreateCharacterScreen(),
              );

            case AppRoutes.home:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => home.HomeScreen(deps: HomeDepsImpl()),
              );

            case AppRoutes.settings:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const SettingsScreen(),
              );

            case AppRoutes.shop:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const ShopScreen(),
              );

            case AppRoutes.achievements:
              return _routeWithGuard(
                settings: settings,
                builder: (_) =>
                    const AchievementsScreen(), // FIX: was _StubScreen
              );

            case AppRoutes.profile:
              return _routeWithGuard(
                settings: settings,
                builder: (ctx) => prof.ProfileScreen(
                  deps: ProfileDepsImpl(
                    readAppState: () =>
                        ProviderScope.containerOf(ctx, listen: false)
                            .read(appst.appStateProvider),
                  ),
                ),
              );

            case AppRoutes.roleSkillTree:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const RoleSkillTreeScreen(),
              );

            case AppRoutes.countryStats:
              final countryId = settings.arguments as String? ?? 'japan';
              return _routeWithGuard(
                settings: settings,
                builder: (_) => CountryStatsScreen(countryId: countryId),
              );

            case AppRoutes.collections:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const _StubScreen(title: 'Collections'),
              );

            case AppRoutes.city:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const CityScreen(),
              );

            case LevelScreen.routeName:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const LevelScreen(),
              );

            case QuizScreen.routeName:
              return _routeWithGuard(
                settings: settings,
                builder: (_) => const QuizScreen(),
              );

            default:
              return MaterialPageRoute(
                settings: settings,
                builder: (_) => _StubScreen(title: 'Not Found', subtitle: name),
              );
          }
        },
        onUnknownRoute: (settings) => MaterialPageRoute(
          builder: (_) =>
              _StubScreen(title: 'Unknown route', subtitle: settings.name),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return _buildApp();

    return FutureBuilder<void>(
      future: _assetValidationFuture,
      builder: (context, snap) {
        if (snap.hasError) {
          throw snap.error!; // ignore: only_throw_errors
        }
        if (snap.connectionState != ConnectionState.done) {
          return const MaterialApp(
            home: Scaffold(
              backgroundColor: Color(0xFF0E0F12),
              body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          );
        }
        return _buildApp();
      },
    );
  }
}

class HomeDepsImpl implements home.HomeScreenDeps {
  bool _allowService(BuildContext context) {
    final appState = ProviderScope.containerOf(context, listen: false)
        .read(appst.appStateProvider);
    return NavigationGuard.canOpenServiceOverlay(appState);
  }

  @override
  void openSettings(BuildContext c) {
    if (!_allowService(c)) return;
    Navigator.of(c).pushNamed(AppRoutes.settings);
  }

  @override
  void openShop(BuildContext c, {String? focusTab}) {
    if (!_allowService(c)) return;
    Navigator.of(c).pushNamed(AppRoutes.shop, arguments: focusTab);
  }

  @override
  void openAchievements(BuildContext c) {
    if (!_allowService(c)) return;
    Navigator.of(c).pushNamed(AppRoutes.achievements);
  }

  @override
  void openProfile(BuildContext c) {
    if (!_allowService(c)) return;
    Navigator.of(c).pushNamed(AppRoutes.profile);
  }

  @override
  void openCityScreen(BuildContext c, home.CityScreenArgs args) {
    Navigator.of(c).pushNamed(AppRoutes.city, arguments: args);
  }
}

class ProfileDepsImpl implements prof.ProfileScreenDeps {
  final appst.AppState Function() readAppState;
  ProfileDepsImpl({required this.readAppState});

  @override
  appst.AppState get appState => readAppState();

  @override
  void back(BuildContext context) => Navigator.of(context).pop();

  @override
  void openAchievements(BuildContext context) =>
      Navigator.of(context).pushNamed(AppRoutes.achievements);

  @override
  void openRoleSkillTree(BuildContext context) =>
      Navigator.of(context).pushNamed(RoleSkillTreeScreen.routeName);

  @override
  void openCountryStats(BuildContext context, {required String countryId}) =>
      Navigator.of(context)
          .pushNamed(AppRoutes.countryStats, arguments: countryId);

  @override
  void openCollections(BuildContext context) =>
      Navigator.of(context).pushNamed(AppRoutes.collections);

  @override
  void openEditProfile(BuildContext context) => Navigator.of(context)
      .pushNamed(AppRoutes.createCharacter, arguments: {'edit': true});
}

class _StubScreen extends StatelessWidget {
  final String title;
  final String? subtitle;

  const _StubScreen({
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final text = subtitle == null
        ? 'Screen under development'
        : 'Screen under development\n$subtitle';

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0E0F12),
        foregroundColor: Colors.white,
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// =======================
/// 2 ТОЧКИ ИНТЕГРАЦИИ (подменить под проект)
/// =======================
/// 1) settingsApplierProvider:
///    Подключите к вашей системе аудио/вибро/локализации.
///    Здесь должен быть реальный "apply", чтобы ползунки/тогглы работали.
///
/// 2) authFacadeProvider:
///    Подключите к вашей auth-логике/current_user.dart:
///    - guest vs authorized
///    - signOut
///    - link Apple/Google
///
/// ВАЖНО: ниже дефолты сделаны так, чтобы проект компилировался без ваших систем.

class AppSettings {
  final double musicVolume; // 0..1
  final double sfxVolume; // 0..1
  final bool vibrationEnabled;
  final Locale? locale;

  const AppSettings({
    required this.musicVolume,
    required this.sfxVolume,
    required this.vibrationEnabled,
    required this.locale,
  });
}

abstract class SettingsApplier {
  Future<void> apply(AppSettings s);
}

class _NoopSettingsApplier implements SettingsApplier {
  @override
  Future<void> apply(AppSettings s) async {
    // TODO(integration): подключить к вашему Audio/Vibration/Localization слою.
  }
}

/// INTEGRATION POINT #1
final SettingsApplier Function() settingsApplierProvider =
    () => _NoopSettingsApplier();

enum AuthKind { guest, linkedLocal, linked, none }

abstract class AuthFacade {
  Future<AuthKind> getAuthKind();
  Future<void> signOut();
  Future<void> linkOAuth(String provider /* google|apple */);
}

class _LocalOnlyAuthFacade implements AuthFacade {
  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  @override
  Future<AuthKind> getAuthKind() async {
    final p = await _prefs;
    final raw = p.getString(LocalKeys.sessionJson);
    if (raw == null || raw.isEmpty) return AuthKind.none;

    try {
      final decoded = jsonDecode(raw);
      final session = (decoded is Map && decoded['session'] is Map)
          ? decoded['session'] as Map
          : null;
      if (session == null) return AuthKind.none;

      final t = session['accountType'];
      if (t == 'guest') return AuthKind.guest;
      if (t == 'linked_local') return AuthKind.linkedLocal;
      if (t == 'linked') return AuthKind.linked;
      return AuthKind.none;
    } catch (_) {
      return AuthKind.none;
    }
  }

  @override
  Future<void> signOut() async {
    final p = await _prefs;
    await p.remove(LocalKeys.sessionJson);
    // NOTE: snapshot/character не трогаем — это решите в вашей политике.
  }

  @override
  Future<void> linkOAuth(String provider) async {
    // TODO(integration): вызвать ваш flow linking (Apple/Google) + сохранить результат в вашей auth-системе.
    // В local-only MVP — no-op.
  }
}

/// INTEGRATION POINT #2
final AuthFacade Function() authFacadeProvider = () => _LocalOnlyAuthFacade();
