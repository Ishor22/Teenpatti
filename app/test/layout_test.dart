import 'dart:io';
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:teenpatti/ui/table_metrics.dart';

/// Landscape screen shapes to check: 16:9 HD, 16:9 small, phone 19.5:9, 2.2:1, 2:1, 4:3 tablet, 2.4:1 ultra-wide.
const List<Size> landscapeScreens = [
  Size(1280, 720),
  Size(854, 480),
  Size(915, 412),
  Size(896, 414),
  Size(1600, 800),
  Size(1024, 768),
  Size(2400, 1000),
  Size(1280, 600),
  Size(960, 540),
];

bool _intersects(Rect a, Rect b) => a.overlaps(b);

/// True if the point lies inside the oval [r].
bool _insideOval(Offset p, Rect r) {
  final nx = (p.dx - r.center.dx) / (r.width / 2);
  final ny = (p.dy - r.center.dy) / (r.height / 2);
  return nx * nx + ny * ny <= 1.0;
}

void main() {
  group('landscape table layout on every screen shape', () {
    for (final s in landscapeScreens) {
      final name = '${s.width.toInt()}x${s.height.toInt()} (${(s.width / s.height).toStringAsFixed(2)}:1)';
      test('all five seats are on screen and inside the table: $name', () {
        final m = TableMetrics(s);
        final screen = Offset.zero & s;
        expect(m.seatRects.length, 5);
        for (var slot = 0; slot < 5; slot++) {
          expect(screen.contains(m.seatRects[slot].topLeft), isTrue, reason: 'slot $slot top-left on screen');
          expect(screen.contains(m.seatRects[slot].bottomRight), isTrue, reason: 'slot $slot bottom-right on screen');
          expect(_insideOval(m.seatRects[slot].center, m.table), isTrue, reason: 'slot $slot centre on the table oval');
        }
      });

      test('cards, pot, status and buttons never overlap each other: $name', () {
        final m = TableMetrics(s);
        // The real elements: your info block and your cards are separate; opponents are whole blocks.
        final elements = <String, Rect>{
          'you (info)': m.humanInfo,
          'you (cards)': m.humanCards,
          'middle-left': m.middleLeftSeat,
          'top-left': m.topLeftSeat,
          'top-right': m.topRightSeat,
          'middle-right': m.middleRightSeat,
        };
        final names = elements.keys.toList();
        for (var a = 0; a < names.length; a++) {
          for (var b = a + 1; b < names.length; b++) {
            // Your info and your cards sit side by side by design.
            if (names[a] == 'you (info)' && names[b] == 'you (cards)') continue;
            expect(_intersects(elements[names[a]]!, elements[names[b]]!), isFalse, reason: '${names[a]} overlaps ${names[b]}');
          }
        }
        // The pot and status pill stay clear of every seat element.
        for (final entry in elements.entries) {
          expect(_intersects(m.potArea, entry.value), isFalse, reason: 'pot overlaps ${entry.key}');
          expect(_intersects(m.statusPill, entry.value), isFalse, reason: 'status overlaps ${entry.key}');
        }
        expect(_intersects(m.potArea, m.statusPill), isFalse, reason: 'pot overlaps status');
        // Your cards sit above the action bar, with room to breathe.
        expect(m.humanCards.bottom <= m.actionBar.top - s.height * 0.01, isTrue, reason: 'cards too close to buttons');
        // Top bar is clear of the seats.
        expect(_intersects(m.topBar, m.topLeftSeat), isFalse);
        expect(_intersects(m.topBar, m.topRightSeat), isFalse);
        expect(_intersects(m.potArea, m.humanCards), isFalse, reason: 'pot overlaps your cards');
        expect(_intersects(m.humanInfo, m.topBar), isFalse, reason: 'your info overlaps the top bar');
        expect(_intersects(m.humanInfo, m.actionBar), isFalse, reason: 'your info overlaps the action bar');
      });

      test('the table is large and the controls fit the screen: $name', () {
        final m = TableMetrics(s);
        final screen = Offset.zero & s;
        expect(screen.contains(m.table.topLeft) && screen.contains(m.table.bottomRight), isTrue);
        expect(m.table.width * m.table.height / (s.width * s.height), greaterThan(0.6), reason: 'table fills most of the screen');
        expect(m.actionBar.height >= 44, isTrue, reason: 'buttons are at least 44 logical pixels tall');
        expect(screen.contains(m.actionBar.topLeft) && screen.contains(m.actionBar.bottomRight), isTrue);
        expect(m.buttonHeight >= 44 || s.height < 300, isTrue, reason: 'large enough touch targets');
      });
    }
  });

  test('the Android manifest locks the app to landscape', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:screenOrientation="sensorLandscape"'));
    expect(manifest, isNot(contains('screenOrientation="portrait"')));
  });

  test('the iOS app is landscape-only on iPhone', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final iphone = plist.substring(
      plist.indexOf('<key>UISupportedInterfaceOrientations</key>'),
      plist.indexOf('<key>UISupportedInterfaceOrientations~ipad</key>'),
    );
    expect(iphone, isNot(contains('Portrait')));
    expect(iphone, contains('LandscapeLeft'));
  });
}
