// What is this file for?
// Checks the live weather tool with fake HTTP replies: a good answer, an
// offline answer read from cache, an unknown city, Hindi words and a forecast
// for tomorrow. No real network is used.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:pocket_jinn/core/weather_constants.dart';
import 'package:pocket_jinn/services/weather_service.dart';
import 'package:pocket_jinn/tools/get_weather_tool.dart';

const String _geoJson = '''
{"results":[{"latitude":18.52,"longitude":73.86,"name":"Pune","country":"India"}]}
''';

const String _forecastJson = '''
{
  "current": {
    "time": "2026-11-28T10:00",
    "temperature_2m": 26.4,
    "apparent_temperature": 27.6,
    "weather_code": 61,
    "wind_speed_10m": 12.0,
    "precipitation_probability": 20
  },
  "daily": {
    "time": ["2026-11-28", "2026-11-29", "2026-11-30", "2026-12-01"],
    "weather_code": [61, 63, 0, 2],
    "temperature_2m_max": [29.0, 30.2, 31.0, 30.0],
    "temperature_2m_min": [21.0, 22.0, 22.5, 22.0],
    "precipitation_probability_max": [20, 60, 0, 10]
  }
}
''';

/// Records the addresses used and returns prepared replies instead of network.
class FakeWeatherHttpClient implements WeatherHttpClient {
  FakeWeatherHttpClient({
    this.geoBody = _geoJson,
    this.forecastBody = _forecastJson,
    this.offline = false,
  });

  final String geoBody;
  final String forecastBody;
  final bool offline;
  final List<Uri> requests = <Uri>[];

  @override
  Future<http.Response> get(Uri url) async {
    requests.add(url);
    if (offline) throw const SocketException('no network');
    if (url.host == weatherGeocodingHost) return http.Response(geoBody, 200);
    if (url.host == weatherForecastHost) {
      return http.Response(forecastBody, 200);
    }
    return http.Response('', 404);
  }
}

/// Makes a private cache folder for one test and removes it afterwards.
Future<Directory> _freshCacheDir() async {
  final directory = await Directory.systemTemp.createTemp('pj_weather_test_');
  addTearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });
  return directory;
}

/// Builds a tool with a fake HTTP client and the given cache folder.
GetWeatherTool _tool(
  FakeWeatherHttpClient client,
  Directory directory, {
  String language = weatherEnglish,
}) {
  return GetWeatherTool(
    language: language,
    weather: WeatherService(client: client, cacheDirectory: directory),
  );
}

void main() {
  group('GetWeatherTool', () {
    test('returns current weather using only the place name', () async {
      final client = FakeWeatherHttpClient();
      final result = await _tool(
        client,
        await _freshCacheDir(),
      ).run(const {'place': 'Pune'});

      expect(result['status'], 'success');
      expect(result['message'], contains('Pune'));
      expect(result['message'], contains('26°C'));
      expect(result['message'], contains('light rain'));

      final lookup = client.requests.first;
      expect(lookup.queryParameters['name'], 'Pune');
      expect(lookup.queryParameters.containsKey('deviceId'), isFalse);
      expect(lookup.queryParameters.containsKey('imei'), isFalse);
      final forecast = client.requests.last;
      expect(forecast.queryParameters['latitude'], '18.52');
      expect(forecast.queryParameters['longitude'], '73.86');
    });

    test('offline reply comes from the cache with its age', () async {
      final directory = await _freshCacheDir();
      final savedAt = DateTime.now().subtract(
        const Duration(hours: 2, seconds: 10),
      );
      final payload = <String, dynamic>{
        'savedAt': savedAt.toIso8601String(),
        'place': 'Pune',
        'country': 'India',
        'language': weatherEnglish,
        'forecast': jsonDecode(_forecastJson),
      };
      final file = File(p.join(directory.path, weatherCacheFileName));
      await file.writeAsString(jsonEncode(payload));

      final client = FakeWeatherHttpClient(offline: true);
      final result = await _tool(
        client,
        directory,
      ).run(const {'place': 'Pune'});

      expect(result['status'], 'success');
      expect(result['message'], contains('Pune'));
      expect(result['message'], contains('this is from 2 hours ago'));
    });

    test('unknown city gives a friendly error', () async {
      final client = FakeWeatherHttpClient(geoBody: '{"results":[]}');
      final result = await _tool(
        client,
        await _freshCacheDir(),
      ).run(const {'place': 'Nowhere Town'});

      expect(result['status'], 'error');
      expect(result['error'], contains('could not find'));
      expect(result['error'], contains('Nowhere Town'));
    });

    test('Hindi weather code phrase is used', () async {
      final client = FakeWeatherHttpClient();
      final result = await _tool(
        client,
        await _freshCacheDir(),
        language: weatherHindi,
      ).run(const {'place': 'Pune'});

      expect(result['status'], 'success');
      expect(result['message'], contains('हल्की बारिश'));
    });

    test('tomorrow uses the daily arrays', () async {
      final client = FakeWeatherHttpClient();
      final result = await _tool(
        client,
        await _freshCacheDir(),
      ).run(const {'place': 'Pune', 'day': 'tomorrow'});

      expect(result['status'], 'success');
      expect(result['message'], contains('Tomorrow'));
      expect(result['message'], contains('moderate rain'));
      expect(result['message'], contains('30°C'));
      expect(result['message'], contains('60%'));
    });

    test('no place and no location gives a friendly error', () async {
      final client = FakeWeatherHttpClient();
      final result = await _tool(
        client,
        await _freshCacheDir(),
      ).run(const <String, dynamic>{});

      expect(result['status'], 'error');
      expect(result['error'], contains('Tell me a city'));
    });
  });
}
