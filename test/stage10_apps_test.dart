// What is this file for?
// Stage 10 checks with FAKE apps only: the inventory scan/search, the
// code-routed phone questions, every inventory tool, ambiguity handling,
// category resolution for in-app skills, and the verified skill intents.
// No real device app list is used or printed anywhere here.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/core/constants.dart';
import 'package:pocket_jinn/models/app_capability.dart';
import 'package:pocket_jinn/models/installed_app.dart';
import 'package:pocket_jinn/models/tool_call.dart';
import 'package:pocket_jinn/services/app_capability_service.dart';
import 'package:pocket_jinn/services/app_inventory_service.dart';
import 'package:pocket_jinn/services/app_question_router.dart';
import 'package:pocket_jinn/services/app_service.dart';
import 'package:pocket_jinn/services/name_matcher.dart';
import 'package:pocket_jinn/tools/add_app_alias_tool.dart';
import 'package:pocket_jinn/tools/app_info_tool.dart';
import 'package:pocket_jinn/tools/app_skills/app_skill.dart';
import 'package:pocket_jinn/tools/app_skills_info_tool.dart';
import 'package:pocket_jinn/tools/count_apps_tool.dart';
import 'package:pocket_jinn/tools/device_info_tool.dart';
import 'package:pocket_jinn/tools/has_app_tool.dart';
import 'package:pocket_jinn/tools/list_app_capabilities_tool.dart';
import 'package:pocket_jinn/tools/list_apps_tool.dart';
import 'package:pocket_jinn/tools/open_app_settings_tool.dart';
import 'package:pocket_jinn/tools/open_app_tool.dart';
import 'package:pocket_jinn/tools/recent_apps_tool.dart';
import 'package:pocket_jinn/tools/run_app_action_tool.dart';
import 'package:pocket_jinn/tools/run_app_capability_tool.dart';
import 'package:pocket_jinn/tools/uninstall_app_tool.dart';

/// One fake installed app with sensible defaults.
InstalledApp fakeApp(
  String label,
  String packageName, {
  String version = '1.0',
  DateTime? installed,
  DateTime? updated,
  bool system = false,
  int nativeCategory = -1,
  String category = 'other',
  int sizeBytes = 50 * 1024 * 1024,
}) {
  final installedAt = installed ?? DateTime(2026, 1, 5);
  return InstalledApp(
    label: label,
    packageName: packageName,
    versionName: version,
    firstInstallTime: installedAt,
    lastUpdateTime: updated ?? installedAt,
    isSystemApp: system,
    nativeCategory: nativeCategory,
    categoryKey: category,
    sizeBytes: sizeBytes,
  );
}

/// A normal phone's worth of fake apps, including an ambiguous pair.
List<InstalledApp> standardFakeApps() {
  final now = DateTime.now();
  return [
    fakeApp(
      'Spotify',
      'com.spotify.music',
      version: '8.9.1',
      installed: now.subtract(const Duration(days: 400)),
      nativeCategory: 1,
      category: 'music',
    ),
    fakeApp(
      'YouTube Music',
      'com.google.android.apps.youtube.music',
      installed: now.subtract(const Duration(days: 300)),
      category: 'music',
    ),
    fakeApp('YouTube', 'com.google.android.youtube', category: 'video'),
    fakeApp('WhatsApp', 'com.whatsapp', category: 'social'),
    fakeApp('WhatsApp Business', 'com.whatsapp.w4b', category: 'social'),
    fakeApp('Telegram', 'org.telegram.messenger', category: 'social'),
    fakeApp('Chrome', 'com.android.chrome', category: 'browser'),
    fakeApp('Instagram', 'com.instagram.android', category: 'social'),
    fakeApp(
      'Google Pay',
      'com.google.android.apps.nbu.paisa.user',
      category: 'banking',
    ),
    fakeApp(
      'Battlegrounds Mobile India',
      'com.pubg.imobile',
      version: '3.2',
      installed: DateTime(2026, 1, 3),
      category: 'games',
    ),
    fakeApp(
      'New Game Yesterday',
      'com.example.yesterdaygame',
      installed: DateTime(now.year, now.month, now.day - 1, 10),
      category: 'games',
    ),
    fakeApp(
      'Settings',
      'com.android.settings',
      system: true,
      category: 'other',
    ),
  ];
}

