// What is this file for?
// Fetches live weather from Open-Meteo without ever crashing the assistant.
// It sends only a typed city name (or coordinates from coarse location), keeps
// the last good reply in a small JSON file, and falls back to that file when
// the network is down.

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/weather_constants.dart';

/// The tiny part of an HTTP client this service needs, so tests can fake it.
abstract class WeatherHttpClient {
  const WeatherHttpClient();

  /// Performs one GET request and returns the raw response.
  Future<http.Response> get(Uri url);
}

/// Default client used by the real app.
class HttpWeatherClient implements WeatherHttpClient {
  const HttpWeatherClient();

  @override
  Future<http.Response> get(Uri url) => http.get(url);
}

/// A minimal latitude/longitude pair. No location package is needed: Android
/// can pass coarse coordinates to Dart through a method channel.
class WeatherPosition {
  const WeatherPosition({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

/// Supplies coarse device location, or null when it is not available.
/// The app wires this to its own Android permission flow.
typedef WeatherLocationProvider = Future<WeatherPosition?> Function();

/// The safe answer returned to the caller. Network and JSON errors are turned
/// into a failure message instead of thrown exceptions.
class WeatherResult {
  const WeatherResult({
    required this.isSuccess,
    required this.message,
    this.place,
    this.country,
    this.temperature,
    this.apparentTemperature,
    this.weatherCode,
    this.windSpeed,
    this.precipitationProbability,
    this.dailyCodes = const <int>[],
    this.dailyMax = const <double>[],
    this.dailyMin = const <double>[],
    this.dailyPrecipitation = const <double>[],
    this.language = weatherEnglish,
    this.cacheAgePhrase,
  });

  /// Creates the friendly error result used for every failure path.
  factory WeatherResult.failure(String message) {
    return WeatherResult(isSuccess: false, message: message);
  }

  final bool isSuccess;
  final String message;
  final String? place;
  final String? country;
  final double? temperature;
  final double? apparentTemperature;
  final int? weatherCode;
  final double? windSpeed;
  final double? precipitationProbability;
  final List<int> dailyCodes;
  final List<double> dailyMax;
  final List<double> dailyMin;
  final List<double> dailyPrecipitation;
  final String language;

  /// Set when this answer came from the saved file, e.g.
  /// "this is from 2 hours ago".
  final String? cacheAgePhrase;
}

/// One saved forecast, with the time it was written.
class _CachedWeather {
  const _CachedWeather({
    required this.savedAt,
    required this.place,
    required this.country,
    required this.language,
    required this.forecast,
  });

  final DateTime savedAt;
  final String place;
  final String country;
  final String language;
  final Map<String, dynamic> forecast;
}

/// Human wording for the age of a cached answer.
String weatherAgePhrase(DateTime savedAt, {DateTime? now}) {
  final difference = (now ?? DateTime.now()).difference(savedAt);
  final minutes = difference.inMinutes;
  if (minutes < 1) return 'this is from a moment ago';
  if (minutes < 60) {
    return 'this is from $minutes minute${minutes == 1 ? '' : 's'} ago';
  }
  final hours = difference.inHours;
  if (hours < 24) {
    return 'this is from $hours hour${hours == 1 ? '' : 's'} ago';
  }
  final days = difference.inDays;
  return 'this is from $days day${days == 1 ? '' : 's'} ago';
}

/// Looks up a place by name, then reads the forecast for its coordinates.
/// If no name is given, the injected coarse-location callback is used.
class WeatherService {
  WeatherService({
    WeatherHttpClient? client,
    this.locationProvider,
    Directory? cacheDirectory,
  }) : _client = client ?? const HttpWeatherClient(),
       // ignore: prefer_initializing_formals
       _cacheDirectory = cacheDirectory;

  final WeatherHttpClient _client;
  final WeatherLocationProvider? locationProvider;
  final Directory? _cacheDirectory;

  /// Returns a result object. It never throws for network, JSON or file errors.
  Future<WeatherResult> getWeather({
    String? place,
    String language = weatherEnglish,
  }) async {
    try {
      final typedName = place?.trim() ?? '';
      late final double latitude;
      late final double longitude;
      late final String placeName;
      late final String country;

      if (typedName.isNotEmpty) {
        final geo = await _getJson(_geocodingUri(typedName, language));
        final results = geo['results'];
        if (results is! List || results.isEmpty) {
          return WeatherResult.failure(
            'I could not find "$typedName". Try another city.',
          );
        }
        final first = results.first;
        if (first is! Map<String, dynamic>) {
          return WeatherResult.failure('That place could not be read.');
        }
        final lat = _asDouble(first['latitude']);
        final lon = _asDouble(first['longitude']);
        if (lat == null || lon == null) {
          return WeatherResult.failure('That place has no coordinates.');
        }
        latitude = lat;
        longitude = lon;
        placeName = first['name']?.toString() ?? typedName;
        country = first['country']?.toString() ?? '';
      } else {
        final position = await _coarsePosition();
        if (position == null) {
          return WeatherResult.failure(
            'Tell me a city, for example "weather in Pune", or allow coarse '
            'location access.',
          );
        }
        latitude = position.latitude;
        longitude = position.longitude;
        placeName = 'your location';
        country = '';
      }

      final forecast = await _getJson(_forecastUri(latitude, longitude));
      final result = _resultFrom(
        forecast: forecast,
        place: placeName,
        country: country,
        language: language,
      );
      // A cache write must never turn a good answer into an error.
      try {
        await _saveCache(
          place: placeName,
          country: country,
          language: language,
          forecast: forecast,
        );
      } on Object {
        // Ignore storage errors: the live answer is still valid.
      }
      return result;
    } on Object {
      final cached = await _readCache();
      if (cached != null) {
        final age = weatherAgePhrase(cached.savedAt);
        return _resultFrom(
          forecast: cached.forecast,
          place: cached.place,
          country: cached.country,
          language: cached.language,
          cacheAgePhrase: age,
        );
      }
      return WeatherResult.failure(
        'Weather is unavailable right now. Check the internet and try again.',
      );
    }
  }

  /// Asks Android for a coarse position, if a callback was supplied.
  Future<WeatherPosition?> _coarsePosition() async {
    final provider = locationProvider;
    if (provider == null) return null;
    try {
      return await provider().timeout(weatherTimeout);
    } on Object {
      return null;
    }
  }

  /// Builds the geocoding address. Only the typed place name is sent.
  Uri _geocodingUri(String name, String language) {
    return Uri.https(
      weatherGeocodingHost,
      weatherGeocodingPath,
      <String, String>{
        'name': name,
        'count': weatherGeocodingCount,
        'language': language,
      },
    );
  }

  /// Builds the forecast address from coordinates only.
  Uri _forecastUri(double latitude, double longitude) {
    return Uri.https(weatherForecastHost, weatherForecastPath, <String, String>{
      'latitude': latitude.toString(),
      'longitude': longitude.toString(),
      'current': weatherCurrentFields,
      'daily': weatherDailyFields,
      'timezone': 'auto',
      'forecast_days': weatherForecastDays,
    });
  }

  /// One GET with an eight-second limit and simple response checking.
  Future<Map<String, dynamic>> _getJson(Uri url) async {
    final response = await _client.get(url).timeout(weatherTimeout);
    if (response.statusCode != 200) {
      throw FormatException('Weather service replied ${response.statusCode}.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Weather reply was not an object.');
    }
    return decoded;
  }

  /// Turns the forecast JSON into the data object used by the tool.
  WeatherResult _resultFrom({
    required Map<String, dynamic> forecast,
    required String place,
    required String country,
    required String language,
    String? cacheAgePhrase,
  }) {
    final current = forecast['current'];
    final currentMap = current is Map<String, dynamic> ? current : null;
    final daily = forecast['daily'];
    final dailyMap = daily is Map<String, dynamic> ? daily : null;

    final result = WeatherResult(
      isSuccess: true,
      message: '',
      place: place,
      country: country,
      temperature: _asDouble(currentMap?['temperature_2m']),
      apparentTemperature: _asDouble(currentMap?['apparent_temperature']),
      weatherCode: _asInt(currentMap?['weather_code']),
      windSpeed: _asDouble(currentMap?['wind_speed_10m']),
      precipitationProbability: _asDouble(
        currentMap?['precipitation_probability'],
      ),
      dailyCodes: _intList(dailyMap?['weather_code']),
      dailyMax: _doubleList(dailyMap?['temperature_2m_max']),
      dailyMin: _doubleList(dailyMap?['temperature_2m_min']),
      dailyPrecipitation: _doubleList(
        dailyMap?['precipitation_probability_max'],
      ),
      language: language,
      cacheAgePhrase: cacheAgePhrase,
    );

    var message = _currentMessage(result, place);
    if (cacheAgePhrase != null) message = '$message ($cacheAgePhrase)';
    return WeatherResult(
      isSuccess: true,
      message: message,
      place: result.place,
      country: result.country,
      temperature: result.temperature,
      apparentTemperature: result.apparentTemperature,
      weatherCode: result.weatherCode,
      windSpeed: result.windSpeed,
      precipitationProbability: result.precipitationProbability,
      dailyCodes: result.dailyCodes,
      dailyMax: result.dailyMax,
      dailyMin: result.dailyMin,
      dailyPrecipitation: result.dailyPrecipitation,
      language: result.language,
      cacheAgePhrase: result.cacheAgePhrase,
    );
  }

  /// Short spoken sentence for the current conditions.
  String _currentMessage(WeatherResult result, String place) {
    final temperature = result.temperature;
    if (temperature == null) {
      return weatherIsHindi(result.language)
          ? 'अभी मौसम की जानकारी नहीं मिली।'
          : 'Weather details are not available right now.';
    }
    final phrase = weatherPhrase(
      result.weatherCode ?? 3,
      language: result.language,
    );
    final tempText = '${temperature.round()}°C';
    final feels = result.apparentTemperature;
    if (weatherIsHindi(result.language)) {
      var text = '$place में $tempText, $phrase।';
      if (feels != null) text = '$text महसूस ${feels.round()}°C।';
      return text;
    }
    var text = 'In $place: $tempText, $phrase.';
    if (feels != null) text = '$text Feels like ${feels.round()}°C.';
    return text;
  }

  /// Writes the last good answer with a timestamp for offline use.
  Future<void> _saveCache({
    required String place,
    required String country,
    required String language,
    required Map<String, dynamic> forecast,
  }) async {
    final file = await _cacheFile();
    final payload = <String, dynamic>{
      'savedAt': DateTime.now().toIso8601String(),
      'place': place,
      'country': country,
      'language': language,
      'forecast': forecast,
    };
    await file.writeAsString(jsonEncode(payload), flush: true);
  }

  /// Reads the saved answer, or null when it is missing or damaged.
  Future<_CachedWeather?> _readCache() async {
    try {
      final file = await _cacheFile();
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      final savedAt = DateTime.tryParse(decoded['savedAt']?.toString() ?? '');
      final forecast = decoded['forecast'];
      if (savedAt == null || forecast is! Map<String, dynamic>) return null;
      return _CachedWeather(
        savedAt: savedAt,
        place: decoded['place']?.toString() ?? 'your location',
        country: decoded['country']?.toString() ?? '',
        language: decoded['language']?.toString() ?? weatherEnglish,
        forecast: forecast,
      );
    } on Object {
      return null;
    }
  }

  /// Uses the injected test directory, or the real app support directory.
  Future<File> _cacheFile() async {
    final directory = _cacheDirectory ?? await getApplicationSupportDirectory();
    return File(p.join(directory.path, weatherCacheFileName));
  }
}

/// Reads a number from JSON, which may hold an int, double or numeric string.
double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

/// Reads a whole number from JSON.
int? _asInt(Object? value) {
  final number = _asDouble(value);
  return number?.round();
}

/// Reads a JSON list of numbers.
List<double> _doubleList(Object? value) {
  if (value is! List) return const <double>[];
  return value.map(_asDouble).whereType<double>().toList();
}

/// Reads a JSON list of whole numbers, such as WMO weather codes.
List<int> _intList(Object? value) {
  if (value is! List) return const <int>[];
  return value.map((item) => _asInt(item)).whereType<int>().toList();
}
