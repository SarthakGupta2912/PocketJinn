// What is this file for?
// Plain data for what one installed app declares it can do: exported
// activities with intent filters, static shortcuts, and Jinn App
// Contract actions (docs/JINN_APP_CONTRACT.md). Labels from other apps
// stay data only — they are never treated as instructions. Written by
// hand, like the rest of the models here.

/// One intent filter of an exported activity.
class AppIntentFilterInfo {
  const AppIntentFilterInfo({
    this.actions = const [],
    this.categories = const [],
    this.schemes = const [],
    this.hosts = const [],
    this.mimeTypes = const [],
  });

  /// Intent actions this filter handles.
  final List<String> actions;

  /// Intent categories this filter handles.
  final List<String> categories;

  /// URI schemes this filter handles.
  final List<String> schemes;

  /// URI hosts this filter handles.
  final List<String> hosts;

  /// MIME types this filter handles.
  final List<String> mimeTypes;

  /// Share-style filter (SEND/SENDTO present).
  bool get isShareTarget =>
      actions.contains('android.intent.action.SEND') ||
      actions.contains('android.intent.action.SENDTO');

  factory AppIntentFilterInfo.fromJson(Map<dynamic, dynamic> json) {
    List<String> strings(String key) {
      final value = json[key];
      return value is List
          ? value.map((entry) => entry.toString()).toList()
          : const [];
    }

    return AppIntentFilterInfo(
      actions: strings('actions'),
      categories: strings('categories'),
      schemes: strings('schemes'),
      hosts: strings('hosts'),
      mimeTypes: strings('mimeTypes'),
    );
  }

  Map<String, dynamic> toJson() => {
    'actions': actions,
    'categories': categories,
    'schemes': schemes,
    'hosts': hosts,
    'mimeTypes': mimeTypes,
  };
}

/// One exported activity and its intent filters.
class ExportedActivityInfo {
  const ExportedActivityInfo({
    required this.className,
    this.filters = const [],
  });

  /// Fully qualified activity class name.
  final String className;

  /// Intent filters declared on this activity.
  final List<AppIntentFilterInfo> filters;

  factory ExportedActivityInfo.fromJson(Map<dynamic, dynamic> json) {
    final filters = <AppIntentFilterInfo>[];
    final raw = json['filters'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) filters.add(AppIntentFilterInfo.fromJson(entry));
      }
    }
    return ExportedActivityInfo(
      className: json['className']?.toString() ?? '',
      filters: filters,
    );
  }

  Map<String, dynamic> toJson() => {
    'className': className,
    'filters': filters.map((filter) => filter.toJson()).toList(),
  };
}

/// One static shortcut declared by an app.
class DiscoveredShortcut {
  const DiscoveredShortcut({
    required this.id,
    this.shortLabel = '',
    this.longLabel = '',
    this.enabled = true,
    this.intentAction = '',
    this.intentData = '',
    this.targetPackage = '',
    this.targetClass = '',
    this.exported = true,
  });

  /// The shortcut's stable id.
  final String id;

  /// Short label shown by launchers.
  final String shortLabel;

  /// Long label shown by launchers.
  final String longLabel;

  /// Whether the app currently enables this shortcut.
  final bool enabled;

  /// Intent action the shortcut fires.
  final String intentAction;

  /// Intent data URI the shortcut fires, when any.
  final String intentData;

  /// Package the shortcut targets.
  final String targetPackage;

  /// Class the shortcut targets, expanded, when any.
  final String targetClass;

  /// False when the target component is not exported (never run it).
  final bool exported;

  /// Best spoken/written name for matching.
  String get displayLabel => longLabel.isNotEmpty ? longLabel : shortLabel;