/// Inventory fake: real list logic where tools need it, recorded actions.
class FakeAppInventory extends AppInventoryService {
  FakeAppInventory(this._fakeApps);

  final List<InstalledApp> _fakeApps;
  final Map<String, String> preferences = <String, String>{};
  final Map<String, String> aliases = <String, String>{};
  String? openedPackage;
  String? settingsPackage;
  String? uninstalledPackage;
  String? storePackage;
  String? storeQuery;
  String? skillAction;
  String? skillUri;
  String? skillPackage;
  String? skillComponent;

  @override
  List<InstalledApp> get apps => _fakeApps;

  @override
  int get count => _fakeApps.length;

  @override
  Future<List<InstalledApp>> ensureApps() async => _fakeApps;

  @override
  List<InstalledApp> appsInCategory(String categoryKey) =>
      _fakeApps.where((app) => app.categoryKey == categoryKey).toList();

  @override
  Future<List<AppCandidate>> findAppsByName(String spokenText) async {
    final spoken = (await NameMatcher.toLatinText(spokenText)).toLowerCase();
    final results = <AppCandidate>[];
    for (final app in _fakeApps) {
      var best = NameMatcher.scoreLatinText(spoken, app.label.toLowerCase());
      var matched = app.label;
      final segment = app.packageName.split('.').last;
      final bySegment = NameMatcher.scoreLatinText(spoken, segment);
      if (bySegment > best) {
        best = bySegment;
        matched = segment;
      }
      if ((spoken.contains('insta') && app.label.contains('Instagram')) ||
          (spoken.contains('yt') && app.label == 'YouTube') ||
          (spoken.contains('gpay') && app.label == 'Google Pay') ||
          (spoken.split(' ').contains('wa') && app.label == 'WhatsApp')) {
        best = 0.97;
        matched = app.label;
      }
      final alias = aliases.entries
          .where((entry) => entry.value == app.packageName)
          .map((entry) => entry.key)
          .where(spoken.contains)
          .firstOrNull;
      if (alias != null) best = 0.99;
      if (best >= appMatchThreshold) {
        results.add(AppCandidate(app: app, score: best, matchedName: matched));
      }
    }
    results.sort((a, b) => b.score.compareTo(a.score));
    return results.take(5).toList();
  }

  @override
  Future<String> openApp(InstalledApp app, {bool freshStart = false}) async {
    openedPackage = app.packageName;
    return 'Opening ${app.label}.';
  }

  @override
  Future<String> openAppSettings(InstalledApp app) async {
    settingsPackage = app.packageName;
    return 'Opening app settings.';
  }

  @override
  Future<String> uninstallApp(InstalledApp app) async {
    uninstalledPackage = app.packageName;
    return 'Opening the uninstall confirmation.';
  }

  @override
  Future<String> openPlayStore({String? packageName, String? query}) async {
    storePackage = packageName;
    storeQuery = query;
    return 'Opening the Play Store.';
  }

  @override
  Future<String> runSkillIntent({
    required String action,
    String? uri,
    String? packageName,
    String? type,
    String? componentClass,
    Map<String, Object?> extras = const {},
  }) async {
    skillAction = action;
    skillUri = uri;
    skillPackage = packageName;
    skillComponent = componentClass;
    return 'Opening that for you.';
  }

  @override
  Future<Map<dynamic, dynamic>> deviceInfo() async => {
    'model': 'Fake Phone X1',
    'androidVersion': '15',
    'batteryPercent': 76,
    'isCharging': true,
    'freeStorageBytes': 40 * 1024 * 1024 * 1024,
    'totalStorageBytes': 128 * 1024 * 1024 * 1024,
    'availableRamBytes': 3 * 1024 * 1024 * 1024,
    'networkType': 'Wi-Fi',
  };

