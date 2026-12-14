import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Host side of the on-device tests: saves every screenshot the app takes to build/device_screenshots/.
Future<void> main() async {
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes, [Map<String, Object?>? args]) async {
      final file = File('build/device_screenshots/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(bytes);
      return true;
    },
  );
}
