import 'dart:convert';
import 'dart:math';
import 'package:bcrypt/bcrypt.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/secure_session_store.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/navigation/animation_routes.dart';
import 'package:quiz_3_0_app/features/home/home_screen.dart' as home;
import 'package:quiz_3_0_app/features/profile/profile_screen.dart' as prof;
import 'package:quiz_3_0_app/features/profile/create_character_screen.dart' as cc;
import 'package:quiz_3_0_app/screens/registration_screen.dart' as reg;
import 'package:quiz_3_0_app/features/settings/settings_screen.dart';
import 'package:quiz_3_0_app/features/roles/role_skill_tree_screen.dart';
import 'package:quiz_3_0_app/features/city/city_screen.dart';
import 'package:quiz_3_0_app/features/levels/level_screen.dart';
import 'package:quiz_3_0_app/features/quiz/quiz_screen.dart';
import 'package:quiz_3_0_app/features/shop/shop_screen.dart';
import 'package:quiz_3_0_app/features/achievements/achievements_screen.dart';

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
    if (at is! String || lp is! String || ap is! String || ll is! int) return null;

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
/// LOCAL STORE (MVP)
/// =======================
class LocalAuthStore {
  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();
  final SecureSessionStore _sessionStore = const SecureSessionStore();

  Future<SessionModel?> readSession() async {
    final s = await _sessionStore.readSessionJson();
    if (s == null || s.isEmpty) return null;
    try {
      final raw = jsonDecode(s);
      if (raw is Map && raw['session'] is Map) {
        return SessionModel.fromJson(Map<String, dynamic>.from(raw['session'] as Map));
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
    final wrapped = {'session': session.toJson()};
    await _sessionStore.writeSessionJson(jsonEncode(wrapped));
  }

  Future<void> clearSession() async {
    await _sessionStore.deleteSession();
  }

  /// Проверка наличия персонажа:
  /// профиль хранится как profileSnapshot.character.characterId (см. Data contracts.md)
  Future<bool> hasCharacter() async {
    final p = await _prefs;
    final s = p.getString(StorageKeys.profileSnapshotJson);
    if (s == null || s.isEmpty) return false;
    try {
      final raw = jsonDecode(s);
      if (raw is! Map) return false;
      final snap = (raw['profileSnapshot'] is Map) ? raw['profileSnapshot'] as Map : raw;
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
  final reg.LocalAuthDb _db;
  LocalOnlyAuthApi(this._db);

  bool _isBcryptHash(String hash) => hash.startsWith(r'$2');

  bool _verifyPassword(reg.LocalAccountEntry entry, String password) {
    if (_isBcryptHash(entry.passHash)) {
      return BCrypt.checkpw(password, entry.passHash);
    }
    if (entry.salt.isEmpty) return false;
    final legacy = sha256.convert(utf8.encode('${entry.salt}:$password')).toString();
    return legacy == entry.passHash;
  }

  Future<void> _migrateLegacyHashIfNeeded(reg.LocalAccountEntry entry, String password) async {
    if (_isBcryptHash(entry.passHash)) return;
    final nextHash = BCrypt.hashpw(password, BCrypt.gensalt());
    await _db.updateAccount(entry.copyWith(passHash: nextHash, salt: ''));
  }

  Future<SessionModel> loginEmail(String email, String password) async {
    // имитация запроса (loadingLogin)
    await Future<void>.delayed(const Duration(milliseconds: 450));

    final normalizedEmail = email.trim().toLowerCase();
    final account = await _db.findAccount(normalizedEmail);
    if (account == null || !_verifyPassword(account, password)) {
      throw StateError('invalid_credentials');
    }

    await _migrateLegacyHashIfNeeded(account, password);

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

enum _AuthRedirect { home, createCharacter }

class LoginViewState {
  final LoginUiState uiState;
  final String email;
  final String password;
  final String? emailError;
  final String? passwordError;
  final String? topInfo;
  final bool obscure;

  const LoginViewState({
    this.uiState = LoginUiState.init,
    this.email = '',
    this.password = '',
    this.emailError,
    this.passwordError,
    this.topInfo,
    this.obscure = true,
  });

  bool get busy =>
      uiState == LoginUiState.autoLoginCheck ||
      uiState == LoginUiState.loadingLogin ||
      uiState == LoginUiState.loadingGuest ||
      uiState == LoginUiState.loadingOAuth;

  bool get canSubmitEmail => _isValidEmail(email) && password.length >= 6 && !busy;

  LoginViewState copyWith({
    LoginUiState? uiState,
    String? email,
    String? password,
    String? emailError,
    String? passwordError,
    String? topInfo,
    bool? obscure,
  }) {
    return LoginViewState(
      uiState: uiState ?? this.uiState,
      email: email ?? this.email,
      password: password ?? this.password,
      emailError: emailError,
      passwordError: passwordError,
      topInfo: topInfo,
      obscure: obscure ?? this.obscure,
    );
  }

  static bool _isValidEmail(String s) {
    final re = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    return re.hasMatch(s);
  }
}

class LoginController extends StateNotifier<LoginViewState> {
  final LocalAuthStore _store;
  final LocalOnlyAuthApi _api;

  LoginController({
    required LocalAuthStore store,
    required LocalOnlyAuthApi api,
  })  : _store = store,
        _api = api,
        super(const LoginViewState());

  void setEmail(String v) {
    state = state.copyWith(email: v.trim());
    _revalidate();
  }

  void setPassword(String v) {
    state = state.copyWith(password: v);
    _revalidate();
  }

  void toggleObscure() => state = state.copyWith(obscure: !state.obscure);

  void setUiState(LoginUiState s) => state = state.copyWith(uiState: s);

  void _revalidate() {
    if (state.busy) return;
    final emailOk = LoginViewState._isValidEmail(state.email);
    final passOk = state.password.length >= 6;
    state = state.copyWith(
      emailError: (state.email.isEmpty || emailOk) ? null : 'Введите корректный email',
      passwordError: (state.password.isEmpty || passOk) ? null : 'Пароль минимум 6 символов',
      topInfo: state.topInfo,
    );
  }

  Future<_AuthRedirect?> autoLoginCheck() async {
    setUiState(LoginUiState.autoLoginCheck);

    final p = await SharedPreferences.getInstance();
    final justSignedOut = p.getBool(StorageKeys.justSignedOut) ?? false;
    if (justSignedOut) {
      await p.remove(StorageKeys.justSignedOut);
      setUiState(LoginUiState.idle);
      return null;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final session = await _store.readSession();

    if (session != null && session.isValidNow(now)) {
      await Future<void>.delayed(const Duration(milliseconds: 280));
      final hasChar = await _store.hasCharacter();
      setUiState(LoginUiState.idle);
      return hasChar ? _AuthRedirect.home : _AuthRedirect.createCharacter;
    }

    if (session != null && !session.isValidNow(now)) {
      await _store.clearSession();
      state = state.copyWith(
        uiState: LoginUiState.idle,
        topInfo: 'Сессия истекла. Войдите снова.',
      );
      return null;
    }

    setUiState(LoginUiState.idle);
    return null;
  }

  Future<_AuthRedirect?> loginEmail() async {
    if (!state.canSubmitEmail) return null;
    state = state.copyWith(
      uiState: LoginUiState.loadingLogin,
      topInfo: null,
      emailError: null,
      passwordError: null,
    );

    try {
      final session = await _api.loginEmail(state.email, state.password);
      await _store.writeSession(session);
      final hasChar = await _store.hasCharacter();
      return hasChar ? _AuthRedirect.home : _AuthRedirect.createCharacter;
    } catch (e, st) {
      debugPrint('Login failed: $e');
      debugPrintStack(stackTrace: st);
      state = state.copyWith(
        uiState: LoginUiState.idle,
        topInfo: 'Неверный email или пароль',
      );
      return null;
    }
  }

  Future<_AuthRedirect?> loginGuest() async {
    if (state.busy) return null;
    state = state.copyWith(uiState: LoginUiState.loadingGuest, topInfo: null);
    try {
      final session = await _api.loginGuest();
      await _store.writeSession(session);
      final hasChar = await _store.hasCharacter();
      return hasChar ? _AuthRedirect.home : _AuthRedirect.createCharacter;
    } catch (e, st) {
      debugPrint('Guest login failed: $e');
      debugPrintStack(stackTrace: st);
      state = state.copyWith(
        uiState: LoginUiState.idle,
        topInfo: 'Ошибка гостевого входа',
      );
      return null;
    }
  }

  Future<_AuthRedirect?> loginOAuth(String provider) async {
    if (state.busy) return null;
    state = state.copyWith(uiState: LoginUiState.loadingOAuth, topInfo: null);
    try {
      final session = await _api.loginOAuth(provider);
      await _store.writeSession(session);
      final hasChar = await _store.hasCharacter();
      return hasChar ? _AuthRedirect.home : _AuthRedirect.createCharacter;
    } catch (e, st) {
      debugPrint('OAuth login failed ($provider): $e');
      debugPrintStack(stackTrace: st);
      state = state.copyWith(
        uiState: LoginUiState.idle,
        topInfo: 'Ошибка входа через ${provider == 'google' ? 'Google' : 'Apple'}',
      );
      return null;
    }
  }
}

final loginControllerProvider = StateNotifierProvider<LoginController, LoginViewState>((ref) {
  final db = reg.LocalAuthDb();
  final api = LocalOnlyAuthApi(db);
  return LoginController(store: LocalAuthStore(), api: api);
});

/// =======================
/// LOGIN SCREEN
/// =======================
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  // NEW
  bool _bootstrapped = false;
  bool _skipAutoLogin = false;

  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    _email.addListener(() => ref.read(loginControllerProvider.notifier).setEmail(_email.text));
    _password.addListener(() => ref.read(loginControllerProvider.notifier).setPassword(_password.text));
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
        ref.read(loginControllerProvider.notifier).setUiState(LoginUiState.idle);
        return;
      }
      final redirect = await ref.read(loginControllerProvider.notifier).autoLoginCheck();
      if (!mounted || redirect == null) return;
      _redirectAfterAuth(redirect == _AuthRedirect.home);
    });
  }

  void _redirectAfterAuth(bool hasCharacter) {
    final target = hasCharacter ? AppRoutes.home : AppRoutes.createCharacter;

    // LoginScreen НЕ остаётся в стеке
    Navigator.of(context).pushNamedAndRemoveUntil(target, (r) => false);
  }

  Future<void> _onLoginEmail() async {
    final redirect = await ref.read(loginControllerProvider.notifier).loginEmail();
    if (!mounted || redirect == null) return;
    _redirectAfterAuth(redirect == _AuthRedirect.home);
  }

  Future<void> _onLoginGuest() async {
    final redirect = await ref.read(loginControllerProvider.notifier).loginGuest();
    if (!mounted || redirect == null) return;
    _redirectAfterAuth(redirect == _AuthRedirect.home);
  }

  Future<void> _onOAuth(String provider) async {
    final redirect = await ref.read(loginControllerProvider.notifier).loginOAuth(provider);
    if (!mounted || redirect == null) return;
    _redirectAfterAuth(redirect == _AuthRedirect.home);
  }

  void _goRegister() {
    final vm = ref.read(loginControllerProvider);
    if (vm.busy) return;
    Navigator.of(context).pushNamed(AppRoutes.register, arguments: vm.email.trim());
  }

  @override
  Widget build(BuildContext context) {
    // UI-правила: кастомные иконки/PNG — здесь оставлены места под Image.asset
    final media = MediaQuery.of(context);
    final vm = ref.watch(loginControllerProvider);
    final ctrl = ref.read(loginControllerProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + media.viewInsets.bottom),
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
                    if (vm.topInfo != null) ...[
                      _InfoText(vm.topInfo!),
                      const SizedBox(height: 10),
                    ],
                    _Field(
                      label: 'Email',
                      controller: _email,
                      enabled: !vm.busy,
                      keyboardType: TextInputType.emailAddress,
                      errorText: vm.emailError,
                    ),
                    const SizedBox(height: 10),
                    _Field(
                      label: 'Пароль',
                      controller: _password,
                      enabled: !vm.busy,
                      obscure: vm.obscure,
                      errorText: vm.passwordError,
                      suffix: IconButton(
                        onPressed: vm.busy ? null : ctrl.toggleObscure,
                        icon: Icon(
                          vm.obscure ? Icons.visibility_off : Icons.visibility,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _PrimaryButton(
                      text: vm.uiState == LoginUiState.loadingLogin ? 'Входим…' : 'Войти',
                      onTap: vm.canSubmitEmail ? _onLoginEmail : null,
                    ),
                    const SizedBox(height: 10),
                    _SecondaryButton(
                      text: vm.uiState == LoginUiState.loadingGuest ? 'Подключаем…' : 'Войти как гость',
                      onTap: vm.busy ? null : _onLoginGuest,
                    ),
                    const SizedBox(height: 12),
                    _OAuthButton(
                      text: vm.uiState == LoginUiState.loadingOAuth ? 'Загрузка…' : 'Продолжить с Google',
                      leftIcon: const Icon(Icons.g_mobiledata, color: Colors.white70, size: 22),
                      onTap: vm.busy ? null : () => _onOAuth('google'),
                    ),
                    const SizedBox(height: 10),
                    _OAuthButton(
                      text: vm.uiState == LoginUiState.loadingOAuth ? 'Загрузка…' : 'Продолжить с Apple',
                      leftIcon: const Icon(Icons.apple, color: Colors.white70, size: 18),
                      onTap: vm.busy ? null : () => _onOAuth('apple'),
                    ),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: vm.busy ? null : _goRegister,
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
                    if (vm.uiState == LoginUiState.autoLoginCheck) ...[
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
        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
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
        Text(label, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          enabled: enabled,
          obscureText: obscure,
          keyboardType: keyboardType,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFF0F1320),
            border: border,
            enabledBorder: border,
            disabledBorder: border,
            focusedBorder: border.copyWith(borderSide: const BorderSide(color: Color(0x44B9A6FF))),
            errorBorder: border.copyWith(borderSide: const BorderSide(color: Color(0x66FF6B6B))),
            focusedErrorBorder: border.copyWith(borderSide: const BorderSide(color: Color(0x66FF6B6B))),
            suffixIcon: suffix,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 6),
          Text(
            errorText!,
            style: const TextStyle(color: Color(0xFFFF6B6B), fontWeight: FontWeight.w700),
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
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16),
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
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16),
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
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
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
        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        SizedBox(width: 10),
        Text('Проверяем сессию…', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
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

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      child: _AppContainerCapture(
        child: MaterialApp(
        debugShowCheckedModeBanner: false,
        initialRoute: AppRoutes.login,
        navigatorObservers: [home.routeObserver],
        routes: {
          AppRoutes.login: (_) => const LoginScreen(),
          AppRoutes.settings: (_) => const SettingsScreen(),
          RoleSkillTreeScreen.routeName: (_) => const RoleSkillTreeScreen(),
          CityScreen.routeName: (_) => const CityScreen(),
          QuizScreen.routeName: (_) => const QuizScreen(),
          ShopScreen.routeName: (_) => const ShopScreen(),
          AchievementsScreen.routeName: (_) => const AchievementsScreen(),

          // FIX: вернуть /levels, иначе CityScreen не откроет уровни -> Quiz тоже не откроется
          LevelScreen.routeName: (_) => const LevelScreen(),

          AppRoutes.createCharacter: (_) => const cc.CreateCharacterScreen(),
        },
        // FIX #4/#5: Use AnimationRoutes for consistent transitions
        onGenerateRoute: (settings) {
          switch (settings.name) {
            case AppRoutes.login:
              return AnimationRoutes.fade(page: const LoginScreen(), settings: settings);

            case AppRoutes.register:
              final initialEmail = settings.arguments is String ? settings.arguments as String : null;
              return AnimationRoutes.fade(page: reg.RegistrationScreen(initialEmail: initialEmail), settings: settings);

            case AppRoutes.createCharacter:
              return AnimationRoutes.fade(page: const cc.CreateCharacterScreen(), settings: settings);

            case AppRoutes.home:
              return AnimationRoutes.fade(
                page: home.HomeScreen(deps: HomeDepsImpl()),
                settings: settings,
              );

            case AppRoutes.settings:
              return AnimationRoutes.fadeSlide(page: const SettingsScreen(), settings: settings);

            case AppRoutes.shop:
              return AnimationRoutes.fadeSlide(page: const ShopScreen(), settings: settings);

            case AppRoutes.achievements:
              return AnimationRoutes.fadeSlide(page: const AchievementsScreen(), settings: settings);

            case AppRoutes.profile:
              return AnimationRoutes.fadeSlide(
                page: prof.ProfileScreen(deps: ProfileDepsImpl()),
                settings: settings,
              );

            case AppRoutes.roleSkillTree:
              return AnimationRoutes.fadeSlide(page: const RoleSkillTreeScreen(), settings: settings);

            case AppRoutes.countryStats:
              final countryId = settings.arguments is String ? settings.arguments as String : null;
              return AnimationRoutes.fadeSlide(
                page: _StubScreen(title: 'Country Stats', subtitle: countryId),
                settings: settings,
              );

            case AppRoutes.collections:
              return AnimationRoutes.fadeSlide(page: const _StubScreen(title: 'Collections'), settings: settings);

            case AppRoutes.city:
              final args = settings.arguments is home.CityScreenArgs ? settings.arguments as home.CityScreenArgs : null;
              return AnimationRoutes.cardToTopArea(
                page: _StubScreen(
                  title: 'City',
                  subtitle: args == null
                      ? null
                      : 'countryId=${args.countryId}\ncountryName=${args.countryName}',
                ),
                settings: settings,
              );

            // SAFETY: если где-то навигация не через routes-map
            case LevelScreen.routeName:
              return AnimationRoutes.cardToTopArea(page: const LevelScreen(), settings: settings);

            case QuizScreen.routeName:
              return AnimationRoutes.levelToQuiz(page: const QuizScreen(), settings: settings);

            default:
              return AnimationRoutes.fadeSlide(
                page: _StubScreen(title: 'Not Found', subtitle: settings.name),
                settings: settings,
              );
          }
        },
      ),
      ), // _AppContainerCapture
    );
  }
}

/// Captures ProviderContainer so ProfileDepsImpl can read AppState.
class _AppContainerCapture extends ConsumerWidget {
  final Widget child;
  const _AppContainerCapture({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _globalContainer = ProviderScope.containerOf(context);
    return child;
  }
}

class HomeDepsImpl implements home.HomeScreenDeps {
  @override
  void openSettings(BuildContext c) => Navigator.of(c).pushNamed(AppRoutes.settings);

  @override
  void openShop(BuildContext c, {String? focusTab}) =>
      Navigator.of(c).pushNamed(AppRoutes.shop, arguments: focusTab);

  @override
  void openAchievements(BuildContext c) => Navigator.of(c).pushNamed(AppRoutes.achievements);

  @override
  void openProfile(BuildContext c) => Navigator.of(c).pushNamed(AppRoutes.profile);

  @override
  void openCityScreen(BuildContext c, home.CityScreenArgs args) {
    Navigator.of(c).push(
      AnimationRoutes.cardToTopArea(
        page: const CityScreen(),
        settings: RouteSettings(name: CityScreen.routeName, arguments: args),
      ),
    );
  }
}

// FIX #14: Removed dead appStateProvider function.
// The real provider is the Riverpod appStateProvider from core/app_state.dart.

/// Global container reference — set by the ProviderScope in QuizApp.build.
ProviderContainer? _globalContainer;

class ProfileDepsImpl implements prof.ProfileScreenDeps {
  @override
  AppState get appState {
    return _globalContainer?.read(appStateProvider) ?? AppState.idle;
  }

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
      Navigator.of(context).pushNamed(AppRoutes.countryStats, arguments: countryId);

  @override
  void openCollections(BuildContext context) =>
      Navigator.of(context).pushNamed(AppRoutes.collections);

  @override
  void openEditProfile(BuildContext context) =>
      Navigator.of(context).pushNamed(AppRoutes.createCharacter, arguments: {'edit': true});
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
final SettingsApplier Function() settingsApplierProvider = () => _NoopSettingsApplier();

enum AuthKind { guest, linkedLocal, linked, none }

abstract class AuthFacade {
  Future<AuthKind> getAuthKind();
  Future<void> signOut();
  Future<void> linkOAuth(String provider /* google|apple */);
}

class _LocalOnlyAuthFacade implements AuthFacade {
  final SecureSessionStore _sessionStore = const SecureSessionStore();

  @override
  Future<AuthKind> getAuthKind() async {
    final raw = await _sessionStore.readSessionJson();
    if (raw == null || raw.isEmpty) return AuthKind.none;

    try {
      final decoded = jsonDecode(raw);
      final session = (decoded is Map && decoded['session'] is Map) ? decoded['session'] as Map : null;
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
    await _sessionStore.deleteSession();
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
