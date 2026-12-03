import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads Roboto into the test engine so golden screenshots use the real app font, not the blocky test font.
Future<void> loadRoboto() async {
  final regular = await File('test/fonts/Roboto-Regular.ttf').readAsBytes();
  final medium = await File('test/fonts/Roboto-Medium.ttf').readAsBytes();
  final loader = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.view(Uint8List.fromList(regular).buffer)))
    ..addFont(Future.value(ByteData.view(Uint8List.fromList(medium).buffer)));
  await loader.load();
  // Material icons (back arrow, settings, help) come from the icon font shipped with the app.
  final icons = await File('test/fonts/MaterialIcons-Regular.otf').readAsBytes();
  final iconLoader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(Uint8List.fromList(icons).buffer)));
  await iconLoader.load();
}