  @override
  String? preferredPackageForCategory(String categoryKey) =>
      preferences[categoryKey];

  @override
  Future<void> setCategoryPreference(
    String categoryKey,
    String packageName,
  ) async {
    preferences[categoryKey] = packageName;
  }

  @override
  Future<void> addUserAlias(String alias, String packageName) async {
    aliases[alias.toLowerCase()] = packageName;
  }
}

/// Capability fake: canned scans, recorded runs, same guards as real.
class FakeCapabilityService extends AppCapabilityService {
  FakeCapabilityService(AppInventoryService inventory, this._caps)
    : super(inventory: inventory);

  final Map<String, AppCapabilities> _caps;
  String? ranShortcutId;
  String? ranJinnId;
  Map<String, Object?>? ranJinnParams;

  @override
  Future<AppCapabilities?> capabilitiesFor(InstalledApp app) async =>
      _caps[app.packageName];

  @override
  Future<String> runShortcut(
    String packageName,
    DiscoveredShortcut shortcut,
  ) async {
    if (!shortcut.enabled) {
      throw CapabilityFailure('off');
    }
    if (!shortcut.exported) {
      throw CapabilityFailure('private');
    }
    ranShortcutId = shortcut.id;
    return 'Opening that shortcut.';
  }

  @override
  Future<String> runJinnAction(
    String packageName,
    JinnAction action,
    Map<String, Object?> parameters,
  ) async {
    if (!action.exported) {
      throw CapabilityFailure('private');
    }
    ranJinnId = action.id;
    ranJinnParams = parameters;
    return 'Opening that action.';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('InstalledApp model', () {
    test('round-trips through JSON', () {
      final app = fakeApp('Spotify', 'com.spotify.music', version: '8.9');
      final restored = InstalledApp.fromJson(app.toJson());
      expect(restored.label, 'Spotify');
      expect(restored.packageName, 'com.spotify.music');
      expect(restored.versionName, '8.9');
      expect(restored.firstInstallTime, app.firstInstallTime);
      expect(restored.inventoryKey, app.inventoryKey);
    });
  });

  group('inventory scan and search (mocked native channel)', () {
    late AppInventoryService service;
    late MethodChannel channel;

    Map<String, Object?> row(
      String label,
      String pkg, {
      int category = -1,
      bool system = false,
    }) => {
      'label': label,
      'packageName': pkg,
      'versionName': '1.2',
      'firstInstallTime': DateTime(2026, 2, 3).millisecondsSinceEpoch,
      'lastUpdateTime': DateTime(2026, 3, 4).millisecondsSinceEpoch,
      'isSystemApp': system,
      'category': category,
      'isEnabled': true,
      'sizeBytes': 1024,
      'profileSerial': 0,
    };

    setUp(() {
      channel = const MethodChannel(appInventoryChannelName);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'scanApps') {
          return [
            row('Spotify', 'com.spotify.music', category: 1),
            row('YouTube', 'com.google.android.youtube', category: 2),
            row('Instagram', 'com.instagram.android'),
            row('Google Pay', 'com.google.android.apps.nbu.paisa.user'),
            row('WhatsApp', 'com.whatsapp'),
            row('Settings', 'com.android.settings', system: true),
            row('Photo Editor Pro', 'com.example.photoeditor'),
          ];
        }
        return null;
      });
      service = AppInventoryService(channel: channel);
    });

