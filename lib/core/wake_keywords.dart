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

/// Low is strict, High is eager. Medium is a little more eager than the
/// original tested values: misses hurt more than an occasional false alarm,
/// and the solo-name line below stays deliberately stricter than the rest.
const Map<WakeSensitivity, WakeSensitivityLevel> wakeSensitivityLevels = {
  WakeSensitivity.low: WakeSensitivityLevel(1.5, 0.40),
  WakeSensitivity.medium: WakeSensitivityLevel(3.5, 0.20),
  WakeSensitivity.high: WakeSensitivityLevel(5.0, 0.10),
};

/// Wake names the user can choose in Settings.
const List<String> wakeNameOptions = ['Hey Jinn', 'Hello Jinn', 'OK Jinn'];

/// Short file values for those names.
const Map<String, String> wakeNameValues = {
  'Hey Jinn': 'hey_jinn',
  'Hello Jinn': 'hello_jinn',
  'OK Jinn': 'ok_jinn',
};

/// Human-readable mishearing variants, one per chosen name. "gen" covers
/// the common pronunciation of Jinn as "jen", and "hay" the common
/// mishearing of "hey"; both segment like the verified gin variants.
const Map<String, List<String>> wakeVariantWords = {
  'Hey Jinn': [
    'hey jinn',
    'hey gin',
    'hey jin',
    'hey djinn',
    'hey jeen',
    'hey gen',
    'hay jinn',
  ],
  'Hello Jinn': [
    'hello jinn',
    'hello gin',
    'hello jin',
    'hello djinn',
    'hello jeen',
    'hello gen',
  ],
  'OK Jinn': ['ok jinn', 'ok gin', 'ok jin', 'ok djinn', 'ok jeen', 'ok gen'],
};

/// BPE tokens produced by the official text2token tool for each variant.
/// The marker "▁" is U+2581, the model's word boundary.
const Map<String, List<String>> wakeVariantTokens = {
  'hey jinn': ['▁HE Y ▁ J IN N'],
  'hey gin': ['▁HE Y ▁G IN'],
  'hey jin': ['▁HE Y ▁ J IN'],
  'hey djinn': ['▁HE Y ▁ D J IN N'],
  'hey jeen': ['▁HE Y ▁JE EN'],
  'hey gen': ['▁HE Y ▁G EN'],
  'hay jinn': ['▁HA Y ▁ J IN N'],
  'hello jinn': ['▁HE LL O ▁ J IN N'],
  'hello gin': ['▁HE LL O ▁G IN'],
  'hello jin': ['▁HE LL O ▁ J IN'],
  'hello djinn': ['▁HE LL O ▁ D J IN N'],
  'hello jeen': ['▁HE LL O ▁JE EN'],
  'hello gen': ['▁HE LL O ▁G EN'],
  'ok jinn': ['▁O K ▁ J IN N'],
  'ok gin': ['▁O K ▁G IN'],
  'ok jin': ['▁O K ▁ J IN'],
  'ok djinn': ['▁O K ▁ D J IN N'],
  'ok jeen': ['▁O K ▁JE EN'],
  'ok gen': ['▁O K ▁G EN'],
};

/// The chosen name spoken on its own. This catches the common case where
/// "hey" is swallowed by distance or noise and only "Jinn" arrives clearly.
/// It is used with a lower score and stricter threshold than any full name,
/// so ordinary conversation using similar sounds rarely triggers it.
const String wakeSoloJinnTokens = '\u2581 J IN N';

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
  // The bare name, deliberately less eager than a full wake phrase.
  final soloScore = level.score * 0.66;
  final soloThreshold = level.threshold + 0.15;
  lines.add(
    '$wakeSoloJinnTokens :${soloScore.toStringAsFixed(1)} '
    '#${soloThreshold.toStringAsFixed(2)}',
  );
  return lines;
}

/// Finds a wake name from its saved short value.
String wakeNameFromValue(String value) {
  for (final entry in wakeNameValues.entries) {
    if (entry.value == value) return entry.key;
  }
  return 'Hey Jinn';
}
