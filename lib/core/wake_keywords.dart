// What is this file for?
// Holds the BPE token lines for the wake names offered in Settings, plus the
// three sensitivity levels. The tokens were produced by the official
// `sherpa-onnx-cli text2token --tokens-type bpe` tool using this model's own
// tokens.txt and bpe.model, so no guessing happens on the device.

/// One choice in the wake-name setting.
enum WakeSensitivity { low, medium, high }

/// Details of one sensitivity level: boosting score and trigger threshold.
class WakeSensitivityLevel {
  const WakeSensitivityLevel(this.score, this.threshold);

  /// Score added to each keyword token during beam search.
  final double score;

  /// Minimum acoustic probability before a keyword is accepted.
  final double threshold;
}

/// Low is strict, High is eager. Medium is the tested default.
const Map<WakeSensitivity, WakeSensitivityLevel> wakeSensitivityLevels = {
  WakeSensitivity.low: WakeSensitivityLevel(1.5, 0.40),
  WakeSensitivity.medium: WakeSensitivityLevel(3.0, 0.25),
  WakeSensitivity.high: WakeSensitivityLevel(4.5, 0.12),
};

/// Wake names the user can choose in Settings.
const List<String> wakeNameOptions = ['Hey Jinn', 'Hello Jinn', 'OK Jinn'];

/// Short file values for those names.
const Map<String, String> wakeNameValues = {
  'Hey Jinn': 'hey_jinn',
  'Hello Jinn': 'hello_jinn',
  'OK Jinn': 'ok_jinn',
};

/// Human-readable mishearing variants, one per chosen name.
const Map<String, List<String>> wakeVariantWords = {
  'Hey Jinn': ['hey jinn', 'hey gin', 'hey jin', 'hey djinn', 'hey jeen'],
  'Hello Jinn': [
    'hello jinn',
    'hello gin',
    'hello jin',
    'hello djinn',
    'hello jeen',
  ],
  'OK Jinn': ['ok jinn', 'ok gin', 'ok jin', 'ok djinn', 'ok jeen'],
};

/// BPE tokens produced by the official text2token tool for each variant.
/// The marker "▁" is U+2581, the model's word boundary.
const Map<String, List<String>> wakeVariantTokens = {
  'hey jinn': ['▁HE Y ▁ J IN N'],
  'hey gin': ['▁HE Y ▁G IN'],
  'hey jin': ['▁HE Y ▁ J IN'],
  'hey djinn': ['▁HE Y ▁ D J IN N'],
  'hey jeen': ['▁HE Y ▁JE EN'],
  'hello jinn': ['▁HE LL O ▁ J IN N'],
  'hello gin': ['▁HE LL O ▁G IN'],
  'hello jin': ['▁HE LL O ▁ J IN'],
  'hello djinn': ['▁HE LL O ▁ D J IN N'],
  'hello jeen': ['▁HE LL O ▁JE EN'],
  'ok jinn': ['▁O K ▁ J IN N'],
  'ok gin': ['▁O K ▁G IN'],
  'ok jin': ['▁O K ▁ J IN'],
  'ok djinn': ['▁O K ▁ D J IN N'],
  'ok jeen': ['▁O K ▁JE EN'],
};

/// Builds the keyword lines for one chosen name and sensitivity.
List<String> buildWakeKeywordLines(String name, WakeSensitivity sensitivity) {
  final level = wakeSensitivityLevels[sensitivity]!;
  final variants = wakeVariantWords[name] ?? wakeVariantWords['Hey Jinn']!;
  final lines = <String>[];
  for (final variant in variants) {
    for (final tokens in wakeVariantTokens[variant] ?? const <String>[]) {
      lines.add('$tokens :${level.score} #${level.threshold}');
    }
  }
  return lines;
}

/// Finds a wake name from its saved short value.
String wakeNameFromValue(String value) {
  for (final entry in wakeNameValues.entries) {
    if (entry.value == value) return entry.key;
  }
  return 'Hey Jinn';
}
