import 'dart:math' as math;

enum SpellingCharStatus { correct, wrong, extra, missing }

class SpellingCharCell {
  const SpellingCharCell({required this.char, required this.status});

  final String char;
  final SpellingCharStatus status;
}

class SpellingEvalResult {
  const SpellingEvalResult({
    required this.isCorrect,
    required this.normalizedInput,
    required this.normalizedTarget,
    required this.inputCells,
    required this.targetCells,
  });

  final bool isCorrect;
  final String normalizedInput;
  final String normalizedTarget;

  /// Character-by-character alignment of what the user typed
  /// (`correct`, `wrong`, or `extra`).
  final List<SpellingCharCell> inputCells;

  /// Character-by-character alignment of the standard spelling
  /// (`correct`, `wrong`, or `missing`).
  final List<SpellingCharCell> targetCells;
}

/// Normalizes user spelling input for fair comparison: trims leading/trailing
/// whitespace and collapses repeated internal spaces.
String normalizeSpellingInput(String raw) {
  return raw.trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// Evaluates [input] against [target] (case-insensitive) and produces an
/// optimal Levenshtein character alignment so insertions/deletions do not shift
/// all subsequent letters red.
SpellingEvalResult evaluateSpelling(String input, String target) {
  final normInput = normalizeSpellingInput(input);
  final normTarget = normalizeSpellingInput(target);

  final a = normInput.toLowerCase();
  final b = normTarget.toLowerCase();

  if (a == b && b.isNotEmpty) {
    return SpellingEvalResult(
      isCorrect: true,
      normalizedInput: normInput,
      normalizedTarget: normTarget,
      inputCells: [
        for (var i = 0; i < normInput.length; i++)
          SpellingCharCell(
            char: normInput[i],
            status: SpellingCharStatus.correct,
          ),
      ],
      targetCells: [
        for (var i = 0; i < normTarget.length; i++)
          SpellingCharCell(
            char: normTarget[i],
            status: SpellingCharStatus.correct,
          ),
      ],
    );
  }

  final m = a.length;
  final n = b.length;
  final dp = List<List<int>>.generate(
    m + 1,
    (_) => List<int>.filled(n + 1, 0),
    growable: false,
  );
  for (var i = 0; i <= m; i++) {
    dp[i][0] = i;
  }
  for (var j = 0; j <= n; j++) {
    dp[0][j] = j;
  }
  for (var i = 1; i <= m; i++) {
    for (var j = 1; j <= n; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      dp[i][j] = math.min(
        dp[i - 1][j - 1] + cost,
        math.min(dp[i - 1][j] + 1, dp[i][j - 1] + 1),
      );
    }
  }

  final inputRev = <SpellingCharCell>[];
  final targetRev = <SpellingCharCell>[];
  var i = m;
  var j = n;
  while (i > 0 || j > 0) {
    if (i > 0 && j > 0 && a[i - 1] == b[j - 1] && dp[i][j] == dp[i - 1][j - 1]) {
      inputRev.add(
        SpellingCharCell(
          char: normInput[i - 1],
          status: SpellingCharStatus.correct,
        ),
      );
      targetRev.add(
        SpellingCharCell(
          char: normTarget[j - 1],
          status: SpellingCharStatus.correct,
        ),
      );
      i--;
      j--;
    } else if (i > 0 && j > 0 && dp[i][j] == dp[i - 1][j - 1] + 1) {
      inputRev.add(
        SpellingCharCell(
          char: normInput[i - 1],
          status: SpellingCharStatus.wrong,
        ),
      );
      targetRev.add(
        SpellingCharCell(
          char: normTarget[j - 1],
          status: SpellingCharStatus.wrong,
        ),
      );
      i--;
      j--;
    } else if (i > 0 && dp[i][j] == dp[i - 1][j] + 1) {
      inputRev.add(
        SpellingCharCell(
          char: normInput[i - 1],
          status: SpellingCharStatus.extra,
        ),
      );
      i--;
    } else {
      targetRev.add(
        SpellingCharCell(
          char: normTarget[j - 1],
          status: SpellingCharStatus.missing,
        ),
      );
      j--;
    }
  }

  return SpellingEvalResult(
    isCorrect: false,
    normalizedInput: normInput,
    normalizedTarget: normTarget,
    inputCells: inputRev.reversed.toList(growable: false),
    targetCells: targetRev.reversed.toList(growable: false),
  );
}

/// Replaces occurrences of [spelling] (and common English inflections when an
/// exact word match is not present) inside [sentence] with a clean blank.
String maskWordInSentence(String sentence, String spelling) {
  final trimmed = spelling.trim();
  if (sentence.isEmpty || trimmed.isEmpty) return sentence;

  const blank = '______';
  final escaped = RegExp.escape(trimmed);

  // 1. Exact word / phrase boundary match (case-insensitive)
  final exactPattern = RegExp(
    r'(?<![A-Za-z])' + escaped + r'(?![A-Za-z])',
    caseSensitive: false,
  );
  if (exactPattern.hasMatch(sentence)) {
    return sentence.replaceAll(exactPattern, blank);
  }

  // 2. Common English inflection match (e.g., plural, -ed, -ing, -er, -ly, y->ies)
  if (!trimmed.contains(' ') && trimmed.length >= 3) {
    final stem = trimmed.endsWith('e') || trimmed.endsWith('y')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
    final stemEscaped = RegExp.escape(stem);
    final inflectedPattern = RegExp(
      r'(?<![A-Za-z])' + stemEscaped + r'[A-Za-z]{0,5}(?![A-Za-z])',
      caseSensitive: false,
    );
    if (inflectedPattern.hasMatch(sentence)) {
      return sentence.replaceAll(inflectedPattern, blank);
    }
  }

  // 3. Fallback substring match
  final subPattern = RegExp(escaped, caseSensitive: false);
  if (subPattern.hasMatch(sentence)) {
    return sentence.replaceAll(subPattern, blank);
  }

  return sentence;
}
