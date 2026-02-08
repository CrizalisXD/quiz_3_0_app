import 'dart:convert';

import 'package:bcrypt/bcrypt.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/secure_session_store.dart';

/// =======================
/// ROUTES
/// =======================
class AppRoutes {
  static const login = '/login';
  static const register = '/register';
  static const createCharacter = '/create-character';
  static const home = '/home';
}

/// =======================
/// DATA
/// =======================
class LocalAccountEntry {
  final String email; // normalized lower-case
  final String passHash; // bcrypt hash (legacy: sha256(salt:password))
  final String salt;
  final int createdAtMs;

  const LocalAccountEntry({
    required this.email,
    required this.passHash,
    required this.salt,
    required this.createdAtMs,
  });

  Map<String, dynamic> toJson() => {
        'email': email,
        'passHash': passHash,
        'salt': salt,
        'createdAt': createdAtMs,
      };

  static LocalAccountEntry? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final email = m['email'];
    final passHash = m['passHash'];
    final salt = m['salt'];
    final createdAt = m['createdAt'];
    if (email is! String || passHash is! String || createdAt is! int) return null;
    return LocalAccountEntry(
      email: email,
      passHash: passHash,
      salt: salt is String ? salt : '',
      createdAtMs: createdAt,
    );
  }

  LocalAccountEntry copyWith({
    String? passHash,
    String? salt,
  }) {
    return LocalAccountEntry(
      email: email,
      passHash: passHash ?? this.passHash,
      salt: salt ?? this.salt,
      createdAtMs: createdAtMs,
    );
  }
}

class SessionModel {
  final String accountType; // guest | linked_local
  final String localProfileId;
  final String? guestLocalId;
  final String? serverUserId;
  final String authProvider; // none | email_local
  final String? accessToken; // null в local-only
  final String? refreshToken;
  final int? tokenExpiresAt;
  final int lastLoginAt;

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
      };
}

/// =======================
/// LOCAL DB
/// =======================
class LocalAuthDb {
  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();
  final SecureSessionStore _sessionStore = const SecureSessionStore();

