import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Card, Table;
import 'package:flutter_test/flutter_test.dart';
import 'package:teenpatti/core/cards.dart';
import 'package:teenpatti/ui/playing_card.dart';
import 'package:teenpatti/ui/theme.dart';

import 'fonts_setup.dart';

/// All 52 cards: every rank with every suit.
List<Card> allCards() => [
  for (var suit = 0; suit < 4; suit++)
    for (var rank = 2; rank <= 14; rank++) Card(rank, suit),
];

void main() {
  setUpAll(loadRoboto);

  test('every rank has the right label (2..10, J, Q, K, A)', () {
    expect([for (var r = 2; r <= 14; r++) rankLabel(r)], ['2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A']);
  });

  test('hearts and diamonds are red, clubs and spades are black, for all 52 cards', () {
    for (final card in allCards()) {
      final red = card.suit == 1 || card.suit == 2;
      expect(isRedSuit(card.suit), red, reason: '$card');
      expect(suitInk(card.suit) == const Color(0xFFC8102E), red, reason: '$card');
    }
    expect(allCards().length, 52);
    expect(allCards().toSet().length, 52, reason: 'no duplicate cards');
  });

  test('each suit symbol is a valid shape inside its unit box', () {
    for (var suit = 0; suit < 4; suit++) {
      final bounds = suitPath(suit).getBounds();
      expect(bounds.width, greaterThan(0.5), reason: suitNames[suit]);
      expect(bounds.height, greaterThan(0.5), reason: suitNames[suit]);
      expect(bounds.left, greaterThanOrEqualTo(-0.001));
      expect(bounds.top, greaterThanOrEqualTo(-0.001));
      expect(bounds.right, lessThanOrEqualTo(1.001));
      expect(bounds.bottom, lessThanOrEqualTo(1.001));
    }
  });

  test('pip layouts place the right number of pips for 2..10', () {
    for (var r = 2; r <= 10; r++) {
      expect(pipLayout(r).length, r, reason: 'rank $r');
    }
  });

  testWidgets('every card renders at the same proportions and never overflows its box', (tester) async {
    for (final width in [36.0, 60.0, 96.0]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: teenPattiTheme(),
          home: Scaffold(
            body: Center(
              child: Wrap(
                children: [
                  for (final card in allCards())
                    Padding(
                      padding: const EdgeInsets.all(2),
                      child: PlayingCard(card: card, width: width),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'no layout or paint errors at width $width');
      final count = find.byType(PlayingCard).evaluate().length;
      expect(count, 52);
      for (var i = 0; i < count; i++) {
        final size = tester.getSize(find.byType(PlayingCard).at(i));
        expect(size.width, width, reason: 'card $i width');
        expect(size.height, closeTo(width * cardAspect, 0.001), reason: 'card $i keeps 2.5:3.5 proportions');
      }
    }
  });

  testWidgets('a card back renders without errors', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Center(child: PlayingCard(width: 80))),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(PlayingCard)).height, closeTo(80 * cardAspect, 0.001));
  });

  testWidgets('golden: all 52 cards on one sheet', (tester) async {
    tester.view.physicalSize = const ui.Size(1100, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: teenPattiTheme(),
        home: Scaffold(
          backgroundColor: TpColors.background,
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(spacing: 10, runSpacing: 10, children: [for (final card in allCards()) PlayingCard(card: card, width: 76)]),
          ),
        ),
      ),
    );
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/cards_all_52.png'));
  });
}