  factory DiscoveredShortcut.fromJson(Map<dynamic, dynamic> json) {
    return DiscoveredShortcut(
      id: json['id']?.toString() ?? '',
      shortLabel: json['shortLabel']?.toString() ?? '',
      longLabel: json['longLabel']?.toString() ?? '',
      enabled: json['enabled'] != false,
      intentAction: json['intentAction']?.toString() ?? '',
      intentData: json['intentData']?.toString() ?? '',
      targetPackage: json['targetPackage']?.toString() ?? '',
      targetClass: json['targetClass']?.toString() ?? '',
      exported: json['exported'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'shortLabel': shortLabel,
    'longLabel': longLabel,
    'enabled': enabled,
    'intentAction': intentAction,
    'intentData': intentData,
    'targetPackage': targetPackage,
    'targetClass': targetClass,
    'exported': exported,
  };
}

/// One parameter of a Jinn App Contract action.
class JinnActionParameter {
  const JinnActionParameter({
    required this.name,
    this.type = 'string',
    this.required = true,
    this.description = '',
  });

  /// Parameter name used in intents and tool arguments.
  final String name;

  /// string, int, long, bool or double.
  final String type;

  /// Whether the caller must supply it.
  final bool required;

  /// Plain-English explanation for people and the model.
  final String description;

  factory JinnActionParameter.fromJson(Map<dynamic, dynamic> json) {
    return JinnActionParameter(
      name: json['name']?.toString() ?? '',
      type: json['type']?.toString() ?? 'string',
      required: json['required'] != false,
      description: json['description']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'type': type,
    'required': required,
    'description': description,
  };
}

/// One intent extra a Jinn action fills from a parameter.
class JinnActionExtra {
  const JinnActionExtra({
    required this.name,
    required this.from,
    this.type = 'string',
    this.value = '',
  });

  /// Extra key the target app reads.
  final String name;

  /// Parameter name the value comes from (empty for literal values).
  final String from;

  /// string, int, long, bool or double.
  final String type;

  /// Fixed literal value; wins over [from] when non-empty.
  final String value;

  factory JinnActionExtra.fromJson(Map<dynamic, dynamic> json) {
    return JinnActionExtra(
      name: json['name']?.toString() ?? '',
      from: json['from']?.toString() ?? '',
      type: json['type']?.toString() ?? 'string',
      value: json['value']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'from': from,
    'type': type,
    'value': value,
  };
}

/// How a Jinn action runs: one intent template.
class JinnActionIntent {
  const JinnActionIntent({
    this.action = '',
    this.data = '',
    this.targetPackage = '',
    this.targetClass = '',
    this.type = '',
    this.extras = const [],
  });

  /// Intent action, for example android.intent.action.VIEW.
  final String action;

  /// Data URI template; {param} placeholders are filled per call.
  final String data;

  /// Package the intent targets.
  final String targetPackage;

  /// Class the intent targets (expanded), when any.
  final String targetClass;

  /// MIME type, when any.
  final String type;

  /// Extras filled from parameters.
  final List<JinnActionExtra> extras;

  factory JinnActionIntent.fromJson(Map<dynamic, dynamic> json) {
    final extras = <JinnActionExtra>[];
    final raw = json['extras'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) extras.add(JinnActionExtra.fromJson(entry));
      }
    }
    return JinnActionIntent(
      action: json['action']?.toString() ?? '',
      data: json['data']?.toString() ?? '',
      targetPackage: json['targetPackage']?.toString() ?? '',
      targetClass: json['targetClass']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      extras: extras,
    );
  }

  Map<String, dynamic> toJson() => {
    'action': action,
    'data': data,
    'targetPackage': targetPackage,
    'targetClass': targetClass,
    'type': type,
    'extras': extras.map((extra) => extra.toJson()).toList(),
  };
}

/// One action declared through the Jinn App Contract.
class JinnAction {
  const JinnAction({
    required this.id,
    this.title = '',
    this.description = '',
    this.descriptionHi = '',
    this.risky = false,
    this.parameters = const [],
    required this.intent,
    this.exported = true,
  });

  /// Stable action id, such as create_note.
  final String id;

  /// Short human title.
  final String title;

  /// Plain-English description for people and the model.
  final String description;

  /// Optional Hindi description.
  final String descriptionHi;

  /// True when Pocket Jinn must confirm before running it.
  final bool risky;

  /// Parameters the action accepts.
  final List<JinnActionParameter> parameters;

  /// Intent template that runs it.
  final JinnActionIntent intent;

  /// False when the target component is not exported (never run it).
  final bool exported;

  /// Best spoken name: Hindi description first when present is handled by
  /// callers; the title is the stable display name.
  String get displayTitle => title.isEmpty ? id : title;

  factory JinnAction.fromJson(Map<dynamic, dynamic> json) {
    final parameters = <JinnActionParameter>[];
    final rawParams = json['parameters'];
    if (rawParams is List) {
      for (final entry in rawParams) {
        if (entry is Map) parameters.add(JinnActionParameter.fromJson(entry));
      }
    }
    final rawIntent = json['intent'];
    return JinnAction(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      descriptionHi: json['descriptionHi']?.toString() ?? '',
      risky: json['risky'] == true,
      parameters: parameters,
      intent: rawIntent is Map
          ? JinnActionIntent.fromJson(rawIntent)
          : const JinnActionIntent(),
      exported: json['exported'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'descriptionHi': descriptionHi,
    'risky': risky,
    'parameters': parameters.map((param) => param.toJson()).toList(),
    'intent': intent.toJson(),
    'exported': exported,
  };
}

/// Everything discovered about one package's declared capabilities.
class AppCapabilities {
  const AppCapabilities({
    required this.packageName,
    this.versionName = '',
    this.lastUpdateTimeMs = 0,
    this.exportedActivities = const [],
    this.nonExportedCount = 0,
    this.shortcuts = const [],
    this.jinnActions = const [],
  });

  /// Package this scan belongs to.
  final String packageName;

  /// versionName at scan time (cache freshness key).
  final String versionName;

  /// lastUpdateTime at scan time (cache freshness key).
  final int lastUpdateTimeMs;

  /// Exported activities with their intent filters.
  final List<ExportedActivityInfo> exportedActivities;

  /// Activities skipped because they are not exported.
  final int nonExportedCount;

  /// Static shortcuts declared by the app.
  final List<DiscoveredShortcut> shortcuts;

  /// Jinn App Contract actions declared by the app.
  final List<JinnAction> jinnActions;

  /// MIME types this app accepts through SEND/SENDTO filters.
  List<String> get shareMimeTypes {
    final types = <String>{};
    for (final activity in exportedActivities) {
      for (final filter in activity.filters) {
        if (filter.isShareTarget) types.addAll(filter.mimeTypes);
      }
    }
    return types.toList()..sort();
  }

  factory AppCapabilities.fromJson(Map<dynamic, dynamic> json) {
    final activities = <ExportedActivityInfo>[];
    final rawActivities = json['exportedActivities'];
    if (rawActivities is List) {
      for (final entry in rawActivities) {
        if (entry is Map) activities.add(ExportedActivityInfo.fromJson(entry));
      }
    }
    final shortcuts = <DiscoveredShortcut>[];
    final rawShortcuts = json['shortcuts'];
    if (rawShortcuts is List) {
      for (final entry in rawShortcuts) {
        if (entry is Map) shortcuts.add(DiscoveredShortcut.fromJson(entry));
      }
    }
    final actions = <JinnAction>[];
    final rawActions = json['jinnActions'];
    if (rawActions is List) {
      for (final entry in rawActions) {
        if (entry is Map) actions.add(JinnAction.fromJson(entry));
      }
    }
    return AppCapabilities(
      packageName: json['packageName']?.toString() ?? '',
      versionName: json['versionName']?.toString() ?? '',
      lastUpdateTimeMs: json['lastUpdateTime'] is num
          ? (json['lastUpdateTime'] as num).toInt()
          : 0,
      exportedActivities: activities,
      nonExportedCount: json['nonExportedCount'] is num
          ? (json['nonExportedCount'] as num).toInt()
          : 0,
      shortcuts: shortcuts,
      jinnActions: actions,
    );
  }

  Map<String, dynamic> toJson() => {
    'packageName': packageName,
    'versionName': versionName,
    'lastUpdateTime': lastUpdateTimeMs,
    'exportedActivities': exportedActivities
        .map((activity) => activity.toJson())
        .toList(),
    'nonExportedCount': nonExportedCount,
    'shortcuts': shortcuts.map((shortcut) => shortcut.toJson()).toList(),
    'jinnActions': jinnActions.map((action) => action.toJson()).toList(),
  };
}
