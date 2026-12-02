import 'package:flutter/material.dart';

import 'theme.dart';

/// How to Play: the rules in plain language, with examples.
class HowToPlayScreen extends StatelessWidget {
  const HowToPlayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('How to play'), backgroundColor: TpColors.panel),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          _Section('Goal', 'Win the pot with the best three-card hand, or make everyone else fold.'),
          _Section('Boot', 'Each round every player puts in the boot (10 chips) before cards are dealt. You get three cards.'),
          _Section('Blind or Seen',
              'Blind: bet without looking at your cards.\nSeen: look at your cards first. Looking is free, but a seen player pays double.'),
          _Section('Chaal', 'Match the current stake.\nExample: stake 10. Blind chaal costs 10. Seen chaal costs 20.'),
          _Section('Raise', 'Increase the stake, for example from 10 to 30. Everyone who stays pays the new stake.'),
          _Section('Pack', 'Fold. You lose what you already put in and watch the rest of the round.'),
          _Section('Show', 'When only two players remain and it is your turn, pay the chaal to compare hands. The stronger hand wins the pot.'),
          _Section('Hand rankings, best first',
              '1. Trail: three of a kind (7 7 7)\n'
              '2. Pure sequence: three in a row, one suit (4 5 6 of hearts)\n'
              '3. Sequence: three in a row (9 10 J)\n'
              '4. Colour: three cards of one suit\n'
              '5. Pair: two of the same rank (Q Q 3)\n'
              '6. High card: the highest card wins'),
          _Section('Sequences', 'Ace is high (Q K A) or low (A 2 3). K A 2 is not a sequence.'),
          _Section('Ties', 'If two hands are exactly equal, the pot is split. Any odd chip goes to the first winner by seat.'),
          _Section('Practice chips', 'You start with 5,000 virtual chips. They have no money value. Reset them any time in Settings.'),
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
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: TpColors.gold)),
          const SizedBox(height: 4),
          Text(body, style: const TextStyle(fontSize: 16, height: 1.4)),
        ],
      ),
    );
  }
}

/// About: version, offline note and support.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About'), backgroundColor: TpColors.panel),
      body: const Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Teen Patti', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: TpColors.gold)),
            SizedBox(height: 4),
            Text('Version 1.0.0 (test build)', style: TextStyle(color: TpColors.muted)),
            SizedBox(height: 16),
            Text('An original three-card game. Version 1.0 plays fully offline against four computer opponents.',
                style: TextStyle(fontSize: 16)),
            SizedBox(height: 12),
            Text('Practice chips are virtual. They have no money value and cannot be bought, withdrawn or exchanged.',
                style: TextStyle(fontSize: 16)),
            SizedBox(height: 12),
            Text('No account or internet connection is needed. The app stores only your practice chips and settings on this device.',
                style: TextStyle(fontSize: 16)),
            SizedBox(height: 16),
            Text('Report bugs: github.com/Ishor22/Teenpatti/issues', style: TextStyle(color: TpColors.gold)),
          ],
        ),
      ),
    );
  }
}
