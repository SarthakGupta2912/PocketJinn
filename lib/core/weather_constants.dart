// What is this file for?
// Keeps the Open-Meteo addresses, field lists, timing and WMO weather-code words
// in one place, so the weather service and tool never repeat magic values.

/// Open-Meteo geocoding turns a typed city name into latitude and longitude.
/// The free tier is for non-commercial use only; a commercial product needs a
/// paid plan. Pocket Jinn uses the free, non-commercial tier.
const String weatherGeocodingHost = 'geocoding-api.open-meteo.com';
const String weatherGeocodingPath = '/v1/search';

/// Open-Meteo forecast returns current conditions and the daily outlook.
/// The same non-commercial limit applies here.
const String weatherForecastHost = 'api.open-meteo.com';
const String weatherForecastPath = '/v1/forecast';

/// Never wait longer than this for one weather or geocoding reply.
const Duration weatherTimeout = Duration(seconds: 8);

/// The exact current fields requested from Open-Meteo.
const String weatherCurrentFields =
    'temperature_2m,apparent_temperature,weather_code,wind_speed_10m,'
    'precipitation_probability';

/// The exact daily fields requested from Open-Meteo.
const String weatherDailyFields =
    'weather_code,temperature_2m_max,temperature_2m_min,'
    'precipitation_probability_max';

/// How many future days to ask for. Day indexes 0 to 3 stay covered.
const String weatherForecastDays = '4';

/// One result per typed name is enough for a spoken command.
const String weatherGeocodingCount = '1';

/// Name of the small JSON file that remembers the last good reply.
const String weatherCacheFileName = 'weather_cache.json';

/// Language code passed to geocoding and used to pick weather words.
const String weatherEnglish = 'en';
const String weatherHindi = 'hi';

/// Friendly English words for the WMO weather codes Open-Meteo returns.
const Map<int, String> weatherCodeEnglish = <int, String>{
  0: 'clear sky',
  1: 'mainly clear',
  2: 'partly cloudy',
  3: 'overcast',
  45: 'fog',
  48: 'rime fog',
  51: 'light drizzle',
  53: 'moderate drizzle',
  55: 'dense drizzle',
  56: 'light freezing drizzle',
  57: 'dense freezing drizzle',
  61: 'light rain',
  63: 'moderate rain',
  65: 'heavy rain',
  66: 'light freezing rain',
  67: 'heavy freezing rain',
  71: 'light snow',
  73: 'moderate snow',
  75: 'heavy snow',
  77: 'snow grains',
  80: 'light rain showers',
  81: 'moderate rain showers',
  82: 'violent rain showers',
  85: 'light snow showers',
  86: 'heavy snow showers',
  95: 'thunderstorm',
  96: 'thunderstorm with slight hail',
  99: 'thunderstorm with heavy hail',
};

/// The same WMO codes in simple Hindi for Hindi voice commands.
const Map<int, String> weatherCodeHindi = <int, String>{
  0: 'साफ आकाश',
  1: 'मुख्यतः साफ',
  2: 'आंशिक बादल',
  3: 'बादल छाए हुए',
  45: 'धुंध',
  48: 'पाला धुंध',
  51: 'हल्की बूंदाबांदी',
  53: 'मध्यम बूंदाबांदी',
  55: 'घनी बूंदाबांदी',
  56: 'हल्की जमने वाली बूंदाबांदी',
  57: 'घनी जमने वाली बूंदाबांदी',
  61: 'हल्की बारिश',
  63: 'मध्यम बारिश',
  65: 'भारी बारिश',
  66: 'हल्की जमने वाली बारिश',
  67: 'भारी जमने वाली बारिश',
  71: 'हल्की बर्फबारी',
  73: 'मध्यम बर्फबारी',
  75: 'भारी बर्फबारी',
  77: 'बर्फ के दाने',
  80: 'हल्की बारिश की बूंदें',
  81: 'मध्यम बारिश की बूंदें',
  82: 'तेज बारिश की बूंदें',
  85: 'हल्की बर्फ की बूंदें',
  86: 'भारी बर्फ की बूंदें',
  95: 'आंधी के साथ बिजली',
  96: 'बिजली के साथ हल्की ओले',
  99: 'बिजली के साथ भारी ओले',
};

/// Returns a short spoken phrase for one WMO code.
/// Anything starting with "hi" uses Hindi; everything else uses English.
String weatherPhrase(int code, {String language = weatherEnglish}) {
  final isHindi = language.toLowerCase().startsWith('hi');
  final words = isHindi ? weatherCodeHindi : weatherCodeEnglish;
  return words[code] ?? (isHindi ? 'बदलता मौसम' : 'variable weather');
}

/// True when this language should produce Hindi phrases.
bool weatherIsHindi(String language) => language.toLowerCase().startsWith('hi');
