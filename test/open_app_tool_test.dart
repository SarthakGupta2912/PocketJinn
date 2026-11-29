// What is this file for?
// Checks that the open-app tool passes the spoken app name to Android, refuses
// an empty name, and reports a platform failure honestly.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/services/app_service.dart';
import 'package:pocket_jinn/tools/open_app_tool.dart';

/// Fake Android bridge that records the requested app.
class FakeAppService extends AppService {
  FakeAppService({this.fail = false});

  final bool fail;
  String? opened;

  @override
  Future<String> openApp(String app) async {
    if (fail) {
      throw PlatformException(code: 'APP_FAILED', message: 'No app can open.');
    }
    opened = app;
    return 'Opening $app.';
  }
}

void main() {
  group('OpenAppTool', () {
    test('passes the spoken app name to Android', () async {
      final service = FakeAppService();
      final result = await OpenAppTool(
        apps: service,
      ).run({'app': 'Google Maps'});

      expect(result['status'], 'success');
      expect(service.opened, 'Google Maps');
      expect(result['message'], contains('Google Maps'));
    });

    test('folds extra spaces in the app name', () async {
      final service = FakeAppService();
      await OpenAppTool(apps: service).run({'app': '  Google   Maps  '});
      expect(service.opened, 'Google Maps');
    });

    test('rejects an empty or missing name', () async {
      final service = FakeAppService();
      final tool = OpenAppTool(apps: service);
      expect((await tool.run({'app': '   '}))['status'], 'error');
      expect((await tool.run(const {}))['status'], 'error');
      expect(service.opened, isNull);
    });

    test('reports a platform failure', () async {
      final result = await OpenAppTool(
        apps: FakeAppService(fail: true),
      ).run({'app': 'Google Maps'});
      expect(result['status'], 'error');
      expect(result['message'], contains('No app can open'));
    });
  });
}
