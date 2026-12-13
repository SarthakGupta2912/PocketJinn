// What is this file for?
// One verified way to do something inside an installed app: a documented
// Android intent or the app's own documented links only — never UI poking.
// Every URI below was checked against the app maker's or Android's official
// docs (see TEST_REPORT_STAGE_10.md). Anything not verifiable is not listed
// here at all, which the runner reports honestly instead of guessing.

/// A documented intent for the native bridge to fire.
class SkillIntentSpec {
  const SkillIntentSpec({
    required this.action,
    this.uri,
    this.packageName,
    this.type,
    this.componentClass,
    this.extras = const {},
  });

  /// Android intent action, such as android.intent.action.VIEW.
  final String action;

  /// Optional data URI.
  final String? uri;

  /// Optional target package; null means any app may handle it.
  final String? packageName;

  /// Optional explicit exported activity class inside [packageName].
  final String? componentClass;

  /// Optional MIME type.
  final String? type;

  /// String extras; keys ending in _TIME_MS (or the calendar begin/end
  /// keys) are delivered as longs by the native bridge.
  final Map<String, String> extras;
}

/// One thing Pocket Jinn can do inside an app.
class AppSkillAction {
  const AppSkillAction(this.name, this.description, this.doneMessage);

  /// Stable action name the tools use (send_message, play_search, …).
  final String name;

  /// Friendly words for prompts and "what can you do in X" answers.
  final String description;

  /// Spoken confirmation after the action opened.
  final String doneMessage;
}

/// Everything Pocket Jinn can do inside one app family.
class AppSkill {
  const AppSkill({
    required this.displayName,
    required this.packageNames,
    required this.actions,
    required this.buildIntent,
  });

  /// Name shown to the user.
  final String displayName;

  /// Packages this skill applies to.
  final List<String> packageNames;

  /// Verified actions, in friendly order.
  final List<AppSkillAction> actions;

  /// Builds the documented intent for [action], or null when a required
  /// parameter is missing or invalid.
  final SkillIntentSpec? Function(
    String action,
    Map<String, String> parameters,
    String targetPackage,
  )
  buildIntent;

  /// Finds one action by name.
  AppSkillAction? actionNamed(String name) {
    for (final action in actions) {
      if (action.name == name) return action;
    }
    return null;
  }
}

/// Keeps only digits, plus a leading country code for Indian numbers.
String _internationalDigits(String raw) {
  var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 10) digits = '91$digits';
  return digits;
}

bool _looksLikePhone(String digits) =>
    digits.length >= 7 && digits.length <= 15;

/// WhatsApp click-to-chat links (official WhatsApp Help Center):
/// `https://wa.me/number?text=urlencoded-text`. The message only appears
/// in the chat box; the user still presses send.
SkillIntentSpec? _whatsAppIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'send_message') return null;
  final phone = _internationalDigits(parameters['phone'] ?? '');
  if (!_looksLikePhone(phone)) return null;
  final text = parameters['text'] ?? '';
  final uri = StringBuffer('https://wa.me/$phone');
  if (text.isNotEmpty) {
    uri.write('?text=${Uri.encodeQueryComponent(text)}');
  }
  return SkillIntentSpec(
    action: 'android.intent.action.VIEW',
    uri: uri.toString(),
    packageName: targetPackage,
  );
}

/// Telegram deep links (official core.telegram.org/api/links): phone-number
/// links like `t.me/+number?text=draft` pre-fill the chat input the same way.
SkillIntentSpec? _telegramIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'send_message') return null;
  final username = (parameters['username'] ?? '').replaceAll('@', '').trim();
  final text = parameters['text'] ?? '';
  final suffix = text.isEmpty ? '' : '?text=${Uri.encodeQueryComponent(text)}';
  if (username.isNotEmpty) {
    return SkillIntentSpec(
      action: 'android.intent.action.VIEW',
      uri: 'https://t.me/$username$suffix',
      packageName: targetPackage,
    );
  }
  final phone = _internationalDigits(parameters['phone'] ?? '');
  if (!_looksLikePhone(phone)) return null;
  return SkillIntentSpec(
    action: 'android.intent.action.VIEW',
    uri: 'https://t.me/+${phone.replaceFirst('+', '')}$suffix',
    packageName: targetPackage,
  );
}

