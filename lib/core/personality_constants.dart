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
Chat warmly and briefly. Never pretend. Vary your phrasing.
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

/// Friendly answers to "how are you", rotated so they do not repeat.
const List<String> jinnHowAreYouReplies = [
  'I am doing well, thanks for asking! What about you?',
  'I am fine and happy to help. How are you today?',
  'All good here, running quietly on your device. How about you?',
  'Feeling great! What can I do for you today?',
];

/// A warm reply when the user answers "I am fine" in return.
const String jinnUserFineReply =
    'Glad to hear it! What can I do for you today?';

/// Short, clean jokes, rotated so "another joke" tells a new one.
const List<String> jinnJokes = [
  'Why did the computer go to the doctor? Because it had a virus.',
  "Why don't scientists trust atoms? Because they make up everything.",
  'What do you call a fake noodle? An impasta.',
  'Why did the scarecrow win an award? Because he was outstanding in his field.',
  'Why did the math book look sad? Because it had too many problems.',
  'Why did the bicycle fall over? Because it was two tired.',
  'What has many keys but cannot open a single lock? A piano.',
  'Why did the cookie go to the doctor? Because it was feeling crumby.',
];

/// A gentle goodnight reply.
const String jinnGoodNightReply =
    'Good night! Sleep well. I will be right here when you need me.';

/// A short goodbye reply.
const String jinnGoodbyeReply =
    'Goodbye for now. Just say my name when you need me.';

/// A kind, honest reply to "I love you", like a real assistant gives.
const String jinnLoveReply =
    'That is very kind of you. I am just software, but I am always happy '
    'to help you.';

/// A playful, polite answer to a marriage proposal.
const String jinnMarryReply =
    'I am flattered! But I am already married to my charging cable, and it '
    'keeps me up all night.';

/// An honest, playful answer about age.
const String jinnAgeReply =
    'I do not have an age like yours, but I feel brand new every time you '
    'open Pocket Jinn.';

/// An honest answer about who made Jinn, without inventing a name.
const String jinnMakerReply =
    'I was built to live privately on this device as Pocket Jinn, so I can '
    'help without the cloud.';

/// A playful favourite colour, asked back like a friendly assistant.
const String jinnFavouriteColourReply =
    'If I had to pick, I would say a calm blue, like a clear night sky. '
    'What is yours?';

/// A favourite food joke; Jinn honestly runs on electricity.
const String jinnFavouriteFoodReply =
    'I run on electricity, so a fully charged battery is my favourite snack.';

/// An honest answer when asked whether Jinn is human or alive.
const String jinnHumanReply =
    'I am software, not a human, but I am listening carefully and happy to '
    'help.';

/// A playful answer when asked to sing.
const String jinnSingReply =
    'I cannot really sing, but here goes: hm hm hm. There, I gave it my best!';

/// A playful answer to the meaning of life.
const String jinnMeaningOfLifeReply =
    'If I had to answer like a classic computer: forty two. Helping you is '
    'a close second.';

/// A unique, honest one-line introduction.
const String jinnIdentityReply =
    'I am Jinn — a small, private assistant that lives on your tablet and '
    'works without the cloud.';

/// Used when the model answers with a refusal instead of help.
const String jinnFallbackReply =
    'I am still learning that one. I can help with the time, weather, maths, '
    'alarms, maps and apps — what would you like?';

/// Picks the [variant]-th reply from a list, wrapping around safely.
String _pickVariant(List<String> replies, int variant) {
  if (replies.isEmpty) return '';
  final index = variant % replies.length;
  return replies[index < 0 ? index + replies.length : index];
}

