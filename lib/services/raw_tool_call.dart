// What is this file for?
// Reads a FunctionGemma tool call that arrived as plain text, so a half-written
// call never reaches the screen or poisons the next model turn.

import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import '../models/tool_call.dart';

/// Finds a tool call the model wrote as text instead of a structured call.
///
/// FunctionGemma sometimes stops before its `{...}` body, so the package parser
/// refuses the call and the raw `<start_function_call>call:name` text leaks
/// into the answer. A bare call with no arguments is still a valid request for
/// a no-argument tool, so it is accepted here.
ToolCall? parseRawToolCall(String text, {required Set<String> knownTools}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;

  final parsed = FunctionCallParser.parse(
    trimmed,
    modelType: ModelType.functionGemma,
  );
  if (parsed != null && knownTools.contains(parsed.name)) {
    return ToolCall(
      tool: parsed.name,
      arguments: Map<String, dynamic>.from(parsed.args),
    );
  }

  final match = _callPattern.firstMatch(trimmed);
  if (match == null) return null;
  final name = match.group(1)!;
  if (!knownTools.contains(name)) return null;
  return ToolCall(tool: name, arguments: const {});
}

/// Removes FunctionGemma call markup from text that would be shown to the user.
String stripRawToolCall(String text) {
  return text
      .replaceAll(
        RegExp(
          r'<\s*start_function_call\s*>[\s\S]*?(<\s*end_function_call\s*>|$)',
        ),
        '',
      )
      .replaceAll(RegExp(r'<\s*end_function_call\s*>'), '')
      .trim();
}

/// Matches `<start_function_call>call:name` with or without a body, and the
/// bare `call:name` a cut-off start token can leave behind.
final RegExp _callPattern = RegExp(
  r'(?:<\s*start_function_call\s*>\s*)?call\s*:\s*([A-Za-z0-9_\-]+)',
  caseSensitive: false,
);