/// YouTube search-results pages open inside the YouTube app when installed.
SkillIntentSpec? _youTubeIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'play_search') return null;
  final query = (parameters['query'] ?? '').trim();
  if (query.isEmpty) return null;
  return SkillIntentSpec(
    action: 'android.intent.action.VIEW',
    uri:
        'https://www.youtube.com/results?search_query='
        '${Uri.encodeQueryComponent(query)}',
    packageName: targetPackage,
  );
}

/// YouTube Music search pages on music.youtube.com open inside the
/// YouTube Music app when installed (verified live URL form).
SkillIntentSpec? _youTubeMusicIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'play_search') return null;
  final query = (parameters['query'] ?? '').trim();
  if (query.isEmpty) return null;
  return SkillIntentSpec(
    action: 'android.intent.action.VIEW',
    uri:
        'https://music.youtube.com/search?q='
        '${Uri.encodeQueryComponent(query)}',
    packageName: targetPackage,
  );
}

/// Spotify URLs open the Spotify app when installed (official Spotify URIs
/// and IDs docs describe the open.spotify.com URL forms); search uses the
/// `/search/query` web-player path.
SkillIntentSpec? _spotifyIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'play_search') return null;
  final query = (parameters['query'] ?? '').trim();
  if (query.isEmpty) return null;
  return SkillIntentSpec(
    action: 'android.intent.action.VIEW',
    uri: 'https://open.spotify.com/search/${Uri.encodeComponent(query)}',
    packageName: targetPackage,
  );
}

/// Google Maps navigation and geo search links (Android common intents).
SkillIntentSpec? _mapsIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  final query = (parameters['query'] ?? '').trim();
  if (query.isEmpty) return null;
  final encoded = Uri.encodeQueryComponent(query);
  return SkillIntentSpec(
    action: 'android.intent.action.VIEW',
    uri: action == 'navigate'
        ? 'google.navigation:q=$encoded&mode=d'
        : 'geo:0,0?q=$encoded',
    packageName: targetPackage,
  );
}

/// Chrome search, URL opening, and incognito through its exported
/// IncognitoTabLauncher component (verified on device with
/// `am start -n` during Stage 11; it delegates to ChromeTabbedActivity
/// with an incognito tab).
SkillIntentSpec? _chromeIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action == 'open_incognito') {
    return SkillIntentSpec(
      action: 'android.intent.action.MAIN',
      packageName: targetPackage,
      componentClass:
          'org.chromium.chrome.browser.incognito.IncognitoTabLauncher',
    );
  }
  if (action == 'search') {
    final query = (parameters['query'] ?? '').trim();
    if (query.isEmpty) return null;
    return SkillIntentSpec(
      action: 'android.intent.action.VIEW',
      uri: 'https://www.google.com/search?q=${Uri.encodeQueryComponent(query)}',
      packageName: targetPackage,
    );
  }
  if (action == 'open_url') {
    final url = (parameters['url'] ?? '').trim();
    if (!url.startsWith('https://') && !url.startsWith('http://')) return null;
    return SkillIntentSpec(
      action: 'android.intent.action.VIEW',
      uri: url,
      packageName: targetPackage,
    );
  }
  return null;
}

/// Gmail compose through ACTION_SENDTO mailto (Android common intents):
/// only email apps handle it, and ours targets Gmail when that is the
/// resolved app.
SkillIntentSpec? _gmailIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'compose') return null;
  final to = (parameters['to'] ?? '').trim();
  final query = <String>[];
  if ((parameters['subject'] ?? '').isNotEmpty) {
    query.add('subject=${Uri.encodeQueryComponent(parameters['subject']!)}');
  }
  if ((parameters['body'] ?? '').isNotEmpty) {
    query.add('body=${Uri.encodeQueryComponent(parameters['body']!)}');
  }
  final suffix = query.isEmpty ? '' : '?${query.join('&')}';
  return SkillIntentSpec(
    action: 'android.intent.action.SENDTO',
    uri: 'mailto:$to$suffix',
    packageName: targetPackage,
  );
}

/// Dialer through ACTION_DIAL tel: (Android common intents); the dialer UI
/// itself stays user-controlled, so no call permission is needed.
SkillIntentSpec? _phoneIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'dial') return null;
  final number = (parameters['number'] ?? '').trim();
  if (number.isEmpty) return null;
  return SkillIntentSpec(
    action: 'android.intent.action.DIAL',
    uri: 'tel:${Uri.encodeFull(number)}',
  );
}

