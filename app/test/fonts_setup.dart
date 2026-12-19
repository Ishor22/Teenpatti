import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AssetImage, ImageConfiguration, ImageStreamListener;
import 'package:flutter_test/flutter_test.dart';

/// Loads Roboto into the test engine so golden screenshots use the real app font, not the blocky test font.
Future<void> loadRoboto() async {
  final regular = await File('test/fonts/Roboto-Regular.ttf').readAsBytes();
  final medium = await File('test/fonts/Roboto-Medium.ttf').readAsBytes();
  final loader = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.view(Uint8List.fromList(regular).buffer)))
    ..addFont(Future.value(ByteData.view(Uint8List.fromList(medium).buffer)));
  // Bold and Black ship with the app; loading them makes buttons and card ranks look as they do on a phone.
  for (final file in ['assets/fonts/Roboto-Bold.ttf', 'assets/fonts/Roboto-Black.ttf']) {
    final bytes = await File(file).readAsBytes();
    loader.addFont(Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
  }
  await loader.load();
  // Material icons (back arrow, settings, help) come from the icon font shipped with the app.
  final icons = await File('test/fonts/MaterialIcons-Regular.otf').readAsBytes();
  final iconLoader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(Uint8List.fromList(icons).buffer)));
  await iconLoader.load();
  // Cinzel, the display font for titles, ships with the app under assets/fonts.
  final cinzel = FontLoader('Cinzel');
  for (final file in ['assets/fonts/Cinzel-Bold.ttf', 'assets/fonts/Cinzel-Black.ttf']) {
    final bytes = await File(file).readAsBytes();
    cinzel.addFont(Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
  }
  await cinzel.load();
}

/// Decodes the table hall picture into the image cache before the table is built, so screenshots show it.
/// (Decoding needs real async work in widget tests; doing it first keeps other plugins' async work out of it.)
Future<void> precacheHall(WidgetTester tester) async {
  await tester.runAsync(() {
    final done = Completer<void>();
    const AssetImage('assets/images/table_hall.jpg')
        .resolve(ImageConfiguration.empty)
        .addListener(ImageStreamListener((_, _) => done.isCompleted ? null : done.complete(), onError: done.completeError));
    return done.future;
  });
}
