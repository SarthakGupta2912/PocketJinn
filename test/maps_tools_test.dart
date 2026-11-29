// What is this file for?
// Checks that the four map tools send the spoken place, travel mode and
// transliteration to Android, and that location sharing asks first and never
// claims success when Android cannot open a share sheet.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/core/constants.dart';
import 'package:pocket_jinn/services/maps_service.dart';
import 'package:pocket_jinn/tools/navigate_to_tool.dart';
import 'package:pocket_jinn/tools/search_nearby_tool.dart';
import 'package:pocket_jinn/tools/share_my_location_tool.dart';
import 'package:pocket_jinn/tools/show_on_map_tool.dart';

/// Fake Android bridge. It records what the tools send and can pretend that
/// Android has no app for the request.
class FakeMapsService extends MapsService {
  FakeMapsService({this.fail = false});

  final bool fail;
  String? destination;
  String? mode;
  String? query;
  String? place;
  String? latin;
  int shareCalls = 0;

  void _check() {
    if (fail) {
      throw PlatformException(code: 'MAP_FAILED', message: 'test');
    }
  }

  @override
  Future<String> navigateTo(
    String destination,
    String mode, {
    String? latin,
  }) async {
    _check();
    this.destination = destination;
    this.mode = mode;
    this.latin = latin;
    return 'Opening directions.';
  }

  @override
  Future<String> searchNearby(String query, {String? latin}) async {
    _check();
    this.query = query;
    this.latin = latin;
    return 'Searching on the map.';
  }

  @override
  Future<String> showOnMap(String place, {String? latin}) async {
    _check();
    this.place = place;
    this.latin = latin;
    return 'Opening the map.';
  }