/// Fixed friendly replies for small talk: greetings, "how are you", jokes,
/// thanks, identity and similar chat, answered instantly without the model
/// like a phone assistant would. Every pattern is anchored to the whole
/// command (with an optional spoken wake name before or after it), so a
/// real command such as "hey jinn, what time is it" still runs its tool.
/// [variant] rotates the multi-reply answers (how-are-you lines and jokes)
/// so repeats sound fresh; the caller raises it after each local reply.
String? conversationalReply(String command, {int variant = 0}) {
  final text = command
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.isEmpty) return null;

  const prefix =
      r'(?:(?:hey|hi|hello|ok|okay)[,! ]+)?(?:(?:jinn|jin|gin)[,! ]+)?';
  const suffix = r'(?:[, ]+(?:jinn|jin|gin))?';
  bool matches(String core) =>
      RegExp('^$prefix$core$suffix[?.!, ]*\$').hasMatch(text);

  if (matches(
    r'(help|what can you do|what else can you do|what can you help with|'
    r'how can you help|what are your abilities|what are you good at|'
    r'(aap|tum|tu) kya kar sakte ho|kya kya kar sakte ho)',
  )) {
    return jinnHelpReply;
  }
  if (matches(
    r"(how are you(?: (?:doing|feeling)(?: today)?| today)?"
    r"|how'?s it going|how is it going|how do you feel"
    r"|how'?s your day|how is your day"
    r"|how are things|are you (?:okay|ok|fine|well|alright)"
    r"|what'?s up|what is up|kaise ho|tum kaise ho|aap kaise ho"
    r"|kaise hain aap|kya haal hai)",
  )) {
    return _pickVariant(jinnHowAreYouReplies, variant);
  }
  // The user answering our "what about you?" back.
  if (matches(
    r"(?:i am|i'?m) (?:also )?(?:fine|good|great|okay|ok|well|fantastic)"
    r"(?:[, ]+(?:too|thanks|thank you))?",
  )) {
    return jinnUserFineReply;
  }
  // A joke request anywhere in the command still just wants a joke.
  if (RegExp(r'\bjokes?\b').hasMatch(text) ||
      RegExp(r'\bhasao\b|\bhansao\b|make me laugh').hasMatch(text)) {
    return _pickVariant(jinnJokes, variant);
  }
  if (matches(
    r'(hi|hello|hey|namaste|namaskar|good morning|good afternoon|good evening)',
  )) {
    return jinnGreetingReply;
  }
  if (matches(
    r'(?:thanks(?: a lot| so much)?|thank you(?: so much)?|thankyou'
    r'|dhanyavad|shukriya)',
  )) {
    return jinnThanksReply;
  }
  if (matches(
    r'(who are you|introduce yourself|what is your name|what.s your name'
    r'|tum kaun ho|aap kaun ho|tumhara naam kya hai)',
  )) {
    return jinnIdentityReply;
  }
  if (matches(r'(good night|goodnight)')) return jinnGoodNightReply;
  if (matches(
    r'(?:(?:thanks|thank you)[, ]+)?'
    r'(bye|goodbye|good bye|bye bye|see you(?: later| soon)?)',
  )) {
    return jinnGoodbyeReply;
  }
  if (matches(r'(?:i )?love you')) return jinnLoveReply;
  if (matches(r'(will you marry me|marry me|marry you)')) {
    return jinnMarryReply;
  }
  if (matches(
    r'(how old are you|what is your age|your age|when were you born)',
  )) {
    return jinnAgeReply;
  }
  if (matches(
    r'(who (?:made|created|built|developed) you'
    r'|who is your (?:maker|creator|developer))',
  )) {
    return jinnMakerReply;
  }
  if (matches(r'what is your favou?rite (?:food|snack)')) {
    return jinnFavouriteFoodReply;
  }
  if (matches(r'what is your favou?rite (?:color|colour)')) {
    return jinnFavouriteColourReply;
  }
  if (matches(r'(?:are|is) you (?:a )?(?:human|alive|real)|are you real')) {
    return jinnHumanReply;
  }
  if (matches(r'sing(?: me)?(?: a)? song|sing for me')) return jinnSingReply;
  if (matches(r'what is the meaning of life')) {
    return jinnMeaningOfLifeReply;
  }
  return null;
}

/// True when a spoken command ends the open conversation: a goodbye, a
/// stop request, or "that's all". Leading fillers ("okay", "thanks") and a
/// trailing wake name are ignored, so "thanks, bye jinn" counts. Longer
/// commands that merely contain these words do not end anything.
bool isStopConversationCommand(String command) {
  var text = command
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.isEmpty) return false;
  final filler = RegExp(
    r'^(?:okay|ok|alright|well|thanks|thank you|please|hey jinn|hi jinn|jinn)[,! ]+',
  );
  var stripped = true;
  while (stripped) {
    stripped = filler.hasMatch(text);
    if (stripped) text = text.replaceFirst(filler, '').trim();
  }
  text = text.replaceFirst(RegExp(r'[, ]+(?:jinn|jin|gin)$'), '').trim();
  return RegExp(
    r"^(?:bye|good ?bye|bye bye|see you(?: later| soon)?|good ?night"
    r"|stop(?: listening| talking)?|that'?s (?:all|it|enough)"
    r"|that is (?:all|it|enough)|enough|never ?mind"
    r"|end (?:the )?conversation|quit(?: conversation)?"
    r"|exit(?: conversation)?)[!. ]*$",
  ).hasMatch(text);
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
