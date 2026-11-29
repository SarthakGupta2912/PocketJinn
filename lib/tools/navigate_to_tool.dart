// What is this file for?
// A safe tool that hands directions to Android. The map app stays in charge,
// so Pocket Jinn never moves or navigates the user by itself.
import '../services/maps_service.dart';
import 'base_tool.dart';

/// Opens directions to a spoken destination in a maps app.
class NavigateToTool extends BaseTool {
  const NavigateToTool({required this.maps});

  /// Bridge that reaches the Kotlin map handoff.
  final MapsService maps;

  @override
  String get name => 'navigate_to';

  @override
  String get description =>
      'Open directions to a place. Modes are driving, walking, transit '
      'or bicycling; driving is used when no mode is given.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{
      'destination': {
        'type': 'string',
        'description': 'The place to go to, exactly as the user said it.',
      },
      'mode': {
        'type': 'string',
        'enum': <String>['driving', 'walking', 'transit', 'bicycling'],
        'description': 'How to travel. Defaults to driving.',
      },
      'latin': {
        'type': 'string',
        'description': 'Optional Latin spelling when the place is non-Latin.',
      },
    },
    'required': <String>['destination'],
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    final destination = _text(arguments['destination']);
    if (destination.isEmpty) {
      return const {'status': 'error', 'message': 'Say the destination first.'};
    }
    final mode = _modeCode(arguments['mode']);
    if (mode == null) {
      return const {
        'status': 'error',
        'message': 'Use driving, walking, transit or bicycling.',
      };
    }
    final latin = _latinFor(arguments['latin'], destination);
    try {
      final message = await maps.navigateTo(destination, mode, latin: latin);
      return {'status': 'success', 'message': message};
    } on Object catch (error) {
      return {
        'status': 'error',
        'message': 'Directions could not open: $error',
      };
    }
  }

  /// Turns the friendly model name into the short code Kotlin expects.
  String? _modeCode(Object? value) {
    if (value == null) return 'd';
    if (value is! String) return null;
    switch (value.trim().toLowerCase()) {
      case 'driving':
        return 'd';
      case 'walking':
        return 'w';
      case 'transit':
        return 'r';
      case 'bicycling':
        return 'b';
      default:
        return null;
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
