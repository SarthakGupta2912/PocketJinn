// What is this file for?
// Answers a few exact, common commands without asking the tiny offline model.
// FunctionGemma 270M refuses some plain questions (for example "what time is
// it") even when the matching tool is declared, so these phrases are handled
// locally with a fixed, testable rule.

import '../models/tool_call.dart';

/// Names of the tools a shortcut is allowed to run.
const Set<String> shortcutTools = {
  'get_current_time',
  'calculate',
  'set_alarm',
  'open_app',
};

/// Returns a ready tool call for a command with one clear meaning, or null
/// when the offline model should decide.
ToolCall? commandShortcut(String command) {
  final text = command.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (text.isEmpty) return null;

  final app = _openAppName(text);
  if (app != null) {
    return ToolCall(tool: 'open_app', arguments: {'app': app});
  }

  if (_isTimeQuestion(text)) {
    return const ToolCall(tool: 'get_current_time', arguments: {});
  }

  final alarm = _alarmArguments(text);
  if (alarm != null) {
    return ToolCall(tool: 'set_alarm', arguments: alarm);
  }

  final expression = _expression(text);
  if (expression != null) {
    return ToolCall(tool: 'calculate', arguments: {'expression': expression});
  }
  return null;
}

/// Only opens a name that is already in the app bridge's allowlist.
String? _openAppName(String text) {
  final match = RegExp(r'^open\s+([\s\S]+)$').firstMatch(text);
  if (match == null) return null;
  var name = match.group(1)!.trim();
  name = name.replaceFirst(RegExp(r'\bplease\b'), '').trim();
  name = name.replaceAll(RegExp(r'[.!?]+$'), '').trim();
  if (name.length > 60) return null;
  if (!_knownApps.any(name.contains)) return null;
  return name;
}

const List<String> _knownApps = [
  'maps',
  'youtube',
  'chrome',
  'camera',
  'clock',
  'calculator',
  'settings',
  'phone',
  'messages',
  'gallery',
  'contacts',
  'calendar',
  'spotify',
  'whatsapp',
  'telegram',
  'instagram',
  'gmail',
];

/// True for the common ways of asking the clock for the time.
bool _isTimeQuestion(String text) {
  return RegExp(
        r'^(what(?:\s+is)?\s+(?:the\s+)?time(?:\s+is\s+it)?|'
        r'what.s\s+(?:the\s+)?time|time\s+is\s+it|current\s+time|'
        r'tell\s+me\s+the\s+time|kitne\s+baje)\??$',
      ).hasMatch(text) ||
      text.endsWith(' what time is it') ||
      text.endsWith(' tell me the time');
}

/// Reads "set an alarm for 7 am" or "alarm for 7:30 pm" into clock arguments.
Map<String, dynamic>? _alarmArguments(String text) {
  final match = RegExp(
    r'(?:set\s+(?:an?\s+)?)?alarm\s+(?:for\s+at\s+|for\s+|at\s+)?'
    r'(\d{1,2})(?::(\d{2}))?\s*(am|pm)?',
  ).firstMatch(text);
  if (match == null) return null;
  var hour = int.parse(match.group(1)!);
  final minute = int.tryParse(match.group(2) ?? '0') ?? 0;
  final period = match.group(3);
  if (period == 'pm' && hour < 12) hour += 12;
  if (period == 'am' && hour == 12) hour = 0;
  if (hour > 23 || minute > 59) return null;
  return {'hour': hour, 'minute': minute};
}

/// Builds a small expression from a spoken sum such as "three plus two".
String? _expression(String text) {
  if (!text.contains(RegExp(r'plus|minus|times|multipl|divid|[+\-*/]'))) {
    return null;
  }
  var expression = text
      .replaceFirst(
        RegExp(
          r'^(?:please\s+)?(?:calculate|compute|what\s+is|what.s|sum\s+of|'
          r'tell\s+me)\s+',
        ),
        '',
      )
      .replaceAll(RegExp(r'\b(?:plus|add|and)\b'), '+')
      .replaceAll(RegExp(r'\b(?:minus|subtract)\b'), '-')
      .replaceAll(RegExp(r'\b(?:times|multiplied\s+by)\b'), '*')
      .replaceAll(RegExp(r'\bdivided\s+by\b'), '/');
  expression = _replaceNumberWords(expression);
  expression = expression.replaceAll(RegExp(r'[^0-9+\-*/(). ]'), ' ');
  expression = expression.replaceAllMapped(
    RegExp(r'\s*([+\-*/])\s*'),
    (match) => match.group(1)!,
  );
  expression = expression.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (!expression.contains(RegExp(r'[0-9]'))) return null;
  if (!expression.contains(RegExp(r'[+\-*/]'))) return null;
  return expression;
}

/// Replaces small spoken numbers with digits the calculator can parse.
String _replaceNumberWords(String text) {
  return text.replaceAllMapped(
    RegExp(r'\b[a-z]+\b'),
    (match) => _numbers[match.group(0)!] ?? match.group(0)!,
  );
}

const Map<String, String> _numbers = {
  'zero': '0',
  'one': '1',
  'two': '2',
  'three': '3',
  'four': '4',
  'five': '5',
  'six': '6',
  'seven': '7',
  'eight': '8',
  'nine': '9',
  'ten': '10',
  'eleven': '11',
  'twelve': '12',
  'thirteen': '13',
  'fourteen': '14',
  'fifteen': '15',
  'sixteen': '16',
  'seventeen': '17',
  'eighteen': '18',
  'nineteen': '19',
  'twenty': '20',
  'thirty': '30',
  'forty': '40',
  'fifty': '50',
};