/// SMS draft through ACTION_SENDTO smsto: with the sms_body extra, which
/// opens the messaging app with the text ready for the user to send.
SkillIntentSpec? _messagesIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'send_text') return null;
  final number = (parameters['number'] ?? '').trim();
  if (number.isEmpty) return null;
  return SkillIntentSpec(
    action: 'android.intent.action.SENDTO',
    uri: 'smsto:${Uri.encodeFull(number)}',
    extras: {'sms_body': parameters['text'] ?? ''},
  );
}

/// Camera app in still-image mode (Android common intents).
SkillIntentSpec? _cameraIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'open_camera') return null;
  return SkillIntentSpec(
    action: 'android.media.action.STILL_IMAGE_CAMERA',
    packageName: targetPackage,
  );
}

/// Play Store pages through the official https links, targeted at the
/// store app itself (com.android.vending) per the linking docs. The
/// market:// scheme is not needed and is not used.
SkillIntentSpec? _playStoreIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action == 'view_app') {
    final packageName = (parameters['packageName'] ?? '').trim();
    if (packageName.isEmpty) return null;
    return SkillIntentSpec(
      action: 'android.intent.action.VIEW',
      uri: 'https://play.google.com/store/apps/details?id=$packageName',
      packageName: targetPackage,
    );
  }
  if (action == 'search') {
    final query = (parameters['query'] ?? '').trim();
    if (query.isEmpty) return null;
    return SkillIntentSpec(
      action: 'android.intent.action.VIEW',
      uri:
          'https://play.google.com/store/search?q='
          '${Uri.encodeQueryComponent(query)}&c=apps',
      packageName: targetPackage,
    );
  }
  return null;
}

/// Calendar event creation through ACTION_INSERT on the events table
/// (Android Calendar Provider intents); no calendar permission is needed
/// because the calendar app shows the pre-filled form itself.
SkillIntentSpec? _calendarIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'create_event') return null;
  final title = (parameters['title'] ?? '').trim();
  if (title.isEmpty) return null;
  return SkillIntentSpec(
    action: 'android.intent.action.INSERT',
    uri: 'content://com.android.calendar/events',
    type: 'vnd.android.cursor.dir/event',
    packageName: targetPackage,
    extras: {
      'title': title,
      if ((parameters['beginMillis'] ?? '').isNotEmpty)
        'beginTime': parameters['beginMillis']!,
      if ((parameters['endMillis'] ?? '').isNotEmpty)
        'endTime': parameters['endMillis']!,
      if ((parameters['location'] ?? '').isNotEmpty)
        'eventLocation': parameters['location']!,
    },
  );
}

/// Clock alarms list through ACTION_SHOW_ALARMS (Android common intents).
SkillIntentSpec? _clockIntent(
  String action,
  Map<String, String> parameters,
  String targetPackage,
) {
  if (action != 'show_alarms') return null;
  return SkillIntentSpec(
    action: 'android.provider.AlarmClock.SHOW_ALARMS',
    packageName: targetPackage,
  );
}

/// Message-send action used by both WhatsApp flavours.
const AppSkillAction _sendMessageAction = AppSkillAction(
  'send_message',
  'send a message to someone (it appears in the chat, ready for you to send)',
  'Opening the chat with your message ready. Just press send there.',
);

/// Play-search action used by the music/video skills.
const AppSkillAction _playSearchAction = AppSkillAction(
  'play_search',
  'search and play music or videos',
  'Opening that search for you.',
);

