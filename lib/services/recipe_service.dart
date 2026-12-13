// What is this file for?
// Stores learned recipes (Rung 3) as JSON in app-private storage, builds
// a recipe from teach-mode events (Rung 5), and matches a saved locator
// against a fresh screen observation during replay. Locators are
// semantic (view id, text, description, class, parent path); raw pixel
// centres are only a last-resort hint, never the only way in.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/recipe.dart';
import 'agent_loop_service.dart';

/// File holding every learned recipe.
const String recipesFileName = 'learned_recipes.json';

/// Loads, saves, deletes and builds recipes.
class RecipeService extends ChangeNotifier {
  final List<Recipe> _recipes = <Recipe>[];
  bool _loaded = false;
  bool _disposed = false;

  /// All learned recipes, newest first.
  List<Recipe> get recipes {
    final sorted = List<Recipe>.of(_recipes)
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return List.unmodifiable(sorted);
  }

  /// Recipes for one package.
  List<Recipe> forPackage(String packageName) =>
      recipes.where((recipe) => recipe.packageName == packageName).toList();

  /// Loads saved recipes once.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File(p.join(folder.path, recipesFileName));
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is List) {
        for (final row in decoded) {
          if (row is Map) _recipes.add(Recipe.fromJson(row));
        }
      }
    } on Object {
      // A damaged file starts empty rather than blocking the app.
    }
    _notify();
  }

  /// Adds or replaces one recipe and persists.
  Future<void> save(Recipe recipe) async {
    _recipes.removeWhere((existing) => existing.id == recipe.id);
    _recipes.add(recipe);
    await _persist();
    _notify();
  }

  /// Deletes one recipe by id.
  Future<void> delete(String id) async {
    _recipes.removeWhere((recipe) => recipe.id == id);
    await _persist();
    _notify();
  }

  /// Records one more successful replay on a recipe.
  Future<void> recordSuccess(String id) async {
    final index = _recipes.indexWhere((recipe) => recipe.id == id);
    if (index < 0) return;
    _recipes[index] = _recipes[index].withSuccess();
    await _persist();
    _notify();
  }

  Future<void> _persist() async {
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File(p.join(folder.path, recipesFileName));
      await file.writeAsString(
        jsonEncode(_recipes.map((recipe) => recipe.toJson()).toList()),
        flush: true,
      );
    } on Object {
      // Persistence is best effort; the in-memory list stays correct.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Builds a recipe from raw teach-mode events (native maps with
  /// action/packageName/viewId/text/description/className/centerX/Y,
  /// plus window events carrying packageName/activity).
  static Recipe buildFromTeachEvents({
    required List<Map<dynamic, dynamic>> events,
    required String taskName,
    required String packageName,
    required String appLabel,
    required String versionName,
  }) {
    final steps = <RecipeStep>[];
    String lastPackage = packageName;
    String lastActivity = '';
    final keyTexts = <String>[];
    for (final event in events) {
      final kind = event['action']?.toString() ?? '';
      if (kind == 'window') {
        lastPackage = event['packageName']?.toString() ?? lastPackage;
        lastActivity = event['activity']?.toString() ?? lastActivity;
        continue;
      }
      if (kind != 'tap' && kind != 'type') continue;
      if (event['isPassword'] == true) continue;
      final text = event['text']?.toString() ?? '';
      if (text.isNotEmpty && !keyTexts.contains(text)) keyTexts.add(text);
      steps.add(
        RecipeStep(
          action: kind,
          locator: NodeLocator(
            viewId: event['viewId']?.toString() ?? '',
            text: text,
            description: event['description']?.toString() ?? '',
            className: event['className']?.toString() ?? '',
            centerX: event['centerX'] is num
                ? (event['centerX'] as num).toInt()
                : 0,
            centerY: event['centerY'] is num
                ? (event['centerY'] as num).toInt()
                : 0,
          ),
          text: kind == 'type' ? (event['text']?.toString() ?? '') : '',
        ),
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final signature = ScreenSignature(
      packageName: lastPackage,
      activity: lastActivity,
      keyTexts: keyTexts.take(3).toList(),
    );
    final signedSteps = steps.isEmpty
        ? steps
        : [
            for (var i = 0; i < steps.length; i++)
              i == steps.length - 1
                  ? steps[i].withExpected(signature)
                  : steps[i],
          ];
    return Recipe(
      id: '$packageName.$now',
      taskName: taskName,
      packageName: packageName,
      appLabel: appLabel,
      versionName: versionName,
      steps: signedSteps,
      createdAtMs: now,
      updatedAtMs: now,
    );
  }

  /// Finds the best node for a locator, or null when nothing is close.
  /// Exact view id wins; text/description/class/path add up; the centre
  /// point is only a small tie-break bonus.
  static AgentNode? findNode(List<AgentNode> nodes, NodeLocator locator) {
    AgentNode? best;
    var bestScore = -1;
    for (final node in nodes) {
      var score = 0;
      if (locator.viewId.isNotEmpty && node.viewIdFull == locator.viewId) {
        score += 50;
      }
      if (locator.text.isNotEmpty &&
          node.text.toLowerCase() == locator.text.toLowerCase()) {
        score += 30;
      }
      if (locator.description.isNotEmpty &&
          node.description.toLowerCase() == locator.description.toLowerCase()) {
        score += 20;
      }
      if (locator.className.isNotEmpty && node.role == locator.className) {
        score += 10;
      }
      if (_samePath(node.parentPath, locator.parentPath) &&
          locator.parentPath.isNotEmpty) {
        score += 15;
      }
      if (locator.centerX > 0 && locator.centerY > 0) {
        final dx = node.centerX - locator.centerX;
        final dy = node.centerY - locator.centerY;
        if (dx * dx + dy * dy < 80 * 80) score += 5;
      }
      if (score > bestScore) {
        bestScore = score;
        best = node;
      }
    }
    return bestScore >= 30 ? best : null;
  }

  static bool _samePath(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
