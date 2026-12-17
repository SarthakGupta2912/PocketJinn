// What is this file for?
// Routes clear phone questions and in-app requests straight to their tool
// by code, so answers do not depend on the tiny offline model guessing:
// "which apps do I have?", "do I have Spotify?", "when did I install
// PUBG?", "open the app I installed yesterday", "play Arijit Singh on
// Spotify", "Telegram pe Sarthak ko hi bhejo". Anything unmatched returns
// null and the model path takes over with the app context attached.

import '../models/tool_call.dart';

/// Category words people actually say, mapped to category keys.
const Map<String, String> _categoryWords = {
  'music': 'music',
  'video': 'video',
  'social': 'social',
  'message': 'messages',
  'messages': 'messages',
  'map': 'maps',
  'maps': 'maps',
  'browser': 'browser',
  'browsers': 'browser',
  'mail': 'mail',
  'email': 'mail',
  'camera': 'camera',
  'photo': 'camera',
  'photos': 'camera',
  'shopping': 'shopping',
  'shop': 'shopping',
  'banking': 'banking',
  'bank': 'banking',
  'game': 'games',
  'games': 'games',
  'news': 'news',
  'productivity': 'productivity',
};

/// True when a search is about a nearby place, which belongs to the map
/// tools rather than a web browser search.
bool _isPlaceSearch(String query) {
  return RegExp(
    r'\b(near|nearby|around|restaurant|restaurants|petrol|fuel|hotel|hotels|hospital|pharmacy|atm|direction|directions|route|traffic)\b',
  ).hasMatch(query);
}

/// Finds a category key mentioned in [text], or null.
String? _mentionedCategory(String text) {
  for (final word in text.split(RegExp(r'[^a-z]+'))) {
    final key = _categoryWords[word];
    if (key != null) return key;
  }
  return null;
}

/// Removes app-question filler so a captured name stays clean.
String _cleanName(String raw) {
  var name = raw.trim();
  name = name.replaceFirst(RegExp(r'^(?:the|a|an|my)\s+'), '');
  name = name.replaceFirst(RegExp(r'\s+(?:app|please)\??$'), '');
  name = name.replaceAll(RegExp(r'[?.!]+$'), '').trim();
  return name;
}

