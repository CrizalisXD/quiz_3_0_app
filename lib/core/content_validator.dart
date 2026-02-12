// Content validation at startup.
// Checks that required assets exist and JSON question banks are valid.
// Reports issues in debug mode and collects a diagnostic summary.

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

class ContentValidationResult {
  final List<String> warnings;
  final List<String> errors;
  final int countriesChecked;
  final int totalQuestionsFound;

  ContentValidationResult({
    required this.warnings,
    required this.errors,
    required this.countriesChecked,
    required this.totalQuestionsFound,
  });

  bool get hasErrors => errors.isNotEmpty;
  bool get hasWarnings => warnings.isNotEmpty;
  bool get isClean => errors.isEmpty && warnings.isEmpty;

  @override
  String toString() {
    final buf = StringBuffer('[ContentValidation]');
    buf.write(' countries=$countriesChecked, questions=$totalQuestionsFound');
    if (errors.isNotEmpty) buf.write(', ERRORS=${errors.length}');
    if (warnings.isNotEmpty) buf.write(', warnings=${warnings.length}');
    return buf.toString();
  }
}

class ContentValidator {
  ContentValidator._();

  /// Known countries with expected question banks.
  static const _countries = ['japan'];

  /// Validate content assets at startup.
  static Future<ContentValidationResult> validate() async {
    final warnings = <String>[];
    final errors = <String>[];
    int countriesOk = 0;
    int totalQuestions = 0;

    for (final country in _countries) {
      try {
        final path = 'assets/content/question_bank/$country.json';
        final raw = await rootBundle.loadString(path);
        final data = jsonDecode(raw);

        if (data is! Map) {
          errors.add('$country.json: root is not a Map');
          continue;
        }

        final questions = data['questions'];
        if (questions is! List || questions.isEmpty) {
          errors.add('$country.json: missing or empty "questions" array');
          continue;
        }

        int countryQCount = 0;
        for (int i = 0; i < questions.length; i++) {
          final q = questions[i];
          if (q is! Map) {
            warnings.add('$country.json: questions[$i] is not a Map');
            continue;
          }

          // Check required fields (support both 'prompt' and 'question' keys)
          final prompt = q['prompt'] ?? q['question'];
          final answers = q['answers'];
          final questionId = q['questionId'] ?? q['id'];

          if (prompt == null || prompt.toString().trim().isEmpty) {
            warnings.add('$country.json: questions[$i] missing prompt/question');
          }
          if (questionId == null) {
            warnings.add('$country.json: questions[$i] missing questionId/id');
          }
          if (answers is! List || answers.length < 4) {
            warnings.add('$country.json: questions[$i] has <4 answers');
            continue;
          }

          // Ensure exactly one correct answer
          final correctCount = answers.where((a) {
            if (a is Map) return a['correct'] == true;
            return false;
          }).length;

          if (correctCount == 0) {
            errors.add('$country.json: questions[$i] has no correct answer');
          } else if (correctCount > 1) {
            warnings.add('$country.json: questions[$i] has $correctCount correct answers');
          }

          countryQCount++;
        }

        if (countryQCount < 10) {
          warnings.add('$country.json: only $countryQCount valid questions (need ≥10 per level)');
        }

        totalQuestions += countryQCount;
        countriesOk++;
      } catch (e) {
        // File not found or parse error
        errors.add('$country.json: ${e.runtimeType} — $e');
      }
    }

    // Check backgrounds
    for (final country in _countries) {
      try {
        await rootBundle.load('assets/bg/quiz/background_$country.png');
      } catch (_) {
        warnings.add('Missing quiz background: background_$country.png');
      }
    }

    final result = ContentValidationResult(
      warnings: warnings,
      errors: errors,
      countriesChecked: countriesOk,
      totalQuestionsFound: totalQuestions,
    );

    if (kDebugMode) {
      debugPrint(result.toString());
      for (final e in errors) {
        debugPrint('  [ERROR] $e');
      }
      for (final w in warnings) {
        debugPrint('  [WARN] $w');
      }
    }

    return result;
  }
}
