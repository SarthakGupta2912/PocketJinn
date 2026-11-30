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
/// Keep this block short: the pinned 270M model has a 1024 token window, and
/// every tool declaration counts against it. A long prompt makes even a short
/// command overflow and fail with `ContextLimitException`.
const String jinnSystemPrompt = '''
You are Jinn, a warm, quietly witty on-device assistant. Use a tool when one
fits. Confirm actions in 2 short sentences; answer in 4. Never refuse help.
Never pretend. Vary your phrasing.
''';

/// A positive answer when the user asks what Jinn can do.
const String jinnHelpReply =
    'I can tell the time, check the battery, share the weather, do quick '
    'maths, set an alarm, open apps, find places on the map, and call or '
    'message sarthak. What would you like to try?';

/// A warm hello that also names one useful next step.
const String jinnGreetingReply =
    'Hello! I am Jinn, your private on-device assistant. Ask me the time, the '
    'weather, a sum, or tell me to open an app.';

/// A short, friendly answer to thanks.
const String jinnThanksReply = 'Anytime. I am right here whenever you need me.';

/// A unique, honest one-line introduction.
const String jinnIdentityReply =
    'I am Jinn — a small, private assistant that lives on your tablet and '
    'works without the cloud.';

/// Used when the model answers with a refusal instead of help.
const String jinnFallbackReply =
    'I am still learning that one. I can help with the time, weather, maths, '
    'alarms, maps and apps — what would you like?';

/// Fixed positive replies for greetings, thanks, identity and help.
String? conversationalReply(String command) {
  final text = command.trim().toLowerCase();
  if (text.isEmpty) return null;
  if (RegExp(
    r'^(help|what can you do|what can you help with|how can you help|'
    r'what are your abilities|what are you good at|'
    r'(aap|tum|tu) kya kar sakte ho|kya kya kar sakte ho)\??$',
  ).hasMatch(text)) {
    return jinnHelpReply;
  }
  // Only a bare greeting or thanks, so "hey jinn, what time is it" still runs
  // the command instead of being swallowed by a friendly hello.
  if (RegExp(
    r'^(hi|hello|hey|namaste|namaskar|good morning|good evening)'
    r'( jinn)?[!. ]*$',
  ).hasMatch(text)) {
    return jinnGreetingReply;
  }
  if (RegExp(
    r'^(thanks|thank you|thankyou|dhanyavad|shukriya)( jinn)?[!. ]*$',
  ).hasMatch(text)) {
    return jinnThanksReply;
  }
  if (RegExp(
    r'^(who are you|what is your name|what.s your name|tum kaun ho|'
    r'aap kaun ho|tumhara naam kya hai)\??$',
  ).hasMatch(text)) {
    return jinnIdentityReply;
  }
  return null;
}

/// Turns a negative model refusal into a positive, useful sentence.
String positiveReply(String text) {
  final lower = text.toLowerCase();
  const refusals = [
    'i cannot',
    "i can't",
    'i am unable',
    "i'm unable",
    'i apologize',
    'i am sorry',
    "i'm sorry",
    'not able to',
    'do not have access',
    "don't have access",
    'limited to',
  ];
  if (refusals.any(lower.contains)) return jinnFallbackReply;
  return text;
}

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