/// Returns the tool call for a clear app command, or null to let the
/// normal assistant flow handle it. Pure and synchronous: the tools
/// themselves do the inventory lookups.
ToolCall? routeAppCommand(String command) {
  final text = command.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (text.isEmpty || text.length > 220) return null;
  var bare = text.replaceAll(RegExp(r'[?.!]+$'), '').trim();
  // Spoken commands often arrive as "Hey Jinn, please open YouTube" or
  // "Can you open Spotify?" (typed commands keep the wake name too, since
  // only voice transcripts had it stripped earlier). Peel those fillers
  // so the patterns below see the bare request; peeling must never leave
  // an empty command behind.
  bare = bare.replaceFirst(
    RegExp(r'^(?:hey|hi|hello|okay|ok)\s+(?:jinn|jin|gin)[:, ]+'),
    '',
  );
  var peeled = true;
  while (peeled) {
    peeled = false;
    final match = RegExp(
      r'^(?:please|can you|could you|will you|just|okay|ok)[, ]+',
    ).firstMatch(bare);
    if (match != null && match.group(0)!.length < bare.length) {
      bare = bare.substring(match.group(0)!.length).trim();
      peeled = true;
    }
  }
  if (bare.isEmpty) return null;

  // 1) Teach a short name: call Instagram 'insta', Instagram ko insta bulao.
  var match = RegExp(
    r"^(?:call|name|remember)\s+(.+?)\s+(?:as\s+)?['‘’]([^'‘’]+)['‘’]$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'add_app_alias',
      arguments: {'app': _cleanName(match.group(1)!), 'alias': match.group(2)!},
    );
  }
  match = RegExp(
    r"^(.+?)\s+ko\s+(\S+)\s+(?:bulao|bolo|kaho)$",
  ).firstMatch(bare);
  if (match != null && match.group(1)!.split(' ').length <= 4) {
    return ToolCall(
      tool: 'add_app_alias',
      arguments: {'app': _cleanName(match.group(1)!), 'alias': match.group(2)!},
    );
  }
  match = RegExp(r"^remember\s+(.+?)\s+as\s+(.+)$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'add_app_alias',
      arguments: {'app': _cleanName(match.group(1)!), 'alias': match.group(2)!},
    );
  }

  // 2) "What can you do in WhatsApp?" — the scanner-backed list (curated
  // skills plus discovered shortcuts/actions), not just curated skills.
  match = RegExp(
    r"^(?:what can you do (?:in|with|inside)|tell me what you can do in)\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'list_app_capabilities',
      arguments: {'app': _cleanName(match.group(1)!)},
    );
  }
  match = RegExp(
    r"^(.+?)\s+(?:mein|me|inside)\s+kya kar sakte ho$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'list_app_capabilities',
      arguments: {'app': _cleanName(match.group(1)!)},
    );
  }

  // 2b) Incognito/private tab in a browser.
  match = RegExp(
    r"^(?:open|launch|start|kholo)\s+(?:an?\s+)?(?:incognito|private)(?:\s+(?:tab|mode))?(?:\s+(?:in|on))?\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'open_incognito',
        'app': _cleanName(match.group(1)!),
      },
    );
  }
  match = RegExp(r"^(.+?)\s+incognito(?:\s+mode)?$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'open_incognito',
        'app': _cleanName(match.group(1)!),
      },
    );
  }

  // 3) Send a message inside another app.
  // "send hi to Sarthak on Telegram" / "WhatsApp pe Sarthak ko hi bhejo".
  match = RegExp(
    r"^(?:send|message|text)\s+(.+?)\s+to\s+(.+?)(?:\s+on\s+(.+))?$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'send_message',
        'text': match.group(1)!.trim(),
        'contactName': _cleanName(match.group(2)!),
        if (match.group(3) != null) 'app': _cleanName(match.group(3)!),
        if (match.group(3) == null) 'category': 'social',
      },
    );
  }
  match = RegExp(
    r"^([a-z][a-z ]*?)\s+(?:pe|par)\s+(.+?)\s+ko\s+(.+?)\s+bhejo$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'send_message',
        'app': _cleanName(match.group(1)!),
        'contactName': _cleanName(match.group(2)!),
        'text': match.group(3)!.trim(),
      },
    );
  }

  // 4) Play music or a video search, with or without naming the app.
  match = RegExp(r"^play\s+(.+?)\s+(?:on|in)\s+(.+)$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'play_search',
        'query': match.group(1)!.trim(),
        'app': _cleanName(match.group(2)!),
      },
    );
  }
  match = RegExp(r"^play\s+(.+)$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'play_search',
        'query': match.group(1)!.trim(),
        'category': 'music',
      },
    );
  }
  // Hinglish play-on-app: "YouTube par funny video chalao".
  match = RegExp(
    r"^(.+?)\s+(?:pe|par)\s+(.+?)\s+(?:chalao|bajao|sunao|play)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'play_search',
        'app': _cleanName(match.group(1)!),
        'query': match.group(2)!.trim(),
      },
    );
  }
  match = RegExp(
    r"^(?:kuch\s+)?(.+?)\s+(?:chalao|bajao|sunao)$",
  ).firstMatch(bare);
  // Only music-like words mean play here; "Instagram chalao" is an open.
  if (match != null &&
      RegExp(r'music|song|gaana|gana').hasMatch(match.group(1)!)) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'play_search',
        'query': match.group(1)!.trim(),
        'category': 'music',
      },
    );
  }

  // 4b) Compound requests: one breath, two parts, ONE action. Without
  // this, "open Chrome and search for cars" was truncated to a plain
  // open (or fell to the model and landed on a maps search). The named
  // app owns the whole request.
  match = RegExp(
    r"^(?:open|launch|start|kholo)\s+(.+?)\s+and\s+(?:search|google|look\s+up|find)\s+(?:for\s+)?(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'search',
        'app': _cleanName(match.group(1)!),
        'query': match.group(2)!.trim(),
      },
    );
  }
  match = RegExp(
    r"^(?:open|launch|start|kholo)\s+(.+?)\s+and\s+play\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'play_search',
        'app': _cleanName(match.group(1)!),
        'query': match.group(2)!.trim(),
      },
    );
  }
  match = RegExp(
    r"^(?:open|launch|start|kholo)\s+(.+?)\s+and\s+send\s+(.+?)\s+to\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_action',
      arguments: {
        'action': 'send_message',
        'app': _cleanName(match.group(1)!),
        'text': match.group(2)!.trim(),
        'contactName': _cleanName(match.group(3)!),
      },
    );
  }

  // 5) "Do I have Spotify?" and friends.
  match = RegExp(
    r"^(?:do i have|have i got|does (?:this phone|my phone) have|is there)\s+(.+?)(?:\s+installed)?$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'has_app',
      arguments: {'name': _cleanName(match.group(1)!)},
    );
  }
  match = RegExp(r"^kya mere paas\s+(.+?)(?:\s+hai)?$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'has_app',
      arguments: {'name': _cleanName(match.group(1)!)},
    );
  }
  match = RegExp(r"^(.+?)\s+(?:installed hai kya|hai kya)$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'has_app',
      arguments: {'name': _cleanName(match.group(1)!)},
    );
  }

  // 6) Install dates and app facts.
  match = RegExp(
    r"^when (?:did i install|did you install|was)\s+(.+?)(?:\s+installed)?$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'app_info',
      arguments: {'name': _cleanName(match.group(1)!)},
    );
  }
  match = RegExp(
    r"^(.+?)\s+(?:kab install hua|kab installed hua|install kab kiya)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'app_info',
      arguments: {'name': _cleanName(match.group(1)!)},
    );
  }
  match = RegExp(
    r"^(?:app info|info about|details of|tell me about)\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'app_info',
      arguments: {'name': _cleanName(match.group(1)!)},
    );
  }
  match = RegExp(r"^(.+?)\s+ki\s+(?:jaankari|details|info)\b").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'app_info',
      arguments: {'name': _cleanName(match.group(1)!)},
    );
  }

  // 7) Recently installed apps, with a time window when one is named.
  // The open-the-newest-app phrasing wins over a plain recent listing.
  final openNewest = RegExp(
    r"^(?:open|launch|kholo)\s+(?:the\s+)?app\s+i\s+installed\s+(yesterday|today)$",
  ).firstMatch(bare);
  if (openNewest != null) {
    return ToolCall(
      tool: 'recent_apps',
      arguments: {
        'limit': 1,
        'sinceDays': openNewest.group(1) == 'today' ? 0 : 1,
        'openFirst': true,
      },
    );
  }
  if (RegExp(r'\bapp\b').hasMatch(bare) || bare.contains('apps')) {
    int? sinceDays;
    if (bare.contains('yesterday') || bare.contains('kal')) {
      sinceDays = 1;
    } else if (bare.contains('today') || bare.contains('aaj')) {
      sinceDays = 0;
    } else if (bare.contains('last week') ||
        bare.contains('this week') ||
        bare.contains('pichle hafte') ||
        bare.contains('hafte')) {
      sinceDays = 7;
    }
    final asksRecent =
        bare.contains('installed yesterday') ||
        bare.contains('installed today') ||
        ((bare.contains('install') || bare.contains('installed')) &&
            (bare.contains('haft') ||
                bare.contains('week') ||
                bare.contains('kal') ||
                bare.contains('aaj') ||
                bare.contains('recent'))) ||
        bare.contains('newest app') ||
        bare.contains('recent apps') ||
        bare.contains('recently installed') ||
        bare.contains('new apps');
    if (asksRecent) {
      final args = <String, dynamic>{'limit': 5};
      if (sinceDays != null) args['sinceDays'] = sinceDays;
      return ToolCall(tool: 'recent_apps', arguments: args);
    }
  }
  // 8) Counts, before the broad list phrases below.
  if ((bare.contains('how many') && bare.contains('app')) ||
      bare.startsWith('kitne apps') ||
      bare.contains('apps hain total')) {
    final category = _mentionedCategory(bare);
    final args = <String, dynamic>{};
    if (category != null) args['category'] = category;
    return ToolCall(tool: 'count_apps', arguments: args);
  }

  // 9) App settings and uninstall, before plain open.
  match = RegExp(
    r"^(?:open\s+)?(?:app\s+)?settings\s+(?:for|of)\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'open_app_settings',
      arguments: {'app': _cleanName(match.group(1)!)},
    );
  }
  match = RegExp(r"^(.+?)\s+ki\s+settings(?:\s+kholo)?$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'open_app_settings',
      arguments: {'app': _cleanName(match.group(1)!)},
    );
  }
  match = RegExp(r"^(?:uninstall|remove|delete)\s+(.+)$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'uninstall_app',
      arguments: {'app': _cleanName(match.group(1)!)},
    );
  }

  // 10) Listing every app (short spoken summary; the list shows instead).
  const listPhrases = [
    'which apps do i have',
    'what apps do i have',
    'which apps are installed',
    'what apps are installed',
    'list apps',
    'list all apps',
    'list my apps',
    'show my apps',
    'show all apps',
    'show apps',
    'saare apps',
    'kaun kaun se apps',
    'mere phone mein kaun',
    'phone mein kaun se apps',
    'installed apps list',
    'list installed apps',
  ];
  if (listPhrases.any(bare.contains)) {
    final category = _mentionedCategory(bare);
    final wantsRecent =
        bare.contains('newest') ||
        bare.contains('recent') ||
        bare.contains('latest');
    final args = <String, dynamic>{'sort': wantsRecent ? 'recent' : 'name'};
    if (category != null) args['category'] = category;
    return ToolCall(tool: 'list_apps', arguments: args);
  }

  // 11) Device facts.
  if (bare == 'device info' ||
      bare == 'phone info' ||
      bare.contains('how much battery') ||
      bare.contains('battery percent') ||
      bare.contains('free storage') ||
      bare.contains('how much space') ||
      bare.contains('phone model')) {
    return const ToolCall(tool: 'device_info', arguments: {});
  }

  // 11b) Bare web search: "search for cars", "search for funny cats on
  // YouTube". Defaults to the browser category — never the maps nearby
  // tool, which is reserved for place searches (see _isPlaceSearch).
  match = RegExp(
    r"^(?:search|google|look up|look for|find)(?:\s+for)?\s+(.+?)(?:\s+(?:on|in|using)\s+(.+))?$",
  ).firstMatch(bare);
  if (match != null) {
    final query = match.group(1)!.trim();
    final appHint = match.group(2) == null ? '' : _cleanName(match.group(2)!);
    final webHint = const {
      'web',
      'internet',
      'google',
      'browser',
    }.contains(appHint);
    if (query.isNotEmpty &&
        !query.startsWith('me ') &&
        !_isPlaceSearch(query)) {
      return ToolCall(
        tool: 'run_app_action',
        arguments: {
          'action': 'search',
          'query': query,
          if (appHint.isNotEmpty && !webHint) 'app': appHint,
          if (appHint.isEmpty || webHint) 'category': 'browser',
        },
      );
    }
  }

  // 11a) Teach mode: "let me teach you how to add a note in Jinn Demo".
  match = RegExp(
    r"^(?:let me teach you|i will teach you|i'll teach you|teach you) how to\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'teach_mode',
      arguments: {'task': match.group(1)!.trim()},
    );
  }

  // 11b2) Agent tasks in safe, testable apps: "turn on dark mode in
  // Settings", "compute 15% of 480 in Calculator", "do X in Settings".
  match = RegExp(
    r"^(?:turn on|turn off|enable|disable|compute|calculate)\s+(.+?)\s+in\s+(settings|clock|calculator|files|jinn demo)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_agent_task',
      arguments: {'goal': bare, 'app': _cleanName(match.group(2)!)},
    );
  }
  match = RegExp(
    r"^(?:do|finish|complete)\s+(.+?)\s+(?:in|on)\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_agent_task',
      arguments: {'goal': bare, 'app': _cleanName(match.group(2)!)},
    );
  }

  // 11c) Generic in-app capability: "run the QR scanner in WhatsApp",
  // "use dark mode in Chrome". The matcher inside the tool decides.
  match = RegExp(r"^(?:run|use)\s+(.+?)\s+(?:in|on)\s+(.+)$").firstMatch(bare);
  if (match != null) {
    return ToolCall(
      tool: 'run_app_capability',
      arguments: {
        'capability': match.group(1)!.trim(),
        'app': _cleanName(match.group(2)!),
      },
    );
  }

  // 12) Plain open, last so richer commands above win first.
  match = RegExp(
    r"^(.+?)\s+(?:kholo|chalao|chalu karo|open karo)$",
  ).firstMatch(bare);
  if (match != null) {
    final name = _cleanName(match.group(1)!);
    if (name.isNotEmpty && name.length <= 40) {
      return ToolCall(tool: 'open_app', arguments: {'app': name});
    }
  }
  match = RegExp(
    r"^(?:open|launch|start|kholo|chalao|chalu karo)\s+(.+)$",
  ).firstMatch(bare);
  if (match != null) {
    var name = _cleanName(match.group(1)!);
    final andAt = name.indexOf(' and ');
    if (andAt > 0) name = name.substring(0, andAt).trim();
    if (name.isNotEmpty && name.length <= 40) {
      return ToolCall(tool: 'open_app', arguments: {'app': name});
    }
  }
  return null;
}
