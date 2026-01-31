import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
/// STORAGE KEYS
/// =======================
class LocalKeys {
  static const sessionJson = 'localStorage.session';
  static const profileSnapshotJson = 'localStorage.profileSnapshot';

  /// List<{ email, passHash, salt, createdAt }>
  static const accountsJson = 'localStorage.accounts';
}

/// =======================
/// DATA
/// =======================
class LocalAccountEntry {
  final String email; // normalized lower-case
  final String passHash; // sha256(salt:password)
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
    final m = Map<String, dynamic>.from(raw as Map);
    final email = m['email'];
    final passHash = m['passHash'];
    final salt = m['salt'];
    final createdAt = m['createdAt'];
    if (email is! String || passHash is! String || salt is! String || createdAt is! int) return null;
    return LocalAccountEntry(email: email, passHash: passHash, salt: salt, createdAtMs: createdAt);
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

  Future<List<LocalAccountEntry>> readAccounts() async {
    final p = await _prefs;
    final s = p.getString(LocalKeys.accountsJson);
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
      LocalKeys.accountsJson,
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

  Future<void> writeSession(SessionModel session) async {
    final p = await _prefs;
    await p.setString(LocalKeys.sessionJson, jsonEncode({'session': session.toJson()}));
  }

  Future<void> ensureProfileSnapshotInitialized() async {
    final p = await _prefs;
    final existing = p.getString(LocalKeys.profileSnapshotJson);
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

    await p.setString(LocalKeys.profileSnapshotJson, jsonEncode(snapshot));
  }
}

/// =======================
/// UI
/// =======================
enum RegisterUiState { idle, loading }

class RegistrationScreen extends StatefulWidget {
  final String? initialEmail;
  const RegistrationScreen({super.key, this.initialEmail});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _db = LocalAuthDb();

  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();

  bool _obscure1 = true;
  bool _obscure2 = true;

  RegisterUiState _state = RegisterUiState.idle;

  String? _emailError;
  String? _passError;
  String? _repeatError;
  String? _topError;

  bool get _busy => _state == RegisterUiState.loading;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialEmail?.trim();
    if (initial != null && initial.isNotEmpty) _email.text = initial;

    _email.addListener(_revalidate);
    _password.addListener(_revalidate);
    _repeat.addListener(_revalidate);
    _revalidate();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  String _normalizeEmail(String s) => s.trim().toLowerCase();
  bool _isValidEmail(String s) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s);

  bool _isStrongEnoughPassword(String s) {
    if (s.length < 8) return false;
    return RegExp(r'[A-Za-z]').hasMatch(s) && RegExp(r'\d').hasMatch(s);
  }

  void _revalidate() {
    if (!mounted || _busy) return;

    final email = _normalizeEmail(_email.text);
    final pass = _password.text;
    final rep = _repeat.text;

    final emailOk = email.isNotEmpty && _isValidEmail(email);
    final passOk = pass.isNotEmpty && _isStrongEnoughPassword(pass);
    final repOk = rep.isNotEmpty && rep == pass;

    setState(() {
      _topError = null;
      _emailError = (email.isEmpty || emailOk) ? null : 'Введите корректный email';
      _passError = (pass.isEmpty || passOk) ? null : 'Пароль: минимум 8 символов, буквы и цифры';
      _repeatError = (rep.isEmpty || repOk) ? null : 'Пароли не совпадают';
    });
  }

  bool get _canSubmit {
    final email = _normalizeEmail(_email.text);
    final pass = _password.text;
    final rep = _repeat.text;

    return !_busy &&
        email.isNotEmpty &&
        _isValidEmail(email) &&
        pass.isNotEmpty &&
        _isStrongEnoughPassword(pass) &&
        rep == pass;
  }

  String _randomSalt() {
    final r = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(16, (_) => chars[r.nextInt(chars.length)]).join();
  }

  String _sha256(String s) => sha256.convert(utf8.encode(s)).toString();

  Future<void> _onSubmit() async {
    if (!_canSubmit) return;

    setState(() {
      _state = RegisterUiState.loading;
      _topError = null;
      _emailError = null;
      _passError = null;
      _repeatError = null;
    });

    final email = _normalizeEmail(_email.text);
    final pass = _password.text;

    try {
      final exists = await _db.emailExists(email);
      if (!mounted) return;

      if (exists) {
        setState(() {
          _state = RegisterUiState.idle;
          _emailError = 'Почта уже зарегистрирована';
        });
        return;
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final salt = _randomSalt();
      final passHash = _sha256('$salt:$pass');

      await _db.addAccount(LocalAccountEntry(
        email: email,
        passHash: passHash,
        salt: salt,
        createdAtMs: now,
      ));

      final localProfileId = 'lp_${_sha256('$email:$now').substring(0, 12)}';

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

      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil(AppRoutes.createCharacter, (r) => false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = RegisterUiState.idle;
        _topError = 'Ошибка регистрации. Попробуйте ещё раз.';
      });
    }
  }

  void _goLogin() {
    if (_busy) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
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
                    if (_topError != null) ...[
                      _InfoText(_topError!),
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
                      obscure: _obscure1,
                      errorText: _passError,
                      suffix: IconButton(
                        onPressed: _busy ? null : () => setState(() => _obscure1 = !_obscure1),
                        icon: Icon(_obscure1 ? Icons.visibility_off : Icons.visibility, color: Colors.white70),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _Field(
                      label: 'Повторить пароль',
                      controller: _repeat,
                      enabled: !_busy,
                      obscure: _obscure2,
                      errorText: _repeatError,
                      suffix: IconButton(
                        onPressed: _busy ? null : () => setState(() => _obscure2 = !_obscure2),
                        icon: Icon(_obscure2 ? Icons.visibility_off : Icons.visibility, color: Colors.white70),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _PrimaryButton(text: _busy ? 'Создаём…' : 'Создать аккаунт', onTap: _canSubmit ? _onSubmit : null),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: _busy ? null : _goLogin,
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
                    if (_busy) ...[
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