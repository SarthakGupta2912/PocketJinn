// What is this file for?
// Stage 11 checks with FAKE screens only: blocked-app safety, recipe
// building from teach events, locator matching, and a scripted agent
// loop (tap → done) with a recorded draft recipe. No real apps, no
// model, no device needed.

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/models/installed_app.dart';
import 'package:pocket_jinn/models/recipe.dart';
import 'package:pocket_jinn/services/agent_loop_service.dart';
import 'package:pocket_jinn/services/agent_safety.dart';
import 'package:pocket_jinn/services/app_inventory_service.dart';
import 'package:pocket_jinn/services/recipe_service.dart';

/// Minimal inventory fake with one demo app.
class MiniInventory extends AppInventoryService {
  MiniInventory(this._apps);

  final List<InstalledApp> _apps;

  @override
  List<InstalledApp> get apps => _apps;

  @override
  Future<List<InstalledApp>> ensureApps() async => _apps;

  @override
  Future<String> openApp(InstalledApp app, {bool freshStart = false}) async =>
      'Opening ${app.label}.';
}

/// Agent fake: scripted screens and model answers, recorded actions.
class FakeAgent extends AgentLoopService {
  FakeAgent({required super.inventory, required this.replies})
    : super(askRaw: _scripted(replies));

  final List<String> replies;
  final List<AgentObservation> screens = <AgentObservation>[];
  final List<Map<String, Object?>> performed = <Map<String, Object?>>[];
  int observeCount = 0;
  int screenIndex = 0;

  static Future<String> Function(String) _scripted(List<String> replies) {
    var index = 0;
    return (prompt) async {
      final reply =
          replies[index < replies.length ? index : replies.length - 1];
      index++;
      return reply;
    };
  }

  @override
  Future<bool> isEnabled() async => true;

  @override
  Future<AgentObservation?> observe() async {
    observeCount++;
    if (screens.isEmpty) return null;
    final at = screenIndex < screens.length ? screenIndex : screens.length - 1;
    return screens[at];
  }

  @override
  Future<bool> performAction(Map<String, Object?> request) async {
    performed.add(request);
    if (screenIndex < screens.length - 1) screenIndex++;
    return true;
  }
}

AgentObservation screen(
  String pkg,
  String activity,
  List<AgentNode> nodes, {
  bool blocked = false,
}) {
  return AgentObservation(
    packageName: pkg,
    activity: activity,
    nodes: nodes,
    blocked: blocked,
    blockReason: blocked ? 'blocked screen' : '',
  );
}