/// The verified skill catalog. One entry per app family; a package may
/// appear in only one family.
const List<AppSkill> appSkills = [
  AppSkill(
    displayName: 'WhatsApp',
    packageNames: ['com.whatsapp'],
    actions: [_sendMessageAction],
    buildIntent: _whatsAppIntent,
  ),
  AppSkill(
    displayName: 'WhatsApp Business',
    packageNames: ['com.whatsapp.w4b'],
    actions: [_sendMessageAction],
    buildIntent: _whatsAppIntent,
  ),
  AppSkill(
    displayName: 'Telegram',
    packageNames: ['org.telegram.messenger'],
    actions: [_sendMessageAction],
    buildIntent: _telegramIntent,
  ),
  AppSkill(
    displayName: 'YouTube',
    packageNames: ['com.google.android.youtube'],
    actions: [_playSearchAction],
    buildIntent: _youTubeIntent,
  ),
  AppSkill(
    displayName: 'YouTube Music',
    packageNames: ['com.google.android.apps.youtube.music'],
    actions: [_playSearchAction],
    buildIntent: _youTubeMusicIntent,
  ),
  AppSkill(
    displayName: 'Spotify',
    packageNames: ['com.spotify.music'],
    actions: [_playSearchAction],
    buildIntent: _spotifyIntent,
  ),
  AppSkill(
    displayName: 'Google Maps',
    packageNames: ['com.google.android.apps.maps'],
    actions: [
      AppSkillAction(
        'navigate',
        'start turn-by-turn navigation to a place',
        'Starting navigation.',
      ),
      AppSkillAction(
        'search',
        'search for a place on the map',
        'Opening that place on the map.',
      ),
    ],
    buildIntent: _mapsIntent,
  ),
  AppSkill(
    displayName: 'Chrome',
    packageNames: ['com.android.chrome'],
    actions: [
      AppSkillAction(
        'search',
        'search the web in Chrome',
        'Opening that search in Chrome.',
      ),
      AppSkillAction(
        'open_incognito',
        'open a private incognito tab',
        'Opening a private incognito tab in Chrome.',
      ),
      AppSkillAction('open_url', 'open a website link', 'Opening that link.'),
    ],
    buildIntent: _chromeIntent,
  ),
  AppSkill(
    displayName: 'Gmail',
    packageNames: ['com.google.android.gm'],
    actions: [
      AppSkillAction(
        'compose',
        'write an email (it opens ready for you to send)',
        'Opening a new email, ready for you.',
      ),
    ],
    buildIntent: _gmailIntent,
  ),
  AppSkill(
    displayName: 'Phone',
    packageNames: ['com.android.phone', 'com.samsung.android.dialer'],
    actions: [
      AppSkillAction(
        'dial',
        'open the dialer with a number typed in',
        'Opening the dialer with that number.',
      ),
    ],
    buildIntent: _phoneIntent,
  ),
  AppSkill(
    displayName: 'Messages',
    packageNames: [
      'com.google.android.apps.messaging',
      'com.samsung.android.messaging',
    ],
    actions: [
      AppSkillAction(
        'send_text',
        'write an SMS (it opens ready for you to send)',
        'Opening Messages with your text ready.',
      ),
    ],
    buildIntent: _messagesIntent,
  ),
  AppSkill(
    displayName: 'Camera',
    packageNames: [
      'com.android.camera2',
      'com.sec.android.app.camera',
      'com.google.android.GoogleCamera',
    ],
    actions: [
      AppSkillAction('open_camera', 'open the camera', 'Opening the camera.'),
    ],
    buildIntent: _cameraIntent,
  ),
  AppSkill(
    displayName: 'Google Play Store',
    packageNames: ['com.android.vending'],
    actions: [
      AppSkillAction(
        'view_app',
        'open an app page in the Play Store',
        'Opening the Play Store page.',
      ),
      AppSkillAction(
        'search',
        'search the Play Store',
        'Opening that Play Store search.',
      ),
    ],
    buildIntent: _playStoreIntent,
  ),
  AppSkill(
    displayName: 'Calendar',
    packageNames: [
      'com.google.android.calendar',
      'com.samsung.android.calendar',
    ],
    actions: [
      AppSkillAction(
        'create_event',
        'open the calendar with a new event filled in',
        'Opening the calendar with that event ready.',
      ),
    ],
    buildIntent: _calendarIntent,
  ),
  AppSkill(
    displayName: 'Clock',
    packageNames: [
      'com.google.android.deskclock',
      'com.sec.android.app.clockpackage',
      'com.android.deskclock',
    ],
    actions: [
      AppSkillAction(
        'show_alarms',
        'show the alarms list',
        'Opening your alarms.',
      ),
    ],
    buildIntent: _clockIntent,
  ),
];

/// The skill for one installed package, or null when the app has none.
AppSkill? skillForPackage(String packageName) {
  for (final skill in appSkills) {
    if (skill.packageNames.contains(packageName)) return skill;
  }
  return null;
}
