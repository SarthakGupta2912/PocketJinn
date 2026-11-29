// What is this file for?
// A risky tool that opens the Android share sheet for the current location.
// It asks first, and it only reports success when Android opens the sheet.
import '../services/maps_service.dart';
import 'base_tool.dart';

/// Shares the current location through an app chosen by the user.
class ShareMyLocationTool extends BaseTool {
  const ShareMyLocationTool({required this.maps});

  /// Bridge that reaches the Kotlin map handoff.
  final MapsService maps;

  @override
  String get name => 'share_my_location';

  @override
  String get description =>
      'Open the share sheet to send your current location to an app you '
      'choose.';

  @override
  bool get isRisky => true;

  @override
  String get confirmationMessage => 'Share your current location with an app?';

  @override
  String get confirmationLabel => 'Share location';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{},
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    try {
      final message = await maps.shareMyLocation();
      return {'status': 'success', 'message': message};
    } on Object catch (error) {
      return {
        'status': 'error',
        'message': 'Your location could not be shared: $error',
      };
    }
  }
}