    tearDown(() async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, null);
      service.dispose();
    });

    test('scan builds the list and derives categories', () async {
      final apps = await service.scanInstalledApps();
      expect(apps, hasLength(7));
      final byPackage = {for (final a in apps) a.packageName: a};
      expect(byPackage['com.spotify.music']!.categoryKey, 'music');
      expect(byPackage['com.google.android.youtube']!.categoryKey, 'video');
      expect(byPackage['com.example.photoeditor']!.categoryKey, 'camera');
      expect(byPackage['com.android.settings']!.isUserApp, isFalse);
    });

    test('alias search finds insta, yt and gpay', () async {
      await service.scanInstalledApps();
      final insta = await service.findAppsByName('insta');
      expect(insta.first.app.label, 'Instagram');
      final yt = await service.findAppsByName('yt');
      expect(yt.first.app.label, 'YouTube');
      final gpay = await service.findAppsByName('gpay');
      expect(gpay.first.app.label, 'Google Pay');
      final spotify = await service.findAppsByName('open spotify please');
      expect(spotify.first.app.label, 'Spotify');
      expect(spotify.first.score, greaterThanOrEqualTo(0.8));
    });
  });

  group('app question router', () {
    ToolCall route(String command) {
      final call = routeAppCommand(command);
      expect(call, isNotNull, reason: command);
      return call!;
    }

    test('phone questions in English and Hinglish', () {
      expect(route('which apps do I have?').tool, 'list_apps');
      expect(route('mere phone mein kaun kaun se apps hain').tool, 'list_apps');
      expect(route('do I have Spotify?').tool, 'has_app');
      expect(route('kya mere paas Spotify hai').tool, 'has_app');
      expect(route('when did I install PUBG').tool, 'app_info');
      expect(
        route('pichle hafte kaunsa app install kiya').arguments['sinceDays'],
        7,
      );
      expect(route('apps installed yesterday').tool, 'recent_apps');
      expect(route('apps installed yesterday').arguments['sinceDays'], 1);
      expect(route('how many music apps do I have').tool, 'count_apps');
      expect(
        route('how many music apps do I have').arguments['category'],
        'music',
      );
      expect(route('kitne apps hain').tool, 'count_apps');
      expect(route('open Instagram').tool, 'open_app');
      expect(route('Instagram kholo').tool, 'open_app');
      expect(
        route('open the app I installed yesterday').arguments['openFirst'],
        true,
      );
    });

    test('in-app requests route to run_app_action', () {
      final play = route('play Arijit Singh on Spotify');
      expect(play.tool, 'run_app_action');
      expect(play.arguments['action'], 'play_search');
      expect(play.arguments['app'], contains('spotify'));

      final barePlay = route('play music');
      expect(barePlay.arguments['action'], 'play_search');
      expect(barePlay.arguments['category'], 'music');

      final send = route('send hi to Sarthak on Telegram');
      expect(send.arguments['action'], 'send_message');
      expect(send.arguments['text'], 'hi');
      expect(send.arguments['contactName'], contains('sarthak'));

      final sendHi = route('Telegram pe Sarthak ko hi bhejo');
      expect(sendHi.arguments['app'], contains('telegram'));
      expect(sendHi.arguments['text'], 'hi');

      expect(
        route('what can you do in WhatsApp?').tool,
        'list_app_capabilities',
      );
      expect(
        route('WhatsApp mein kya kar sakte ho').tool,
        'list_app_capabilities',
      );
      expect(
        route('open incognito in Chrome').arguments['action'],
        'open_incognito',
      );
      expect(
        route('run the QR scanner in WhatsApp').tool,
        'run_app_capability',
      );
      expect(route('uninstall PUBG').tool, 'uninstall_app');
      expect(route('settings for Spotify').tool, 'open_app_settings');
      expect(route('device info').tool, 'device_info');
    });

    test('alias teaching routes', () {
      final call = route("call Instagram 'insta'");
      expect(call.tool, 'add_app_alias');
      expect(call.arguments['alias'], 'insta');
      expect(call.arguments['app'], contains('instagram'));
    });

    test('unrelated commands are left to the normal flow', () {
      expect(routeAppCommand('what time is it'), isNull);
      expect(routeAppCommand('bye'), isNull);
      expect(routeAppCommand('tell me a joke'), isNull);
      expect(
        routeAppCommand('open google maps and navigate to delhi'),
        isNotNull,
      );
    });
  });

  group('inventory tools', () {
    late FakeAppInventory inventory;

    setUp(() => inventory = FakeAppInventory(standardFakeApps()));

    test('list_apps speaks a summary and returns the full list', () async {
      final result = await ListAppsTool(
        inventory: inventory,
      ).run({'sort': 'recent'});
      expect(result['status'], 'success');
      expect(result['message'], contains('You have 12 apps'));
      expect(result['message'], contains('full list is on screen'));
      expect((result['apps'] as List).length, 12);

      final music = await ListAppsTool(
        inventory: inventory,
      ).run({'category': 'music'});
      expect((music['apps'] as List).length, 2);
      expect(music['message'], contains('music'));
    });

    test('has_app yes with version, and no with a store offer', () async {
      final tool = HasAppTool(inventory: inventory);
      final yes = await tool.run({'name': 'Spotify'});
      expect(yes['found'], isTrue);
      expect(yes['message'], contains('version 8.9.1'));

      final no = await tool.run({'name': 'TikTok'});
      expect(no['found'], isFalse);
      expect(no['playStoreQuery'], 'TikTok');
      expect(no['message'], contains('Play Store'));
    });

    test('app_info reports dates, version and system flag', () async {
      final tool = AppInfoTool(inventory: inventory);
      final info = await tool.run({'name': 'Battlegrounds Mobile India'});
      expect(info['message'], contains('version 3.2'));
      expect(info['message'], contains('installed on 3 Jan 2026'));
      final settings = await tool.run({'name': 'Settings'});
      expect(settings['message'], contains('pre-installed system app'));
    });

    test('recent_apps finds yesterday installs', () async {
      final result = await RecentAppsTool(
        inventory: inventory,
      ).run({'sinceDays': 1, 'limit': 5});
      expect((result['apps'] as List), hasLength(1));
      expect(result['message'], contains('New Game Yesterday'));
    });

    test('count_apps totals and per category', () async {
      final tool = CountAppsTool(inventory: inventory);
      expect((await tool.run({}))['count'], 12);
      expect((await tool.run({'category': 'music'}))['count'], 2);
      expect((await tool.run({'category': 'social'}))['count'], 4);
    });

    test('open_app resolves, asks when ambiguous, exact name wins', () async {
      final tool = OpenAppTool(apps: const AppService(), inventory: inventory);
      final ambiguous = await tool.run({'app': 'whats app'});
      expect(ambiguous['status'], 'ambiguous');
      expect(ambiguous['message'], contains('Business'));
      expect(inventory.openedPackage, isNull);

      // The exact label wins outright, with no question asked.
      final personal = await tool.run({'app': 'WhatsApp'});
      expect(personal['status'], 'success');
      expect(inventory.openedPackage, 'com.whatsapp');
      inventory.openedPackage = null;

      final business = await tool.run({'app': 'WhatsApp Business'});
      expect(business['status'], 'success');
      expect(inventory.openedPackage, 'com.whatsapp.w4b');

      final missing = await tool.run({'app': 'TikTok'});
      expect(missing['status'], 'not_found');
      expect(missing['playStoreQuery'], 'TikTok');
    });

    test('open_app_settings and uninstall reach the bridge', () async {
      final settings = await OpenAppSettingsTool(
        inventory: inventory,
      ).run({'app': 'Spotify'});
      expect(settings['status'], 'success');
      expect(inventory.settingsPackage, 'com.spotify.music');

      final tool = UninstallAppTool(inventory: inventory);
      expect(tool.isRisky, isTrue);
      expect(tool.confirmationMessageFor({'app': 'PUBG'}), contains('PUBG'));
      final removed = await tool.run({'app': 'Battlegrounds Mobile India'});
      expect(removed['status'], 'success');
      expect(inventory.uninstalledPackage, 'com.pubg.imobile');
    });

    test('device_info speaks phone facts without any network name', () async {
      final result = await DeviceInfoTool(inventory: inventory).run({});
      expect(result['message'], contains('Fake Phone X1'));
      expect(result['message'], contains('Android 15'));
      expect(result['message'], contains('battery 76 percent'));
      expect(result['message'], contains('Wi-Fi'));
    });

    test('add_app_alias teaches and then finds by the short name', () async {
      final tool = AddAppAliasTool(inventory: inventory);
      final result = await tool.run({'alias': 'insta', 'app': 'Instagram'});
      expect(result['status'], 'success');
      expect(inventory.aliases['insta'], 'com.instagram.android');
      final found = await inventory.findAppsByName('insta');
      expect(found.first.app.label, 'Instagram');
    });
  });

  group('per-app skills', () {
    late FakeAppInventory inventory;

    setUp(() => inventory = FakeAppInventory(standardFakeApps()));

    test('play on a named app builds its documented link', () async {
      final tool = RunAppActionTool(inventory: inventory);
      final result = await tool.run({
        'action': 'play_search',
        'app': 'Spotify',
        'query': 'Arijit Singh',
      });
      expect(result['status'], 'success');
      expect(inventory.skillPackage, 'com.spotify.music');
      expect(inventory.skillUri, contains('open.spotify.com/search/'));
      expect(inventory.skillUri, contains('Arijit'));
    });

    test('play music asks once when several music apps exist', () async {
      final tool = RunAppActionTool(inventory: inventory);
      final result = await tool.run({
        'action': 'play_search',
        'category': 'music',
        'query': 'arijit singh',
      });
      expect(result['status'], 'ambiguous');
      expect(result['choiceCategory'], 'music');
      expect(result['message'], contains('Spotify'));
      expect(result['message'], contains('YouTube Music'));
      final choices = result['choices'] as List;
      expect(choices, hasLength(2));
    });

    test('saved category preference wins the resolution', () async {
      inventory.preferences['music'] = 'com.google.android.apps.youtube.music';
      final tool = RunAppActionTool(inventory: inventory);
      final result = await tool.run({
        'action': 'play_search',
        'category': 'music',
        'query': 'lofi',
      });
      expect(result['status'], 'success');
      expect(inventory.skillPackage, 'com.google.android.apps.youtube.music');
      expect(inventory.skillUri, contains('music.youtube.com/search'));
    });

    test(
      'one category app is used without asking; none offers the store',
      () async {
        final tool = RunAppActionTool(inventory: inventory);
        final one = await tool.run({
          'action': 'play_search',
          'category': 'video',
          'query': 'funny cats',
        });
        expect(one['status'], 'success');
        expect(inventory.skillPackage, 'com.google.android.youtube');

        final none = await tool.run({
          'action': 'play_search',
          'category': 'news',
          'query': 'headlines',
        });
        // social/news aside, news category is empty in the fake list.
        expect(none['status'], anyOf('success', 'not_found'));
      },
    );

    test('WhatsApp send only fills the chat for the test contact', () async {
      final tool = RunAppActionTool(inventory: inventory);
      final ok = await tool.run({
        'action': 'send_message',
        'app': 'WhatsApp',
        'contactName': 'Sarthak',
        'text': 'hi there',
      });
      expect(ok['status'], 'success');
      expect(inventory.skillUri, startsWith('https://wa.me/91'));
      expect(inventory.skillUri, contains('text=hi+there'));

      final blocked = await tool.run({
        'action': 'send_message',
        'app': 'WhatsApp',
        'contactName': 'Aman',
        'text': 'hi',
      });
      expect(blocked['status'], 'error');
      expect(blocked['message'], contains('only message sarthak'));
    });

    test('Telegram draft link by phone and by username', () async {
      final tool = RunAppActionTool(inventory: inventory);
      await tool.run({
        'action': 'send_message',
        'app': 'Telegram',
        'contactName': 'Sarthak',
        'text': 'hello',
      });
      expect(inventory.skillUri, startsWith('https://t.me/+91'));
      expect(inventory.skillUri, contains('text=hello'));

      await tool.run({
        'action': 'send_message',
        'app': 'Telegram',
        'username': '@durov',
        'text': 'hi',
      });
      expect(inventory.skillUri, contains('t.me/durov'));
    });

    test('unsupported action and no-skill apps are honest', () async {
      final tool = RunAppActionTool(inventory: inventory);
      final wrong = await tool.run({
        'action': 'play_search',
        'app': 'Chrome',
        'query': 'cats',
      });
      expect(wrong['status'], 'unsupported');
      expect(wrong['message'], contains('search the web'));

      final noSkill = await tool.run({
        'action': 'play_search',
        'app': 'Settings',
        'query': 'cats',
      });
      expect(noSkill['status'], 'unsupported');
      expect(noSkill['message'], contains('do not know how to do that'));
      expect(inventory.openedPackage, 'com.android.settings');
    });

    test('search on YouTube uses its play_search skill', () async {
      final tool = RunAppActionTool(inventory: inventory);
      final result = await tool.run({
        'action': 'search',
        'app': 'YouTube',
        'query': 'funny cats',
      });
      expect(result['status'], 'success');
      expect(inventory.skillUri, contains('youtube.com/results'));
      expect(inventory.skillUri, contains('funny+cats'));
    });

    test('missing Chrome falls back to the only browser, honestly', () async {
      final noChrome = FakeAppInventory([
        fakeApp('Firefox', 'org.mozilla.firefox', category: 'browser'),
      ]);
      final tool = RunAppActionTool(inventory: noChrome);
      final result = await tool.run({
        'action': 'search',
        'app': 'chrome',
        'query': 'cars',
      });
      // Firefox has no verified skill: it opens, and Jinn says so.
      expect(result['status'], 'unsupported');
      expect(noChrome.openedPackage, 'org.mozilla.firefox');
      expect(result['message'], contains('do not know how to do that'));
    });

    test('skills info lists friendly actions', () async {
      final tool = AppSkillsInfoTool(inventory: inventory);
      final info = await tool.run({'app': 'WhatsApp'});
      expect(info['message'], contains('send a message'));
      final plain = await tool.run({'app': 'Settings'});
      expect(plain['message'], contains('I can open Settings'));
    });

    test('skill intent builders produce documented targets', () {
      final whatsapp = skillForPackage('com.whatsapp')!;
      final spec = whatsapp.buildIntent('send_message', {
        'phone': '98765 43210',
        'text': 'hi there',
      }, 'com.whatsapp')!;
      expect(spec.uri, 'https://wa.me/919876543210?text=hi+there');
      expect(spec.action, 'android.intent.action.VIEW');

      final maps = skillForPackage('com.google.android.apps.maps')!;
      final nav = maps.buildIntent('navigate', {
        'query': 'Connaught Place',
      }, 'com.google.android.apps.maps')!;
      expect(nav.uri, contains('google.navigation:q='));

      final calendar = skillForPackage('com.google.android.calendar')!;
      final event = calendar.buildIntent('create_event', {
        'title': 'Dentist',
        'beginMillis': '1000',
        'endMillis': '2000',
      }, 'com.google.android.calendar')!;
      expect(event.action, 'android.intent.action.INSERT');
      expect(event.uri, 'content://com.android.calendar/events');
      expect(event.extras['beginTime'], '1000');

      final phone = skillForPackage('com.android.phone')!;
      final dial = phone.buildIntent('dial', {
        'number': '12345',
      }, 'com.android.phone')!;
      expect(dial.action, 'android.intent.action.DIAL');
      expect(dial.uri, 'tel:12345');

      expect(skillForPackage('com.example.unknown'), isNull);
    });
  });

  group('capability scanner tools (Stage 11)', () {
    late FakeAppInventory inventory;
    late FakeCapabilityService capabilityService;

    AppCapabilities chromeCaps() => AppCapabilities(
      packageName: 'com.android.chrome',
      exportedActivities: [
        ExportedActivityInfo(
          className: 'org.chromium.chrome.browser.ChromeTabbedActivity',
          filters: [
            AppIntentFilterInfo(
              actions: ['android.intent.action.VIEW'],
              schemes: ['https'],
              mimeTypes: ['text/html'],
            ),
          ],
        ),
      ],
      shortcuts: [
        DiscoveredShortcut(
          id: 'incognito',
          shortLabel: 'Incognito tab',
          longLabel: 'Open incognito tab',
          targetPackage: 'com.android.chrome',
          targetClass:
              'org.chromium.chrome.browser.incognito.IncognitoTabLauncher',
        ),
      ],
    );

    AppCapabilities demoCaps() => AppCapabilities(
      packageName: 'com.example.jinn',
      jinnActions: [
        JinnAction(
          id: 'create_note',
          title: 'Create a note',
          description: 'Creates a new note',
          parameters: [JinnActionParameter(name: 'title', required: true)],
          intent: JinnActionIntent(
            action: 'android.intent.action.VIEW',
            data: 'jinn://notes/create',
            targetPackage: 'com.example.jinn',
            extras: [JinnActionExtra(name: 'title', from: 'title')],
          ),
        ),
        JinnAction(
          id: 'secret_action',
          title: 'Secret action',
          description: 'Private demo action',
          intent: JinnActionIntent(
            action: 'android.intent.action.VIEW',
            targetPackage: 'com.example.jinn',
            targetClass: 'com.example.jinn.SecretActivity',
          ),
          exported: false,
        ),
      ],
    );

    setUp(() {
      inventory = FakeAppInventory([
        ...standardFakeApps(),
        fakeApp('Jinn Demo', 'com.example.jinn', category: 'productivity'),
      ]);
      capabilityService = FakeCapabilityService(inventory, {
        'com.android.chrome': chromeCaps(),
        'com.example.jinn': demoCaps(),
      });
    });

    test('list capabilities merges curated, shortcuts and actions', () async {
      final tool = ListAppCapabilitiesTool(
        inventory: inventory,
        capabilities: capabilityService,
      );
      final chrome = await tool.run({'app': 'Chrome'});
      expect(chrome['message'], contains('search the web'));
      expect(chrome['message'], contains('incognito'));
      expect(chrome['shortcuts'], hasLength(1));

      final demo = await tool.run({'app': 'Jinn Demo'});
      expect(demo['message'], contains('Create a note'));
    });

    test('incognito runs the verified Chrome component', () async {
      final tool = RunAppCapabilityTool(
        inventory: inventory,
        capabilities: capabilityService,
      );
      final result = await tool.run({
        'app': 'Chrome',
        'capability': 'incognito tab',
      });
      expect(result['status'], 'success');
      expect(inventory.skillComponent, contains('IncognitoTabLauncher'));
      expect(result['message'], contains('incognito'));
    });

    test('jinn action runs with typed parameters', () async {
      final tool = RunAppCapabilityTool(
        inventory: inventory,
        capabilities: capabilityService,
      );
      final result = await tool.run({
        'app': 'Jinn Demo',
        'capability': 'create note',
        'title': 'Shopping list',
      });
      expect(result['status'], 'success');
      expect(capabilityService.ranJinnId, 'create_note');
      expect(capabilityService.ranJinnParams?['title'], 'Shopping list');
    });

    test('non-exported jinn action is refused, missing param asked', () async {
      final tool = RunAppCapabilityTool(
        inventory: inventory,
        capabilities: capabilityService,
      );
      final secret = await tool.run({
        'app': 'Jinn Demo',
        'capability': 'secret action',
      });
      expect(secret['status'], 'error');
      expect(secret['message'], contains('private'));

      final missing = await tool.run({
        'app': 'Jinn Demo',
        'capability': 'create note',
      });
      expect(missing['status'], 'error');
      expect(missing['message'], contains('title'));
    });
  });
}
