// What is this file for?
// A safe Tier 1 tool that turns a model call into a short spoken weather
// answer. It can read today's conditions or a daily outlook for another day.
import '../core/weather_constants.dart';
import '../services/weather_service.dart';
import 'base_tool.dart';

/// Reports live weather, with the saved reply as an offline fallback.
class GetWeatherTool extends BaseTool {
  const GetWeatherTool({required this.weather, this.language = weatherEnglish});

  final WeatherService weather;
  final String language;

  @override
  String get name => 'get_weather';

  @override
  String get description =>
      'Get today\'s weather or a daily outlook for a place. If no place is '
      'given, coarse device location is used.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'place': {
        'type': 'string',
        'description': 'City name, for example Pune. Optional.',
      },
      'day': {
        'type': 'string',
        'description': 'today, tomorrow, or a day index from 0 to 6.',
      },
    },
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final place = _readPlace(arguments['place']);
    final result = await weather.getWeather(place: place, language: language);
    if (!result.isSuccess) {
      return {'status': 'error', 'error': result.message};
    }
    final day = _dayIndex(arguments['day']);
    if (day == null) {
      return const {
        'status': 'error',
        'error': 'Use today, tomorrow, or a day number from 0 to 6.',
      };
    }
    if (day == 0) {
      return {'status': 'success', 'message': result.message};
    }
    return {'status': 'success', 'message': _dailyMessage(result, day)};
  }

  /// Cleans the model's place text and refuses strings that are too long.
  String? _readPlace(Object? value) {
    if (value is! String) return null;
    final cleaned = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty || cleaned.length > 80) return null;
    return cleaned;
  }

  /// Maps today, tomorrow and plain numbers to an index into the daily arrays.
  int? _dayIndex(Object? value) {
    if (value == null) return 0;
    final text = value.toString().trim().toLowerCase();
    if (text.isEmpty || text == 'today' || text == '0') return 0;
    if (text == 'tomorrow' || text == '1') return 1;
    final number = int.tryParse(text);
    if (number != null && number >= 0 && number <= 6) return number;
    return null;
  }

  /// Builds a short sentence from the daily arrays for a future day.
  String _dailyMessage(WeatherResult result, int day) {
    if (day >= result.dailyCodes.length) {
      return 'I only have weather for the next few days.';
    }
    final phrase = weatherPhrase(
      result.dailyCodes[day],
      language: result.language,
    );
    final where = result.place ?? 'your location';
    final hindi = weatherIsHindi(result.language);
    final label = hindi
        ? (day == 1 ? 'कल' : '$day दिन बाद')
        : (day == 1 ? 'Tomorrow' : 'In $day days');

    final buffer = StringBuffer();
    if (hindi) {
      buffer.write('$label $where में $phrase।');
      final high = _numberAt(result.dailyMax, day);
      final low = _numberAt(result.dailyMin, day);
      if (high != null && low != null) {
        buffer.write(' ऊँचा ${high.round()}°C, नीचा ${low.round()}°C।');
      }
      final rain = _numberAt(result.dailyPrecipitation, day);
      if (rain != null) buffer.write(' बारिश की संभावना ${rain.round()}%।');
    } else {
      buffer.write('$label in $where: $phrase.');
      final high = _numberAt(result.dailyMax, day);
      final low = _numberAt(result.dailyMin, day);
      if (high != null && low != null) {
        buffer.write(' High ${high.round()}°C, low ${low.round()}°C.');
      }
      final rain = _numberAt(result.dailyPrecipitation, day);
      if (rain != null) buffer.write(' Chance of rain: ${rain.round()}%.');
    }

    final age = result.cacheAgePhrase;
    return age == null ? buffer.toString() : '$buffer ($age)';
  }

  /// Reads one value from a daily array when that day exists.
  double? _numberAt(List<double> values, int day) {
    return day < values.length ? values[day] : null;
  }
}
