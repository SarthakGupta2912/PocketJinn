// What is this file for?
// A safe tool that shows one spoken place on a map without starting
// navigation, so the user can see where it is first.
import '../services/maps_service.dart';
import 'base_tool.dart';

/// Shows a place on a map.
class ShowOnMapTool extends BaseTool {
  const ShowOnMapTool({required this.maps});

  /// Bridge that reaches the Kotlin map handoff.
  final MapsService maps;

  @override
  String get name => 'show_on_map';

  @override
  String get description => 'Show a named place on a map without navigating.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'place': {
        'type': 'string',
        'description': 'The place to show, exactly as the user said it.',
      },
      'latin': {
        'type': 'string',
        'description': 'Optional Latin spelling when the place is non-Latin.',
      },
    },
    'required': <String>['place'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final place = _text(arguments['place']);
    if (place.isEmpty) {
      return const {'status': 'error', 'message': 'Say the place first.'};
    }
    final latin = _latinFor(arguments['latin'], place);
    try {
      final message = await maps.showOnMap(place, latin: latin);
      return {'status': 'success', 'message': message};
    } on Object catch (error) {
      return {'status': 'error', 'message': 'The map could not open: $error'};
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
