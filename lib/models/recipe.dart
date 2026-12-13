// What is this file for?
// A learned recipe (Rung 3): one saved task in one app as ordered steps,
// each step located by semantic hints (view id, text, description, class,
// parent path) — never by raw pixel coordinates alone. Steps store the
// expected screen afterwards so replay can verify itself.

/// How to find one element on a screen.
class NodeLocator {
  const NodeLocator({
    this.viewId = '',
    this.text = '',
    this.description = '',
    this.className = '',
    this.parentPath = const [],
    this.centerX = 0,
    this.centerY = 0,
  });

  /// Full Android view id resource name, for example com.example:id/save.
  final String viewId;

  /// Visible text on the element (short).
  final String text;

  /// Content description (accessibility label).
  final String description;

  /// Short class name, for example Button or EditText.
  final String className;

  /// Child-index path from the window root (backup locator).
  final List<int> parentPath;

  /// Centre coordinates, last-resort fallback only.
  final int centerX;
  final int centerY;

  factory NodeLocator.fromJson(Map<dynamic, dynamic> json) {
    final path = <int>[];
    final rawPath = json['parentPath'];
    if (rawPath is List) {
      for (final entry in rawPath) {
        if (entry is num) path.add(entry.toInt());
      }
    }

    int intOf(String key) => json[key] is num ? (json[key] as num).toInt() : 0;

    return NodeLocator(
      viewId: json['viewId']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      className: json['className']?.toString() ?? '',
      parentPath: path,
      centerX: intOf('centerX'),
      centerY: intOf('centerY'),
    );
  }

  Map<String, dynamic> toJson() => {
    'viewId': viewId,
    'text': text,
    'description': description,
    'className': className,
    'parentPath': parentPath,
    'centerX': centerX,
    'centerY': centerY,
  };
}

/// What the screen should look like after a step.
class ScreenSignature {
  const ScreenSignature({
    this.packageName = '',
    this.activity = '',
    this.keyTexts = const [],
  });

  /// Foreground package expected after the step.
  final String packageName;

  /// Foreground activity class expected after the step.
  final String activity;

  /// A few texts that should be visible afterwards.
  final List<String> keyTexts;

  factory ScreenSignature.fromJson(Map<dynamic, dynamic> json) {
    final texts = <String>[];
    final raw = json['keyTexts'];
    if (raw is List) {
      for (final entry in raw) {
        texts.add(entry.toString());
      }
    }
    return ScreenSignature(
      packageName: json['packageName']?.toString() ?? '',
      activity: json['activity']?.toString() ?? '',
      keyTexts: texts,
    );
  }

  Map<String, dynamic> toJson() => {
    'packageName': packageName,
    'activity': activity,
    'keyTexts': keyTexts,
  };
}

/// One step of a recipe.
class RecipeStep {
  const RecipeStep({
    required this.action,
    this.locator,
    this.text = '',
    this.direction = '',
    this.expected,
    this.waitMs = 0,
  });

  /// tap, long_press, type, scroll, swipe_up, swipe_down, back, wait.
  final String action;

  /// How to find the element (null for global actions like back).
  final NodeLocator? locator;

  /// Text to type; may contain {parameter} placeholders.
  final String text;

  /// Scroll direction when action is scroll.
  final String direction;

  /// Screen expected after this step.
  final ScreenSignature? expected;

  /// Wait before the next step, in milliseconds.
  final int waitMs;

  RecipeStep withExpected(ScreenSignature signature) {
    return RecipeStep(
      action: action,
      locator: locator,
      text: text,
      direction: direction,
      expected: signature,
      waitMs: waitMs,
    );
  }

  factory RecipeStep.fromJson(Map<dynamic, dynamic> json) {
    final rawLocator = json['locator'];
    final rawExpected = json['expected'];
    return RecipeStep(
      action: json['action']?.toString() ?? '',
      locator: rawLocator is Map ? NodeLocator.fromJson(rawLocator) : null,
      text: json['text']?.toString() ?? '',
      direction: json['direction']?.toString() ?? '',
      expected: rawExpected is Map
          ? ScreenSignature.fromJson(rawExpected)
          : null,
      waitMs: json['waitMs'] is num ? (json['waitMs'] as num).toInt() : 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'action': action,
    'locator': locator?.toJson(),
    'text': text,
    'direction': direction,
    'expected': expected?.toJson(),
    'waitMs': waitMs,
  };
}

/// One learned task in one app, tied to the app version it was learned on.
class Recipe {
  const Recipe({
    required this.id,
    required this.taskName,
    required this.packageName,
    this.appLabel = '',
    this.versionName = '',
    this.steps = const [],
    this.parameters = const [],
    this.createdAtMs = 0,
    this.updatedAtMs = 0,
    this.successCount = 0,
  });

  /// Stable id (task + package + created time).
  final String id;

  /// What the user asked for, in their words.
  final String taskName;

  /// App package this recipe runs in.
  final String packageName;

  /// Label shown in the learned-skills list.
  final String appLabel;

  /// App versionName when learned; replay warns after an update.
  final String versionName;

  /// Ordered steps.
  final List<RecipeStep> steps;

  /// Parameter names typed values were turned into.
  final List<String> parameters;

  /// Creation/update times (epoch millis).
  final int createdAtMs;
  final int updatedAtMs;

  /// Successful replays so far.
  final int successCount;

  Recipe withSuccess() {
    return Recipe(
      id: id,
      taskName: taskName,
      packageName: packageName,
      appLabel: appLabel,
      versionName: versionName,
      steps: steps,
      parameters: parameters,
      createdAtMs: createdAtMs,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      successCount: successCount + 1,
    );
  }

  factory Recipe.fromJson(Map<dynamic, dynamic> json) {
    List<String> strings(String key) {
      final value = json[key];
      return value is List
          ? value.map((entry) => entry.toString()).toList()
          : const [];
    }

    final steps = <RecipeStep>[];
    final rawSteps = json['steps'];
    if (rawSteps is List) {
      for (final entry in rawSteps) {
        if (entry is Map) steps.add(RecipeStep.fromJson(entry));
      }
    }

    int intOf(String key) => json[key] is num ? (json[key] as num).toInt() : 0;

    return Recipe(
      id: json['id']?.toString() ?? '',
      taskName: json['taskName']?.toString() ?? '',
      packageName: json['packageName']?.toString() ?? '',
      appLabel: json['appLabel']?.toString() ?? '',
      versionName: json['versionName']?.toString() ?? '',
      steps: steps,
      parameters: strings('parameters'),
      createdAtMs: intOf('createdAtMs'),
      updatedAtMs: intOf('updatedAtMs'),
      successCount: intOf('successCount'),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'taskName': taskName,
    'packageName': packageName,
    'appLabel': appLabel,
    'versionName': versionName,
    'steps': steps.map((step) => step.toJson()).toList(),
    'parameters': parameters,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
    'successCount': successCount,
  };
}