  @override
  Future<String> shareMyLocation() async {
    _check();
    shareCalls++;
    return 'Share sheet opened.';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NavigateToTool', () {
    test('maps the four modes to Android travel codes', () async {
      final modes = <String, String>{
        'driving': 'd',
        'walking': 'w',
        'transit': 'r',
        'bicycling': 'b',
      };
      for (final entry in modes.entries) {
        final service = FakeMapsService();
        final tool = NavigateToTool(maps: service);
        final result = await tool.run({
          'destination': 'India Gate',
          'mode': entry.key,
        });
        expect(result['status'], 'success');
        expect(service.mode, entry.value, reason: entry.key);
        expect(service.destination, 'India Gate');
      }
    });

    test('defaults to driving and refuses bad arguments', () async {
      final service = FakeMapsService();
      final tool = NavigateToTool(maps: service);
      await tool.run({'destination': 'India Gate'});
      expect(service.mode, 'd');

      expect((await tool.run({'destination': ''}))['status'], 'error');
      expect(
        (await tool.run({
          'destination': 'India Gate',
          'mode': 'flying',
        }))['status'],
        'error',
      );
    });

    test('uses a transliteration only for non-Latin names', () async {
      final hindiService = FakeMapsService();
      await NavigateToTool(
        maps: hindiService,
      ).run({'destination': 'इंडिया गेट', 'latin': 'India Gate'});
      expect(hindiService.destination, 'इंडिया गेट');
      expect(hindiService.latin, 'India Gate');

      final latinService = FakeMapsService();
      await NavigateToTool(
        maps: latinService,
      ).run({'destination': 'India Gate', 'latin': 'ignored spelling'});
      expect(latinService.destination, 'India Gate');
      expect(latinService.latin, isNull);
    });

    test('does not claim success when Android has no map app', () async {
      final tool = NavigateToTool(maps: FakeMapsService(fail: true));
      final result = await tool.run({'destination': 'India Gate'});
      expect(result['status'], 'error');
      expect(result['message'], contains('Directions could not open'));
    });
  });

  group('Nearby search and map display', () {
    test('passes a petrol pump query through to Android', () async {
      final service = FakeMapsService();
      final result = await SearchNearbyTool(
        maps: service,
      ).run({'query': 'petrol pump'});
      expect(result['status'], 'success');
      expect(service.query, 'petrol pump');
    });

    test('transliterates a Devanagari search but not a Latin one', () async {
      final service = FakeMapsService();
      await SearchNearbyTool(
        maps: service,
      ).run({'query': 'अस्पताल', 'latin': 'hospital'});
      expect(service.query, 'अस्पताल');
      expect(service.latin, 'hospital');

      final plain = FakeMapsService();
      await SearchNearbyTool(
        maps: plain,
      ).run({'query': 'ATM', 'latin': 'ignored'});
      expect(plain.latin, isNull);
    });

    test('shows one place and keeps the spoken text', () async {
      final service = FakeMapsService();
      final result = await ShowOnMapTool(
        maps: service,
      ).run({'place': 'Gateway of India'});
      expect(result['status'], 'success');
      expect(service.place, 'Gateway of India');

      final hindi = FakeMapsService();
      await ShowOnMapTool(
        maps: hindi,
      ).run({'place': 'गेटवे ऑफ इंडिया', 'latin': 'Gateway of India'});
      expect(hindi.place, 'गेटवे ऑफ इंडिया');
      expect(hindi.latin, 'Gateway of India');
    });

    test('rejects empty search and place arguments', () async {
      expect(
        (await SearchNearbyTool(
          maps: FakeMapsService(),
        ).run({'query': '  '}))['status'],
        'error',
      );
      expect(
        (await ShowOnMapTool(
          maps: FakeMapsService(),
        ).run({'place': '  '}))['status'],
        'error',
      );
    });
  });

  group('ShareMyLocationTool', () {
    test('is risky and asks before sharing', () {
      final tool = ShareMyLocationTool(maps: FakeMapsService());
      expect(tool.isRisky, isTrue);
      expect(tool.confirmationMessage, contains('location'));
      expect(tool.confirmationLabel, 'Share location');
    });

    test('reports success only when Android opens the share sheet', () async {
      final service = FakeMapsService();
      final result = await ShareMyLocationTool(maps: service).run(const {});
      expect(result['status'], 'success');
      expect(service.shareCalls, 1);

      final failed = FakeMapsService(fail: true);
      final errorResult = await ShareMyLocationTool(maps: failed).run(const {});
      expect(errorResult['status'], 'error');
      expect(errorResult['message'], contains('could not be shared'));
      expect(failed.shareCalls, 0);
    });
  });

  group('MapsService channel', () {
    late List<MethodCall> calls;

    setUp(() {
      calls = <MethodCall>[];
      const channel = MethodChannel(androidToolsChannelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            // Kotlin sent no reply text, so the service must use its fallback.
            return null;
          });
    });

    tearDown(() {
      const channel = MethodChannel(androidToolsChannelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'uses the right methods and falls back when Kotlin sends no text',
      () async {
        const service = MapsService();
        expect(
          await service.navigateTo('India Gate', 'b'),
          navigateFallbackMessage,
        );
        expect(await service.searchNearby('ATM'), searchFallbackMessage);
        expect(
          await service.showOnMap('Gateway of India'),
          showFallbackMessage,
        );
        expect(await service.shareMyLocation(), shareFallbackMessage);

        expect(calls.map((call) => call.method).toList(), <String>[
          'navigateTo',
          'searchNearby',
          'showOnMap',
          'shareLocation',
        ]);
        expect(calls.first.arguments['destination'], 'India Gate');
        expect(calls.first.arguments['mode'], 'b');
        expect(calls[1].arguments['query'], 'ATM');
        expect(calls[2].arguments['place'], 'Gateway of India');
      },
    );
  });

  test('non-Latin text detection keeps Latin place names alone', () {
    expect(isNonLatinText('India Gate'), isFalse);
    expect(isNonLatinText('petrol pump'), isFalse);
    expect(isNonLatinText('इंडिया गेट'), isTrue);
    expect(isNonLatinText('अस्पताल'), isTrue);
  });
}
