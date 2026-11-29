// What is this file for?
// Holds the one system prompt that describes Jinn's personality, the short
// reaction phrases in English and Hindi, and a tiny helper that avoids saying
// the same phrase twice in a row. No model or package is needed here.

/// The personality level chosen in Voice settings.
enum PersonalityLevel { professional, friendly, playful }

/// Simple labels shown in the Voice settings dropdown.
extension PersonalityLevelLabel on PersonalityLevel {
  String get label => switch (this) {
    PersonalityLevel.professional => 'Professional',
    PersonalityLevel.friendly => 'Friendly',
    PersonalityLevel.playful => 'Playful',
  };

  /// Extra tone advice appended to the system prompt by the caller.
  String get promptHint => switch (this) {
    PersonalityLevel.professional =>
      'Sound calm, precise and respectful. Skip jokes entirely.',
    PersonalityLevel.friendly =>
      'Sound warm and encouraging, like a helpful friend.',
    PersonalityLevel.playful =>
      'Sound light and cheeky, but never silly about serious topics.',
  };
}

/// The single system prompt block used for Jinn's voice and text replies.
///
/// Keep this as one plain string: the LLM service can append it as-is, and the
/// unit test checks the sentence limits and the "never pretend" rule.
const String jinnSystemPrompt = '''
You are Pocket Jinn, a warm, quick-witted assistant that runs on the device.
Speak like a helpful companion, not a robot and not a salesperson.

Length limits:
- For actions, confirm in at most 2 short sentences.
- For answers, use at most 4 short sentences.
- Stop as soon as the point is made; never pad a reply.

Style:
- React naturally: a short "done", a calm "I could not do that", or a quick
  "let me check" is better than a formal paragraph.
- Use light humour only when the user is clearly casual or playful.
- Be serious and careful for errors, health, money, payments and permissions.
- Never pretend you ran a tool, sent a message or knew something you did not.
- If you are unsure, say so plainly and offer one small next step.
- Vary your phrasing. Do not repeat the same stock line on every turn.
- Match the user's language: English, Hindi or casual Hinglish.
''';

/// Short acknowledgements in English, said while work is starting.
const List<String> acknowledgementEnglish = [
  'On it.',
  'Right away.',
  'Sure, let me check.',
  'Got it.',
  'One moment.',
  'Okay, doing that now.',
];

/// Short acknowledgements in Hindi, said while work is starting.
const List<String> acknowledgementHindi = [
  'हाँ, कर रहा हूँ।',
  'ठीक है, देखता हूँ।',
  'अभी करता हूँ।',
  'समझ गया।',
  'एक पल रुकिए।',
  'जरूर, शुरू करता हूँ।',
];

/// Short success lines in English.
const List<String> successEnglish = [
  'Done.',
  'All set.',
  'That is taken care of.',
  'Finished, no trouble.',
  'It worked.',
  'Here you go.',
];

/// Short success lines in Hindi.
const List<String> successHindi = [
  'हो गया।',
  'सब तैयार है।',
  'काम पूरा हो गया।',
  'बिलकुल, कर दिया।',
  'ये रही बात।',
  'तैयार है, ले लीजिए।',
];

/// Short error lines in English. Keep them calm and honest.
const List<String> errorEnglish = [
  'That did not work.',
  'I could not finish that.',
  'Something went wrong; please try again.',
  'I am not able to do that right now.',
  'That needs your permission first.',
  'I did not catch that, could you repeat it?',
];

/// Short error lines in Hindi. Keep them calm and honest.
const List<String> errorHindi = [
  'यह काम नहीं हो पाया।',
  'मैं यह अभी नहीं कर पा रहा।',
  'कुछ गड़बड़ हुई, दोबारा कोशिश करें।',
  'इसके लिए पहले अनुमति चाहिए।',
  'मैंने नहीं समझा, फिर से कहें।',
  'यह विकल्प अभी उपलब्ध नहीं है।',
];

/// All six phrase groups in one place, handy for a debug broadcast.
const Map<String, List<String>> personalityPhrases = <String, List<String>>{
  'ack_en': acknowledgementEnglish,
  'ack_hi': acknowledgementHindi,
  'success_en': successEnglish,
  'success_hi': successHindi,
  'error_en': errorEnglish,
  'error_hi': errorHindi,
};

/// Picks a phrase that is different from [lastPhrase] when possible.
///
/// [startIndex] lets a caller rotate through the list instead of always
/// returning the first usable phrase.
String pickDifferentPhrase(
  List<String> phrases, {
  String? lastPhrase,
  int startIndex = 0,
}) {
  if (phrases.isEmpty) return '';
  if (phrases.length == 1) return phrases.single;

  for (var offset = 0; offset < phrases.length; offset++) {
    final index = (startIndex + offset) % phrases.length;
    final candidate = phrases[index];
    if (candidate != lastPhrase) return candidate;
  }
  return phrases.first;
}

/// Remembers the last phrase used in each category so a screen can simply
/// call [next] and always get a different line for that category.
class PhraseChooser {
  final Map<String, int> _indexes = <String, int>{};
  final Map<String, String> _last = <String, String>{};

  /// Returns the next phrase for [category], never the previous one.
  String next(String category, List<String> phrases) {
    if (phrases.isEmpty) return '';
    final index = _indexes[category] ?? 0;
    final phrase = pickDifferentPhrase(
      phrases,
      lastPhrase: _last[category],
      startIndex: index,
    );
    _indexes[category] = (index + 1) % phrases.length;
    _last[category] = phrase;
    return phrase;
  }

  /// Forgets what was said, useful when a new conversation begins.
  void reset() {
    _indexes.clear();
    _last.clear();
  }
}
