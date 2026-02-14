import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

class ValidationIssue {
  final String code;
  final String message;
  final String assetPath;
  final String? pointer;
  final String severity;

  const ValidationIssue({
    required this.code,
    required this.message,
    required this.assetPath,
    required this.severity,
    this.pointer,
  });

  @override
  String toString() {
    final p = pointer == null ? '' : ' @ $pointer';
    return '[$severity] $code: $message ($assetPath$p)';
  }
}

class ValidationReport {
  final List<ValidationIssue> issues;
  const ValidationReport(this.issues);

  bool get ok => issues.where((i) => i.severity == 'error').isEmpty;
  int get errorCount => issues.where((i) => i.severity == 'error').length;
  int get warningCount => issues.where((i) => i.severity == 'warning').length;

  String toPrettyString() {
    if (issues.isEmpty) return 'Validation OK (no issues)';
    final b = StringBuffer();
    b.writeln('Validation issues: errors=$errorCount warnings=$warningCount');
    for (final i in issues) {
      b.writeln(' - ${i.toString()}');
    }
    return b.toString();
  }
}

class AssetValidator {
  final AssetBundle bundle;
  AssetValidator({AssetBundle? bundle}) : bundle = bundle ?? rootBundle;

  Future<ValidationReport> validateAll({
    String? manifestPath,
    List<String>? levelAssetPaths,
    String skillTreePath = 'assets/skill_tree/role_skill_tree.json',
  }) async {
    final issues = <ValidationIssue>[];
    issues.addAll(await _validateSkillTree(skillTreePath));

    final levelPaths = await _resolveLevelPaths(
      manifestPath: manifestPath,
      levelAssetPaths: levelAssetPaths,
    );

    if (levelPaths.isEmpty && manifestPath != null) {
      // Только если явно указали манифест, но он пуст/не найден
      issues.add(ValidationIssue(
        code: 'MANIFEST_EMPTY',
        message: 'Не найден список уровней для проверки.',
        assetPath: manifestPath,
        severity: 'error',
      ));
      return ValidationReport(issues);
    }

    // Если ничего не передано — просто пропускаем проверку уровней (не ошибка)
    for (final p in levelPaths) {
      issues.addAll(await _validateQuizLevel(p));
    }
    return ValidationReport(issues);
  }

  Future<List<String>> _resolveLevelPaths({String? manifestPath, List<String>? levelAssetPaths}) async {
    if (manifestPath != null) {
      final raw = await _loadStringSafe(manifestPath);
      if (raw == null) return const [];
      final j = _decodeJsonSafe(raw);
      if (j is! Map<String, dynamic>) return const [];
      final levels = j['levels'];
      if (levels is List) return levels.whereType<String>().toList();
      return const [];
    }
    return levelAssetPaths ?? const [];
  }

  Future<String?> _loadStringSafe(String path) async {
    try {
      final s = await bundle.loadString(path);
      if (s.trim().isEmpty) return null;
      return s;
    } catch (_) {
      return null;
    }
  }

  dynamic _decodeJsonSafe(String raw) {
    try { return jsonDecode(raw); } catch (_) { return null; }
  }

  Future<List<ValidationIssue>> _validateSkillTree(String path) async {
    final issues = <ValidationIssue>[];
    final raw = await _loadStringSafe(path);
    if (raw == null) {
      issues.add(ValidationIssue(code: 'SKILLTREE_MISSING', message: 'Не удалось загрузить skill tree.', assetPath: path, severity: 'error'));
      return issues;
    }
    final j = _decodeJsonSafe(raw);
    if (j is! Map<String, dynamic>) {
      issues.add(_err(path, 'SKILLTREE_BAD_JSON', 'Skill tree не JSON-объект.', null));
    }
    return issues;
  }

  Future<List<ValidationIssue>> _validateQuizLevel(String path) async {
    final issues = <ValidationIssue>[];
    final raw = await _loadStringSafe(path);
    if (raw == null) {
      issues.add(_err(path, 'LEVEL_MISSING', 'Не удалось загрузить файл уровня.', null));
      return issues;
    }
    final j = _decodeJsonSafe(raw);
    List<dynamic>? questions;
    if (j is Map<String, dynamic>) {
      final q = j['questions'];
      if (q is List) questions = q;
    } else if (j is List) {
      questions = j;
    }
    if (questions == null) {
      issues.add(_err(path, 'LEVEL_BAD_SHAPE', 'Ожидается массив вопросов или объект с "questions".', null));
      return issues;
    }
    if (questions.isEmpty) {
      issues.add(_err(path, 'LEVEL_EMPTY', 'Уровень не содержит вопросов.', 'questions'));
    }
    return issues;
  }

  ValidationIssue _err(String path, String code, String msg, String? pointer) =>
      ValidationIssue(code: code, message: msg, assetPath: path, severity: 'error', pointer: pointer);
}

Future<void> runAssetValidationOrThrow({
  String? manifestPath,
  List<String>? levelAssetPaths,
  String skillTreePath = 'assets/skill_tree/role_skill_tree.json',
}) async {
  if (!kDebugMode) return;
  final validator = AssetValidator();
  final report = await validator.validateAll(
    manifestPath: manifestPath,
    levelAssetPaths: levelAssetPaths,
    skillTreePath: skillTreePath,
  );
  if (!report.ok) {
    throw StateError(report.toPrettyString());
  } else {
    // ignore: avoid_print
    print(report.toPrettyString());
  }
}