  Future<List<LocalAccountEntry>> readAccounts() async {
    final p = await _prefs;
    final s = p.getString(StorageKeys.accountsJson);
    if (s == null || s.isEmpty) return [];
    try {
      final raw = jsonDecode(s);
      if (raw is! List) return [];
      return raw.map(LocalAccountEntry.fromJson).whereType<LocalAccountEntry>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> writeAccounts(List<LocalAccountEntry> accounts) async {
    final p = await _prefs;
    await p.setString(
      StorageKeys.accountsJson,
      jsonEncode(accounts.map((e) => e.toJson()).toList()),
    );
  }

  Future<bool> emailExists(String normalizedEmail) async {
    final list = await readAccounts();
    return list.any((e) => e.email == normalizedEmail);
  }

  Future<void> addAccount(LocalAccountEntry entry) async {
    final list = await readAccounts();
    list.add(entry);
    await writeAccounts(list);
  }

  Future<LocalAccountEntry?> findAccount(String normalizedEmail) async {
    final list = await readAccounts();
    for (final entry in list) {
      if (entry.email == normalizedEmail) return entry;
    }
    return null;
  }

  Future<void> updateAccount(LocalAccountEntry entry) async {
    final list = await readAccounts();
    for (int i = 0; i < list.length; i++) {
      if (list[i].email == entry.email) {
        list[i] = entry;
        await writeAccounts(list);
        return;
      }
    }
  }

  Future<void> writeSession(SessionModel session) async {
    await _sessionStore.writeSessionJson(jsonEncode({'session': session.toJson()}));
  }

  Future<void> ensureProfileSnapshotInitialized() async {
    final p = await _prefs;
    final existing = p.getString(StorageKeys.profileSnapshotJson);
    if (existing != null && existing.isNotEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final snapshot = {
      'profileSnapshot': {
        'schemaVersion': 1,
        'character': {},
        'economy': {'gold': 0, 'gems': 0},
        'energy': {'current': 10, 'max': 10, 'regenRateSec': 1200, 'lastUpdateAt': now},
        'progress': {},
        'roleProgress': {},
        'achievements': {},
      }
    };

    await p.setString(StorageKeys.profileSnapshotJson, jsonEncode(snapshot));
  }
}

String _sha256(String s) => sha256.convert(utf8.encode(s)).toString();

/// =======================
/// UI
/// =======================
enum RegisterUiState { idle, loading }

enum _RegistrationRedirect { createCharacter }

class RegistrationViewState {
  final RegisterUiState uiState;
  final String email;
  final String password;
  final String repeat;
  final String? emailError;
  final String? passError;
  final String? repeatError;
  final String? topError;
  final bool obscure1;
  final bool obscure2;

  const RegistrationViewState({
    this.uiState = RegisterUiState.idle,
    this.email = '',
    this.password = '',
    this.repeat = '',
    this.emailError,
    this.passError,
    this.repeatError,
    this.topError,
    this.obscure1 = true,
    this.obscure2 = true,
  });

  bool get busy => uiState == RegisterUiState.loading;

  bool get canSubmit {
    final emailOk = _isValidEmail(email);
    final passOk = _isStrongEnoughPassword(password);
    return !busy && email.isNotEmpty && emailOk && password.isNotEmpty && passOk && repeat == password;
  }

  RegistrationViewState copyWith({
    RegisterUiState? uiState,
    String? email,
    String? password,
    String? repeat,
    String? emailError,
    String? passError,
    String? repeatError,
    String? topError,
    bool? obscure1,
    bool? obscure2,
  }) {
    return RegistrationViewState(
      uiState: uiState ?? this.uiState,
      email: email ?? this.email,
      password: password ?? this.password,
      repeat: repeat ?? this.repeat,
      emailError: emailError,
      passError: passError,
      repeatError: repeatError,
      topError: topError,
      obscure1: obscure1 ?? this.obscure1,
      obscure2: obscure2 ?? this.obscure2,
    );
  }

  static bool _isValidEmail(String s) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s);

  static bool _isStrongEnoughPassword(String s) {
    if (s.length < 8) return false;
    return RegExp(r'[A-Za-z]').hasMatch(s) && RegExp(r'\d').hasMatch(s);
  }
}

class RegistrationController extends StateNotifier<RegistrationViewState> {
  final LocalAuthDb _db;

  RegistrationController({required LocalAuthDb db})
      : _db = db,
        super(const RegistrationViewState());

  void setEmail(String v) {
    state = state.copyWith(email: v.trim().toLowerCase());
    _revalidate();
  }

  void setPassword(String v) {
    state = state.copyWith(password: v);
    _revalidate();
  }

  void setRepeat(String v) {
    state = state.copyWith(repeat: v);
    _revalidate();
  }

  void toggleObscure1() => state = state.copyWith(obscure1: !state.obscure1);
  void toggleObscure2() => state = state.copyWith(obscure2: !state.obscure2);

  void _revalidate() {
    if (state.busy) return;
    final emailOk = RegistrationViewState._isValidEmail(state.email);
    final passOk = RegistrationViewState._isStrongEnoughPassword(state.password);
    final repOk = state.repeat.isNotEmpty && state.repeat == state.password;

    state = state.copyWith(
      topError: null,
      emailError: (state.email.isEmpty || emailOk) ? null : 'Введите корректный email',
      passError: (state.password.isEmpty || passOk) ? null : 'Пароль: минимум 8 символов, буквы и цифры',
      repeatError: (state.repeat.isEmpty || repOk) ? null : 'Пароли не совпадают',
    );
  }

  Future<_RegistrationRedirect?> submit() async {
    if (!state.canSubmit) return null;
    state = state.copyWith(
      uiState: RegisterUiState.loading,
      topError: null,
      emailError: null,
      passError: null,
      repeatError: null,
    );

    try {
      final exists = await _db.emailExists(state.email);
      if (exists) {
        state = state.copyWith(
          uiState: RegisterUiState.idle,
          emailError: 'Почта уже зарегистрирована',
        );
        return null;
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final passHash = BCrypt.hashpw(state.password, BCrypt.gensalt());

      await _db.addAccount(LocalAccountEntry(
        email: state.email,
        passHash: passHash,
        salt: '',
        createdAtMs: now,
      ));

      final localProfileId = 'lp_${_sha256('${state.email}:$now').substring(0, 12)}';

      await _db.writeSession(SessionModel(
        accountType: 'linked_local',
        localProfileId: localProfileId,
        guestLocalId: null,
        serverUserId: null,
        authProvider: 'email_local',
        accessToken: null,
        refreshToken: null,
        tokenExpiresAt: null,
        lastLoginAt: now,
      ));

      await _db.ensureProfileSnapshotInitialized();
      state = state.copyWith(uiState: RegisterUiState.idle);
      return _RegistrationRedirect.createCharacter;
    } catch (e, st) {
      debugPrint('Registration failed: $e');
      debugPrintStack(stackTrace: st);
      state = state.copyWith(
        uiState: RegisterUiState.idle,
        topError: 'Ошибка регистрации. Попробуйте ещё раз.',
      );
      return null;
    }
  }
}

final registrationControllerProvider =
    StateNotifierProvider<RegistrationController, RegistrationViewState>((ref) {
  return RegistrationController(db: LocalAuthDb());
});

class RegistrationScreen extends ConsumerStatefulWidget {
  final String? initialEmail;
  const RegistrationScreen({super.key, this.initialEmail});

  @override
  ConsumerState<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends ConsumerState<RegistrationScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initial = widget.initialEmail?.trim();
    if (initial != null && initial.isNotEmpty) {
      _email.text = initial;
      ref.read(registrationControllerProvider.notifier).setEmail(initial);
    }

    _email.addListener(() => ref.read(registrationControllerProvider.notifier).setEmail(_email.text));
    _password.addListener(() => ref.read(registrationControllerProvider.notifier).setPassword(_password.text));
    _repeat.addListener(() => ref.read(registrationControllerProvider.notifier).setRepeat(_repeat.text));
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _onSubmit() async {
    final redirect = await ref.read(registrationControllerProvider.notifier).submit();
    if (!mounted || redirect == null) return;
    Navigator.of(context).pushNamedAndRemoveUntil(AppRoutes.createCharacter, (r) => false);
  }

  void _goLogin() {
    final vm = ref.read(registrationControllerProvider);
    if (vm.busy) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(registrationControllerProvider);
    final ctrl = ref.read(registrationControllerProvider.notifier);
    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: _Card(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Регистрация', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
                    const SizedBox(height: 10),
                    if (vm.topError != null) ...[
                      _InfoText(vm.topError!),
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
                      obscure: vm.obscure1,
                      errorText: vm.passError,
                      suffix: IconButton(
                        onPressed: vm.busy ? null : ctrl.toggleObscure1,
                        icon: Icon(vm.obscure1 ? Icons.visibility_off : Icons.visibility, color: Colors.white70),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _Field(
                      label: 'Повторить пароль',
                      controller: _repeat,
                      enabled: !vm.busy,
                      obscure: vm.obscure2,
                      errorText: vm.repeatError,
                      suffix: IconButton(
                        onPressed: vm.busy ? null : ctrl.toggleObscure2,
                        icon: Icon(vm.obscure2 ? Icons.visibility_off : Icons.visibility, color: Colors.white70),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _PrimaryButton(
                      text: vm.busy ? 'Создаём…' : 'Создать аккаунт',
                      onTap: vm.canSubmit ? _onSubmit : null,
                    ),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: vm.busy ? null : _goLogin,
                      child: const Text(
                        'Уже есть аккаунт? Войти',
                        style: TextStyle(
                          color: Color(0xFFB9A6FF),
                          fontWeight: FontWeight.w800,
                          decoration: TextDecoration.underline,
                          decorationColor: Color(0xFFB9A6FF),
                        ),
                      ),
                    ),
                    if (vm.busy) ...[
                      const SizedBox(height: 14),
                      const _InlineLoader(text: 'Проверяем и создаём аккаунт…'),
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
        boxShadow: const [BoxShadow(blurRadius: 18, offset: Offset(0, 10), color: Color(0x66000000))],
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
      child: Text(text, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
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
          Text(errorText!, style: const TextStyle(color: Color(0xFFFF6B6B), fontWeight: FontWeight.w700)),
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
            gradient: const LinearGradient(colors: [Color(0xFFB9A6FF), Color(0xFF7F5CFF)]),
            boxShadow: const [BoxShadow(blurRadius: 18, offset: Offset(0, 10), color: Color(0x33000000))],
          ),
          child: Center(
            child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
          ),
        ),
      ),
    );
  }
}

class _InlineLoader extends StatelessWidget {
  final String text;
  const _InlineLoader({required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 10),
        Text(text, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
      ],
    );
  }
}