AgentNode node(
  int id,
  String text, {
  String role = 'Button',
  String viewId = '',
  bool password = false,
  List<int> path = const [0],
}) {
  return AgentNode(
    id: id,
    role: role,
    className: 'android.widget.$role',
    text: text,
    viewId: viewId.split('/').last,
    viewIdFull: viewId,
    clickable: true,
    editable: role == 'EditText',
    password: password,
    parentPath: path,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('agent safety', () {
    test('blocked packages and deny list refuse', () {
      final deny = AgentDenyListStore();
      expect(deny.isBlocked('com.phonepe.app'), isTrue);
      expect(deny.isBlocked('com.example.safe'), isFalse);
      expect(
        blockedScreenReason(
          packageName: 'com.example.safe',
          activity: 'Main',
          texts: const ['Pay now'],
          hasPasswordField: false,
          denyList: deny,
        ),
        isNotNull,
      );
      expect(
        blockedScreenReason(
          packageName: 'com.example.safe',
          activity: 'Main',
          texts: const ['Hello'],
          hasPasswordField: true,
          denyList: deny,
        ),
        contains('password'),
      );
      expect(
        blockedScreenReason(
          packageName: 'com.android.settings',
          activity: 'com.android.settings.SecuritySettings',
          texts: const ['Security'],
          hasPasswordField: false,
          denyList: deny,
        ),
        contains('security'),
      );
      expect(
        blockedScreenReason(
          packageName: 'com.example.safe',
          activity: 'Main',
          texts: const ['Hello there'],
          hasPasswordField: false,
          denyList: deny,
        ),
        isNull,
      );
    });

    test('Settings home is allowed even with security rows on screen', () {
      final deny = AgentDenyListStore();
      expect(
        blockedScreenReason(
          packageName: 'com.android.settings',
          activity: 'com.android.settings.Settings',
          texts: const [
            'Settings',
            'Connections',
            'Display',
            'Lock screen',
            'Screen lock type',
            'Biometrics and security',
            'Face recognition • Fingerprints',
          ],
          hasPasswordField: false,
          denyList: deny,
        ),
        isNull,
      );
      expect(
        blockedScreenReason(
          packageName: 'com.android.settings',
          activity: r'com.android.settings.Settings$DisplaySettingsActivity',
          texts: const ['Display', 'Lock screen', 'Biometrics and security'],
          hasPasswordField: false,
          denyList: deny,
          selectedTexts: const ['Display'],
        ),
        isNull,
      );
    });

    test('Settings security and lock-screen pages are refused', () {
      final deny = AgentDenyListStore();
      expect(
        blockedScreenReason(
          packageName: 'com.android.settings',
          activity: r'com.android.settings.Settings$LockScreenSettingsActivity',
          texts: const ['Lock screen', 'Screen lock type'],
          hasPasswordField: false,
          denyList: deny,
        ),
        contains('security'),
      );
      expect(
        blockedScreenReason(
          packageName: 'com.android.settings',
          activity:
              r'com.android.settings.Settings'
              r'$BiometricsSecurityDashboardActivity',
          texts: const ['Biometrics and security'],
          hasPasswordField: false,
          denyList: deny,
        ),
        contains('security'),
      );
      // Fallback when the window class is not an activity name: the
      // highlighted Settings row still tells us the page.
      expect(
        blockedScreenReason(
          packageName: 'com.android.settings',
          activity: 'android.widget.FrameLayout',
          texts: const ['Lock screen', 'Biometrics and security'],
          hasPasswordField: false,
          denyList: deny,
          selectedTexts: const ['Biometrics and security'],
        ),
        contains('security'),
      );
    });

    test('risky action words need confirmation', () {
      expect(isRiskyActionText('Send message'), isTrue);
      expect(isRiskyActionText('Delete photo'), isTrue);
      expect(isRiskyActionText('Save note'), isFalse);
    });
  });

  group('recipes from teach events', () {
    test('builds tap/type steps, skips passwords, signs the last step', () {
      final recipe = RecipeService.buildFromTeachEvents(
        events: [
          {
            'action': 'window',
            'packageName': 'com.example.jinn',
            'activity': 'Main',
          },
          {
            'action': 'tap',
            'packageName': 'com.example.jinn',
            'viewId': 'com.example.jinn:id/add',
            'text': 'Add note',
            'description': '',
            'className': 'Button',
            'centerX': 100,
            'centerY': 200,
          },
          {
            'action': 'type',
            'packageName': 'com.example.jinn',
            'viewId': 'com.example.jinn:id/title',
            'text': 'Shopping',
            'description': 'Note title input',
            'className': 'EditText',
            'centerX': 100,
            'centerY': 300,
          },
          {
            'action': 'tap',
            'packageName': 'com.example.jinn',
            'viewId': 'com.example.jinn:id/password',
            'text': 'secret',
            'description': '',
            'className': 'Button',
            'isPassword': true,
          },
          {
            'action': 'window',
            'packageName': 'com.example.jinn',
            'activity': 'Done',
          },
        ],
        taskName: 'add a shopping note',
        packageName: 'com.example.jinn',
        appLabel: 'Jinn Demo',
        versionName: '1.0',
      );
      expect(recipe.steps, hasLength(2));
      expect(recipe.steps[0].action, 'tap');
      expect(recipe.steps[1].action, 'type');
      expect(recipe.steps[1].locator!.viewId, contains('title'));
      // The typed value is the step text, not part of the locator, so
      // replay cannot mistake a result row with the same word for the box.
      expect(recipe.steps[1].locator!.text, isEmpty);
      expect(recipe.steps[1].text, 'Shopping');
      expect(recipe.steps.last.expected!.activity, 'Done');
      expect(recipe.toJson()['taskName'], 'add a shopping note');
    });

    test('keystrokes merge, duplicate taps dedupe, scrolls recorded', () {
      Map<dynamic, dynamic> typeEvent(String text) => {
        'action': 'type',
        'viewId': 'com.example.jinn:id/title',
        'text': text,
        'description': 'Note title input',
        'className': 'EditText',
      };
      const tapEvent = {
        'action': 'tap',
        'viewId': 'com.example.jinn:id/add',
        'text': 'Add note',
        'description': '',
        'className': 'Button',
      };
      final recipe = RecipeService.buildFromTeachEvents(
        events: [
          tapEvent,
          tapEvent,
          {'action': 'scroll', 'direction': 'down'},
          {'action': 'scroll', 'direction': 'down'},
          typeEvent('S'),
          typeEvent('Sh'),
          typeEvent('Shopping'),
        ],
        taskName: 'add a shopping note',
        packageName: 'com.example.jinn',
        appLabel: 'Jinn Demo',
        versionName: '1.0',
        finalSignature: const ScreenSignature(
          packageName: 'com.example.jinn',
          activity: 'Done',
          keyTexts: ['Saved'],
        ),
      );
      expect(recipe.steps.map((s) => s.action), ['tap', 'scroll', 'type']);
      expect(recipe.steps.last.text, 'Shopping');
      expect(recipe.steps.last.expected!.keyTexts, ['Saved']);
      expect(recipe.steps.last.expected!.activity, 'Done');
    });

    test('drops the layout-change scroll recorded after the last tap', () {
      final recipe = RecipeService.buildFromTeachEvents(
        events: [
          const {
            'action': 'tap',
            'viewId': 'com.example.jinn:id/add',
            'text': 'Add note',
            'className': 'Button',
          },
          const {'action': 'scroll', 'direction': 'down'},
          const {'action': 'window', 'packageName': 'com.example.jinn'},
          const {'action': 'scroll', 'direction': 'down'},
        ],
        taskName: 'add a note',
        packageName: 'com.example.jinn',
        appLabel: 'Jinn Demo',
        versionName: '1.0',
      );
      expect(recipe.steps.map((s) => s.action), ['tap']);
      expect(recipe.steps.last.expected, isNotNull);
    });

    test('locator matching prefers semantic hints over position', () {
      final nodes = [
        node(0, 'Cancel', viewId: 'com.example:id/cancel', path: [0, 0]),
        node(1, 'Save', viewId: 'com.example:id/save', path: [0, 1]),
      ];
      final byId = RecipeService.findNode(
        nodes,
        const NodeLocator(viewId: 'com.example:id/save', text: 'Save'),
      );
      expect(byId?.id, 1);
      final byText = RecipeService.findNode(
        nodes,
        const NodeLocator(text: 'Cancel'),
      );
      expect(byText?.id, 0);
      expect(
        RecipeService.findNode(
          nodes,
          const NodeLocator(centerX: 5, centerY: 5),
        ),
        isNull,
      );
      // Same view-id suffix in another package still counts.
      final suffix = RecipeService.findNode(
        nodes,
        const NodeLocator(viewId: 'other.pkg:id/save', className: 'Button'),
      );
      expect(suffix?.id, 1);
      // A click may arrive from a child TextView while the screen only
      // exposes the clickable Button parent by its description.
      final descriptionNodes = [
        const AgentNode(
          id: 0,
          role: 'Button',
          className: 'android.widget.Button',
          description: 'Search settings',
          clickable: true,
          parentPath: [0, 1, 1],
        ),
      ];
      expect(
        RecipeService.findNode(
          descriptionNodes,
          const NodeLocator(
            text: 'Search settings',
            description: 'Search settings',
            className: 'TextView',
          ),
        )?.id,
        0,
      );
      // A typed value in a text box is not a label: tapping "Display"
      // must pick the result row, not the search box showing "display".
      final searchNodes = [
        const AgentNode(
          id: 0,
          role: 'AutoCompleteTextView',
          className: 'android.widget.AutoCompleteTextView',
          text: 'display',
          editable: true,
          clickable: true,
          parentPath: [0, 1, 1],
        ),
        node(1, 'Display', role: 'LinearLayout', path: [0, 3, 4]),
      ];
      expect(
        RecipeService.findNode(
          searchNodes,
          const NodeLocator(text: 'Display', className: 'LinearLayout'),
        )?.id,
        1,
      );
    });

    test('replay scrolls to find a below-fold target', () async {
      final inventory = MiniInventory([
        InstalledApp(
          label: 'Jinn Demo',
          packageName: 'com.example.jinn',
          versionName: '1.0',
          firstInstallTime: DateTime(2026),
          lastUpdateTime: DateTime(2026),
        ),
      ]);
      final agent = FakeAgent(
        inventory: inventory,
        replies: ['{"action":"done"}'],
      );
      agent.screens.addAll([
        screen('com.example.jinn', 'Main', [
          node(0, 'Header'),
          const AgentNode(id: 1, role: 'List', scrollable: true, text: 'List'),
        ]),
        screen('com.example.jinn', 'Main', [
          node(0, 'Target row'),
          const AgentNode(id: 1, role: 'List', scrollable: true, text: 'List'),
        ]),
      ]);
      final recipe = Recipe(
        id: 'test-scroll',
        taskName: 'tap target row',
        packageName: 'com.example.jinn',
        appLabel: 'Jinn Demo',
        versionName: '1.0',
        steps: const [
          RecipeStep(
            action: 'tap',
            locator: NodeLocator(text: 'Target row'),
          ),
        ],
      );
      final result = await agent.replayRecipe(recipe);
      expect(result.success, isTrue, reason: result.message);
      expect(
        agent.performed.map((r) => r['action']),
        containsAll(['scroll', 'tap']),
      );
    });

    test(
      'replay skips a recorded scroll when the next target is visible',
      () async {
        final inventory = MiniInventory([
          InstalledApp(
            label: 'Jinn Demo',
            packageName: 'com.example.jinn',
            versionName: '1.0',
            firstInstallTime: DateTime(2026),
            lastUpdateTime: DateTime(2026),
          ),
        ]);
        final agent = FakeAgent(
          inventory: inventory,
          replies: ['{"action":"done"}'],
        );
        // Settings-style layout change: the pane switch reported a scroll
        // event while teaching, but the Dark button is already visible.
        agent.screens.add(
          screen('com.example.jinn', 'Display', [
            node(0, 'Dark', viewId: 'com.example.jinn:id/dark'),
          ]),
        );
        final recipe = Recipe(
          id: 'test-skip-scroll',
          taskName: 'choose dark mode',
          packageName: 'com.example.jinn',
          appLabel: 'Jinn Demo',
          versionName: '1.0',
          steps: const [
            RecipeStep(action: 'scroll', direction: 'down'),
            RecipeStep(
              action: 'tap',
              locator: NodeLocator(text: 'Dark'),
            ),
          ],
        );
        final result = await agent.replayRecipe(recipe);
        expect(result.success, isTrue, reason: result.message);
        expect(agent.performed.map((r) => r['action']), ['tap']);
      },
    );

    test('replay typing lands in the text field, not a matching row', () async {
      final inventory = MiniInventory([
        InstalledApp(
          label: 'Jinn Demo',
          packageName: 'com.example.jinn',
          versionName: '1.0',
          firstInstallTime: DateTime(2026),
          lastUpdateTime: DateTime(2026),
        ),
      ]);
      final agent = FakeAgent(
        inventory: inventory,
        replies: ['{"action":"done"}'],
      );
      agent.screens.add(
        screen('com.android.settings', 'Search', [
          node(0, 'Display', path: [0, 3, 4]),
          AgentNode(
            id: 1,
            role: 'EditText',
            className: 'android.widget.EditText',
            viewId: 'search_src_text',
            viewIdFull: 'com.android.settings.intelligence:id/search_src_text',
            editable: true,
            focused: true,
            parentPath: const [0, 1, 1],
          ),
        ]),
      );
      final recipe = Recipe(
        id: 'test-type-field',
        taskName: 'search display settings',
        packageName: 'com.android.settings',
        appLabel: 'Settings',
        versionName: '12',
        steps: const [
          RecipeStep(
            action: 'type',
            locator: NodeLocator(parentPath: [0, 1, 1]),
            text: 'display',
          ),
        ],
      );
      final result = await agent.replayRecipe(recipe);
      expect(result.success, isTrue, reason: result.message);
      expect(agent.performed.single['action'], 'type');
      expect(agent.performed.single['nodeId'], 1);
      expect(agent.performed.single['text'], 'display');
    });

    test(
      'replay typing ignores a wrapper view that looks like the box',
      () async {
        final inventory = MiniInventory([
          InstalledApp(
            label: 'Jinn Demo',
            packageName: 'com.example.jinn',
            versionName: '1.0',
            firstInstallTime: DateTime(2026),
            lastUpdateTime: DateTime(2026),
          ),
        ]);
        final agent = FakeAgent(
          inventory: inventory,
          replies: ['{"action":"done"}'],
        );
        agent.screens.add(
          screen('com.android.settings', 'Search', [
            const AgentNode(
              id: 0,
              role: 'LinearLayoutCompat',
              className: 'androidx.appcompat.widget.LinearLayoutCompat',
              clickable: true,
              parentPath: [0, 1, 1],
            ),
            AgentNode(
              id: 1,
              role: 'AutoCompleteTextView',
              className: 'android.widget.AutoCompleteTextView',
              editable: true,
              focused: true,
              parentPath: [0, 1, 1],
            ),
          ]),
        );
        final recipe = Recipe(
          id: 'test-type-wrapper',
          taskName: 'search display settings',
          packageName: 'com.android.settings',
          appLabel: 'Settings',
          versionName: '12',
          steps: const [
            RecipeStep(
              action: 'type',
              locator: NodeLocator(
                className: 'LinearLayoutCompat',
                parentPath: [0, 1, 1],
              ),
              text: 'display',
            ),
          ],
        );
        final result = await agent.replayRecipe(recipe);
        expect(result.success, isTrue, reason: result.message);
        expect(agent.performed.single['nodeId'], 1);
        expect(agent.performed.single['text'], 'display');
      },
    );
  });

  group('agent loop with a scripted fake screen', () {
    late MiniInventory inventory;

    setUp(() {
      inventory = MiniInventory([
        InstalledApp(
          label: 'Jinn Demo',
          packageName: 'com.example.jinn',
          versionName: '1.0',
          firstInstallTime: DateTime(2026),
          lastUpdateTime: DateTime(2026),
        ),
      ]);
    });

    test('tap then done succeeds and records a draft recipe', () async {
      final agent = FakeAgent(
        inventory: inventory,
        replies: [
          '{"action":"tap","nodeId":0,"thought":"tap add"}',
          '{"action":"done"}',
        ],
      );
      agent.screens.addAll([
        screen('com.example.jinn', 'Main', [node(0, 'Add note')]),
        screen('com.example.jinn', 'Editor', [node(0, 'Saved')]),
      ]);
      final result = await agent.runTask(
        goal: 'add a note',
        packageName: 'com.example.jinn',
        appLabel: 'Jinn Demo',
      );
      expect(result.success, isTrue, reason: result.message);
      expect(agent.performed.single['action'], 'tap');
      expect(result.draftRecipe, isNotNull);
      expect(result.draftRecipe!.steps, hasLength(1));
      expect(result.draftRecipe!.steps.single.locator!.text, 'Add note');
    });

    test('blocked screen refuses without acting', () async {
      final agent = FakeAgent(
        inventory: inventory,
        replies: ['{"action":"done"}'],
      );
      agent.screens.add(
        screen('com.phonepe.app', 'Pay', [node(0, 'Pay now')], blocked: true),
      );
      final result = await agent.runTask(
        goal: 'pay something',
        packageName: 'com.phonepe.app',
      );
      expect(result.success, isFalse);
      expect(result.message, contains('blocked'));
      expect(agent.performed, isEmpty);
    });

    test('invalid model reply fails honestly after one retry', () async {
      final agent = FakeAgent(
        inventory: inventory,
        replies: ['not json at all', 'still not json'],
      );
      agent.screens.add(
        screen('com.example.jinn', 'Main', [node(0, 'Add note')]),
      );
      final result = await agent.runTask(goal: 'add a note');
      expect(result.success, isFalse);
      expect(result.message, contains('safe next step'));
    });
  });

  group('audit log', () {
    test('entry describes itself without secrets', () {
      const entry = AuditEntry(
        timeMs: 0,
        app: 'Jinn Demo',
        rung: 4,
        actions: ['tap "Add note"'],
        result: 'success',
      );
      expect(entry.describe(), contains('rung 4'));
      expect(entry.describe(), contains('success'));
    });
  });
}
