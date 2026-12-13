// What is this file for?
// Keeps all available tools in one simple registry for the model and app.

import 'dart:io';

import '../models/tool_call.dart';
import '../services/agent_loop_service.dart';
import '../services/android_tool_service.dart';
import '../services/app_capability_service.dart';
import '../services/app_inventory_service.dart';
import '../services/app_service.dart';
import '../services/maps_service.dart';
import '../services/tool_safety_guard.dart';
import '../services/weather_service.dart';
import 'add_app_alias_tool.dart';
import 'app_info_tool.dart';
import 'app_skills_info_tool.dart';
import 'base_tool.dart';
import 'battery_level_tool.dart';
import 'calculator_tool.dart';
import 'call_test_contact_tool.dart';
import 'clear_commands_tool.dart';
import 'count_apps_tool.dart';
import 'current_time_tool.dart';
import 'delete_temp_files_tool.dart';
import 'device_info_tool.dart';
import 'get_weather_tool.dart';
import 'has_app_tool.dart';
import 'list_app_capabilities_tool.dart';
import 'list_apps_tool.dart';
import 'navigate_to_tool.dart';
import 'open_app_settings_tool.dart';
import 'open_app_tool.dart';
import 'open_play_store_tool.dart';
import 'recent_apps_tool.dart';
import 'run_agent_task_tool.dart';
import 'run_app_action_tool.dart';
import 'run_app_capability_tool.dart';
import 'search_nearby_tool.dart';
import 'send_sms_tool.dart';
import 'share_my_location_tool.dart';
import 'show_on_map_tool.dart';
import 'set_alarm_tool.dart';
import 'stop_everything_tool.dart';
import 'turn_off_wake_tool.dart';
import 'teach_mode_tool.dart';
import 'uninstall_app_tool.dart';

/// Stores tools, creates declarations and safely dispatches calls.
class ToolRegistry {
  ToolRegistry({
    required void Function() clearCommands,
    required AndroidToolService androidTools,
    Future<void> Function()? stopVoice,
    Future<void> Function()? stopWake,
    Future<Directory> Function()? tempDirectory,
    MapsService? maps,
    AppService? apps,
    WeatherService? weather,
    AppInventoryService? inventory,
    AppCapabilityService? capabilities,
    AgentLoopService? agent,
  }) {
    final inv = inventory ?? AppInventoryService();
    final caps = capabilities ?? AppCapabilityService(inventory: inv);
    _tools = [
      const CurrentTimeTool(),
      ClearCommandsTool(clearCommands: clearCommands),
      CallTestContactTool(androidTools: androidTools),
      SendSmsTool(androidTools: androidTools),
      BatteryLevelTool(androidTools: androidTools),
      const CalculatorTool(),
      SetAlarmTool(androidTools: androidTools),
      StopEverythingTool(
        stopVoice: stopVoice ?? () async {},
        clearCommands: clearCommands,
      ),
      DeleteTempFilesTool(
        directory: tempDirectory ?? () async => Directory.systemTemp,
      ),
      TurnOffWakeTool(stopWake: stopWake ?? () async {}),
      GetWeatherTool(weather: weather ?? WeatherService()),
      OpenAppTool(apps: apps ?? const AppService(), inventory: inv),
      NavigateToTool(maps: maps ?? const MapsService()),
      SearchNearbyTool(maps: maps ?? const MapsService()),
      ShowOnMapTool(maps: maps ?? const MapsService()),
      ShareMyLocationTool(maps: maps ?? const MapsService()),
      ListAppsTool(inventory: inv),
      HasAppTool(inventory: inv),
      AppInfoTool(inventory: inv),
      RecentAppsTool(inventory: inv),
      CountAppsTool(inventory: inv),
      OpenAppSettingsTool(inventory: inv),
      UninstallAppTool(inventory: inv),
      DeviceInfoTool(inventory: inv),
      OpenPlayStoreTool(inventory: inv),
      AppSkillsInfoTool(inventory: inv),
      RunAppActionTool(inventory: inv),
      AddAppAliasTool(inventory: inv),
      ListAppCapabilitiesTool(inventory: inv, capabilities: caps),
      RunAppCapabilityTool(inventory: inv, capabilities: caps),
      if (agent != null) RunAgentTaskTool(inventory: inv, agent: agent),
      if (agent != null) TeachModeTool(agent: agent),
    ];
  }

  late final List<BaseTool> _tools;

  /// Returns every tool the app can execute (routed, model, or debug).
  List<BaseTool> get tools => List.unmodifiable(_tools);

  /// Stage 10 tools answered deterministically by the code router. They
  /// stay fully executable through [find]/[execute], but are deliberately
  /// NOT declared to the model: the pinned 270M brain has a 1024-token
  /// window, and declaring the extra tools overflowed it — even just the
  /// one generic run_app_action tipped the original set over, failing
  /// ordinary commands like "battery level" with a context-limit error.
  /// The router covers their phrasings, so the model keeps exactly the
  /// original pre-Stage-10 tool set that was verified to fit.
  static const Set<String> codeRoutedToolNames = {
    'list_apps',
    'has_app',
    'app_info',
    'recent_apps',
    'count_apps',
    'open_app_settings',
    'uninstall_app',
    'device_info',
    'open_play_store',
    'app_skills_info',
    'add_app_alias',
    'run_app_action',
    'list_app_capabilities',
    'run_app_capability',
    'run_agent_task',
    'teach_mode',
  };

  /// Returns only the tools declared to the language model.
  List<BaseTool> get modelTools => List.unmodifiable(
    _tools.where((tool) => !codeRoutedToolNames.contains(tool.name)),
  );

  /// Finds a tool by its model-facing name.
  BaseTool? find(String name) {
    for (final tool in _tools) {
      if (tool.name == name) return tool;
    }
    return null;
  }

  /// Executes a call, after applying the hard safety guard.
  Future<Map<String, dynamic>> execute(ToolCall call) async {
    final refusal = const ToolSafetyGuard().refusalFor(call);
    if (refusal != null) {
      return {'status': 'blocked', 'error': refusal};
    }
    final tool = find(call.tool);
    if (tool == null) return {'status': 'error', 'error': 'Unknown tool.'};
    return tool.run(call.arguments);
  }
}
