// What is this file for?
// Answers "what phone is this / how much space is free?" from local device
// facts only: battery, storage, RAM, Android version, model and network
// kind. The Wi-Fi network name is never read (it needs location access).

import '../services/app_inventory_service.dart';
import 'base_tool.dart';

/// Reports basic facts about this phone.
class DeviceInfoTool extends BaseTool {
  const DeviceInfoTool({required this.inventory});

  /// Source of the on-device facts.
  final AppInventoryService inventory;

  @override
  String get name => 'device_info';

  @override
  String get description =>
      'This device: battery and charging, free storage, available RAM, '
      'Android version, phone model and network type.';

  @override
  Map<String, dynamic> get parameters => const {
    'type': 'object',
    'properties': <String, dynamic>{},
  };

  @override
  Future<Map<String, dynamic>> run(Map<String, dynamic> arguments) async {
    Map<dynamic, dynamic> info;
    try {
      info = await inventory.deviceInfo();
    } on Object catch (error) {
      return {
        'status': 'error',
        'message': 'Device info could not be read: $error',
      };
    }
    final parts = <String>[];
    final model = info['model']?.toString() ?? '';
    final android = info['androidVersion']?.toString() ?? '';
    if (model.isNotEmpty || android.isNotEmpty) {
      parts.add(
        [
          if (model.isNotEmpty) model,
          if (android.isNotEmpty) 'Android $android',
        ].join(' '),
      );
    }
    final percent = info['batteryPercent'];
    if (percent is num && percent >= 0) {
      final charging = info['isCharging'] == true;
      parts.add(
        'battery ${percent.toInt()} percent${charging ? ', charging' : ''}',
      );
    }
    final freeStorage = info['freeStorageBytes'];
    final totalStorage = info['totalStorageBytes'];
    if (freeStorage is num && totalStorage is num && totalStorage > 0) {
      parts.add(
        '${_gigabytes(freeStorage.toInt())} free of '
        '${_gigabytes(totalStorage.toInt())} storage',
      );
    }
    final freeRam = info['availableRamBytes'];
    if (freeRam is num && freeRam > 0) {
      parts.add('${_gigabytes(freeRam.toInt())} RAM available');
    }
    final network = info['networkType']?.toString() ?? '';
    if (network.isNotEmpty && network != 'unknown') {
      parts.add('on $network');
    }
    if (parts.isEmpty) {
      return const {
        'status': 'error',
        'message': 'Device info is unavailable.',
      };
    }
    return {
      'status': 'success',
      'message': 'This phone: ${parts.join(', ')}.',
      'info': {for (final e in info.entries) e.key.toString(): e.value},
    };
  }

  String _gigabytes(int bytes) {
    final gb = bytes / (1024 * 1024 * 1024);
    return '${gb.toStringAsFixed(1)} GB';
  }
}
