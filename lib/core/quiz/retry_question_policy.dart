import 'dart:math';

class RetryQuestionSelection<T> {
  final List<T> selected;
  final int newCount;

  const RetryQuestionSelection({
    required this.selected,
    required this.newCount,
  });
}

class RetryQuestionPolicy {
  RetryQuestionPolicy._();

  static RetryQuestionSelection<T> pick<T>({
    required List<T> preferredPool,
    required List<T> fullPool,
    required Set<String> blockedIds,
    required int questionCount,
    required int minNewCount,
    required int seed,
    required String Function(T item) idOf,
  }) {
    if (questionCount <= 0) {
      return RetryQuestionSelection<T>(selected: <T>[], newCount: 0);
    }

    final preferredUnique = _uniqueById(preferredPool, idOf);
    final fullUnique = _uniqueById(fullPool, idOf);

    final preferredNew = preferredUnique
        .where((q) => !blockedIds.contains(idOf(q)))
        .toList();
    final fullNew = fullUnique
        .where((q) => !blockedIds.contains(idOf(q)))
        .toList();

    if (preferredNew.length >= questionCount) {
      final selected = _pickDeterministic(preferredNew, seed, questionCount);
      return RetryQuestionSelection<T>(
        selected: selected,
        newCount: selected.length,
      );
    }

    if (fullNew.length >= questionCount) {
      final selected = _pickDeterministic(fullNew, seed, questionCount);
      return RetryQuestionSelection<T>(
        selected: selected,
        newCount: selected.length,
      );
    }

    final maxPossibleNew = min(questionCount, fullNew.length);
    final requiredNew = min(minNewCount, maxPossibleNew);

    final selected = <T>[];
    final selectedIds = <String>{};
    final newPicked = _pickDeterministic(fullNew, seed, requiredNew);
    for (final q in newPicked) {
      final id = idOf(q);
      if (selectedIds.add(id)) selected.add(q);
    }

    final fillCandidates = <T>[
      ...preferredUnique,
      ...fullUnique,
    ];
    final fillUnique = _uniqueById(fillCandidates, idOf)
        .where((q) => !selectedIds.contains(idOf(q)))
        .toList();
    final rest = _pickDeterministic(
      fillUnique,
      seed ^ 0x9E3779B9,
      questionCount - selected.length,
    );
    selected.addAll(rest);

    return RetryQuestionSelection<T>(
      selected: selected.take(questionCount).toList(),
      newCount: selected
          .where((q) => !blockedIds.contains(idOf(q)))
          .length
          .clamp(0, questionCount),
    );
  }

  static List<T> _pickDeterministic<T>(List<T> list, int seed, int n) {
    if (list.isEmpty || n <= 0) return <T>[];
    final r = Random(seed);
    final copy = List<T>.from(list);
    for (int i = copy.length - 1; i > 0; i--) {
      final j = r.nextInt(i + 1);
      final tmp = copy[i];
      copy[i] = copy[j];
      copy[j] = tmp;
    }
    return copy.take(n).toList();
  }

  static List<T> _uniqueById<T>(List<T> list, String Function(T item) idOf) {
    final seen = <String>{};
    final out = <T>[];
    for (final item in list) {
      final id = idOf(item);
      if (seen.add(id)) out.add(item);
    }
    return out;
  }
}
