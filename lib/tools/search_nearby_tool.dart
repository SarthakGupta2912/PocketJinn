// What is this file for?
// A safe tool that asks Android to search for something nearby on a map,
// such as a petrol pump, ATM or hospital.
import '../services/maps_service.dart';
import 'base_tool.dart';

/// Searches for a place or service near the current location.
class SearchNearbyTool extends BaseTool {
  const SearchNearbyTool({required this.maps});

  /// Bridge that reaches the Kotlin map handoff.
  final MapsService maps;

  @override
  String get name => 'search_nearby';

  @override
  String get description =>
      'Find a nearby place such as a petrol pump. Only for nearby places, '
      'never for general web searches.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'query': {
        'type': 'string',
        'description': 'What to find nearby, exactly as the user said it.',
      },
      'latin': {
        'type': 'string',
        'description': 'Optional Latin spelling when the query is non-Latin.',
      },
    },
    'required': <String>['query'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final query = _text(arguments['query']);
    if (query.isEmpty) {
      return const {'status': 'error', 'message': 'Say what to search for.'};
    }
    final latin = _latinFor(arguments['latin'], query);
    try {
      final message = await maps.searchNearby(query, latin: latin);
      return {'status': 'success', 'message': message};
    } on Object catch (error) {
      return {
        'status': 'error',
        'message': 'The search could not open: $error',
      };
    }
  }

  /// Reads a short string argument, or an empty string when it is missing.
  String _text(Object? value) => value is String ? value.trim() : '';

  /// Uses the transliteration only when the spoken text is not Latin already.
  String? _latinFor(Object? value, String original) {
    if (!isNonLatinText(original) || value is! String) return null;
    final latin = value.trim();
    return latin.isEmpty ? null : latin;
  }
}
