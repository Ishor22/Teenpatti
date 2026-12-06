import 'package:material_ui/material_ui.dart' hide Card, Table;

import '../core/cards.dart';

import 'playing_card.dart';
import 'theme.dart';
import 'tp_scaffold.dart';

/// How to Play, with examples, in the shared landscape frame. Scrolls on small screens.
class HowToPlayScreen extends StatelessWidget {
  const HowToPlayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TpScaffold(
      title: 'How to play',
      maxContentWidth: 980,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const _Section('Goal', 'Win the pot with the best three-card hand, or make everyone else fold.'),
          const _Section('Boot', 'Each round everyone puts in the boot (10 chips) before cards are dealt. You get three cards.'),
          const _Section(
            'Blind or Seen',
            'Blind: bet without looking at your cards. Seen: look first; looking is free, but a seen player pays double.',
          ),
          const _Section('Chaal', 'Match the current stake. Example: stake 10. Blind chaal costs 10. Seen chaal costs 20.'),
          const _Section('Raise', 'Increase the stake, for example from 10 to 30. Everyone who stays pays the new stake.'),
          const _Section('Pack', 'Fold. You lose what you already put in.'),
          const _Section('Show', 'When only two players remain and it is your turn, pay the chaal to compare hands. The stronger hand wins.'),
          const _Section(
            'Side Show',
            'When three or more players remain and you are Seen, pay the chaal to ask the previous Seen player to compare cards privately. They may accept or refuse. If accepted, the weaker hand packs; on a tie, the player who asked packs.',
          ),
          const _Section(
            'All-in',
            'If you cannot pay the chaal, you may go all-in with all your chips. You can then only win the part of the pot you matched; chips others bet beyond that form a side pot, and any uncalled excess is returned.',
          ),
          const _HandRanks(),
          const _Section(
            'Sequences',
            'A-K-Q is the highest sequence, A-2-3 the second highest, then K-Q-J down to 4-3-2. The same order applies to pure sequences.',
          ),
          const _Section('Ties', 'Equal hands split the pot. Any odd chip goes to the first winner by seat.'),
          const _Section('Practice chips', 'You start with 5,000 virtual chips. They have no money value. Reset them any time in Settings.'),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.body);
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TpPanel(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: TpColors.gold),
            ),
            const SizedBox(height: 4),
            Text(body, style: const TextStyle(fontSize: 15, height: 1.4)),
          ],
        ),
      ),
    );
  }
}

/// The six hand categories, each shown with real example cards.
class _HandRanks extends StatelessWidget {
  const _HandRanks();

  @override
  Widget build(BuildContext context) {
    const examples = [
      ('Trail', 'Three of a kind', [Card(7, 0), Card(7, 1), Card(7, 2)]),
      ('Pure sequence', 'Three in a row, one suit', [Card(4, 1), Card(5, 1), Card(6, 1)]),
      ('Sequence', 'Three in a row', [Card(9, 0), Card(10, 2), Card(11, 3)]),
      ('Colour', 'Three of one suit', [Card(2, 3), Card(9, 3), Card(13, 3)]),
      ('Pair', 'Two of the same rank', [Card(12, 0), Card(12, 2), Card(3, 1)]),
      ('High card', 'The highest card wins', [Card(14, 1), Card(9, 0), Card(4, 2)]),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TpPanel(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Hand rankings, best first',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: TpColors.gold),
            ),
            const SizedBox(height: 8),
            for (final (i, e) in examples.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(
                        '${i + 1}.',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: TpColors.gold),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: Text(e.$1, style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    for (final card in e.$3)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: PlayingCard(card: card, width: 30),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(e.$2, style: const TextStyle(color: TpColors.muted)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// About: version, offline note and support.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TpScaffold(
      title: 'About',
      child: Center(
        child: TpPanel(
          padding: const EdgeInsets.all(24),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Teen Patti',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: TpColors.gold),
              ),
              SizedBox(height: 2),
              Text('Version 1.0.0 (test build)', style: TextStyle(color: TpColors.muted)),
              SizedBox(height: 14),
              Text(
                'An original three-card game. Version 1.0 plays fully offline against one to four computer opponents.',
                style: TextStyle(fontSize: 16),
              ),
              SizedBox(height: 10),
              Text(
                'Practice chips are virtual. They have no money value and cannot be bought, withdrawn or exchanged.',
                style: TextStyle(fontSize: 16),
              ),
              SizedBox(height: 10),
              Text(
                'No account or internet connection is needed. The app stores only your practice chips and settings on this device.',
                style: TextStyle(fontSize: 16),
              ),
              SizedBox(height: 14),
              Text('Report bugs: github.com/Ishor22/Teenpatti/issues', style: TextStyle(color: TpColors.gold)),
            ],
          ),
        ),
      ),
    );
  }
}
