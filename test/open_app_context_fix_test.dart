// What is this file for?
// Regression checks for two reported failures: opening an app falling
// through to the model and dying with a context-limit exception, and
// numeric-parse ("Invalid double") errors leaking to the user. The fix
// shape: code-routed tools stay out of the model declaration, open
// phrasings with fillers route by code, and engine failures are named
// and converted to friendly replies.

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/services/agent_loop_service.dart';
import 'package:pocket_jinn/services/android_tool_service.dart';
import 'package:pocket_jinn/services/app_inventory_service.dart';
import 'package:pocket_jinn/services/app_question_router.dart';
import 'package:pocket_jinn/services/command_shortcuts.dart';
import 'package:pocket_jinn/services/llm_service.dart';
import 'package:pocket_jinn/tools/tool_registry.dart';

void main() {
  group('open phrasings route by code, never to the model', () {
    for (final phrase in [
      'open YouTube',
      'please open YouTube',
      'hey jinn open WhatsApp',
      'Hey Jinn, open Spotify',
      'can you open Spotify',
      'could you open Chrome please',
      'open the YouTube app',
      'open my WhatsApp',
      'start Chrome',
      'YouTube kholo',
      'YouTube chalu karo',
      'open karo YouTube',
    ]) {
      test('"$phrase"', () {
        final call = routeAppCommand(phrase);
        expect(call?.tool, 'open_app', reason: phrase);
      });
    }
  });

  group('play phrasings route by code', () {
    test('"play a video on YouTube" searches YouTube', () {
      final call = routeAppCommand('play a video on YouTube')!;
      expect(call.tool, 'run_app_action');
      expect(call.arguments['action'], 'play_search');
      expect(call.arguments['app'], contains('youtube'));
    });

    test('"YouTube par funny video chalao" searches YouTube', () {
      final call = routeAppCommand('YouTube par funny video chalao')!;
      expect(call.tool, 'run_app_action');
      expect(call.arguments['action'], 'play_search');
      expect(call.arguments['app'], contains('youtube'));
      expect(call.arguments['query'], contains('funny video'));
    });
  });

  group('compound open-and-search goes to one app', () {
    test('"open chrome and search for cars" searches in Chrome', () {
      final call = routeAppCommand('open chrome and search for cars')!;
      expect(call.tool, 'run_app_action');
      expect(call.arguments['action'], 'search');
      expect(call.arguments['app'], contains('chrome'));
      expect(call.arguments['query'], 'cars');
    });

    test('"open YouTube and search for funny videos"', () {
      final call = routeAppCommand('open YouTube and search for funny videos')!;
      expect(call.tool, 'run_app_action');
      expect(call.arguments['app'], contains('youtube'));
      expect(call.arguments['query'], contains('funny videos'));
    });

    test('"open Spotify and play Arijit Singh"', () {
      final call = routeAppCommand('open Spotify and play Arijit Singh')!;
      expect(call.arguments['action'], 'play_search');
      expect(call.arguments['app'], contains('spotify'));
    });

    test('bare web search goes to the browser, not maps', () {
      final call = routeAppCommand('search for cars')!;
      expect(call.tool, 'run_app_action');
      expect(call.arguments['action'], 'search');
      expect(call.arguments['category'], 'browser');
      expect(call.arguments['query'], 'cars');
    });

    test('named-app bare search stays in that app', () {
      final call = routeAppCommand('search for funny cats on YouTube')!;
      expect(call.arguments['app'], contains('youtube'));
      expect(call.arguments.containsKey('category'), isFalse);
    });

    test('place searches stay with the map tools', () {
      expect(routeAppCommand('search for a petrol pump near me'), isNull);
      expect(routeAppCommand('find a restaurant near me'), isNull);
    });
  });

  group('model tool declarations fit the token window', () {
    test('code-routed tools are executable but not model-declared', () {
      final registry = ToolRegistry(
        clearCommands: () {},
        androidTools: const AndroidToolService(),
        agent: AgentLoopService(
          inventory: AppInventoryService(),
          askRaw: (_) async => '',
        ),
      );
      final modelNames = registry.modelTools.map((tool) => tool.name).toSet();
      for (final routed in ToolRegistry.codeRoutedToolNames) {
        expect(modelNames, isNot(contains(routed)), reason: routed);
        expect(registry.find(routed), isNotNull, reason: routed);
      }
      expect(modelNames, contains('open_app'));
      expect(modelNames, contains('get_battery_level'));
      // Even the one generic Stage 10 tool tipped the window over on
      // device, so it is code-routed only like the rest.
      expect(modelNames, isNot(contains('run_app_action')));
    });

    test('shortcut opens common apps without the model', () {
      for (final phrase in ['open spotify', 'open whatsapp', 'open youtube']) {
        expect(commandShortcut(phrase)?.tool, 'open_app', reason: phrase);
      }
    });
  });

  group('engine error classification', () {
    test('context-limit wordings are recognised', () {
      expect(
        isContextLimitError(Exception('ContextLimitException: 1076 >= 1024')),
        isTrue,
      );
      expect(isContextLimitError(Exception('token limit exceeded')), isTrue);
      expect(isContextLimitError(Exception('other failure')), isFalse);
    });

    test('invalid-double wordings are recognised', () {
      expect(
        isInvalidDoubleError(const FormatException('Invalid double', 'abc')),
        isTrue,
      );
      expect(isInvalidDoubleError(Exception('Invalid double')), isTrue);
      expect(isInvalidDoubleError(Exception('permission denied')), isFalse);
    });
  });
}
