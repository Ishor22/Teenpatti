import 'cards.dart';
import 'hand_evaluator.dart';
import 'table.dart';

/// Computer opponent temperament. Values 0..1 are tendencies, not fixed rules.
class BotPersonality {
  const BotPersonality(this.name, this.aggression, this.caution, this.blindPreference, this.showEagerness);
  final String name;
  final double aggression;
  final double caution;
  final double blindPreference;
  final double showEagerness;

  /// The computer opponents in practice mode. A game with N bots uses the first N.
  static const List<BotPersonality> practiceOpponents = [
    BotPersonality('Asha', 0.80, 0.20, 0.60, 0.70),
    BotPersonality('Ravi', 0.35, 0.80, 0.10, 0.20),
    BotPersonality('Meera', 0.55, 0.45, 0.35, 0.50),
    BotPersonality('Dev', 0.65, 0.55, 0.20, 0.90),
  ];
}

/// Hand strength in [0, 1]. Category dominates; the top rank breaks ties.
double handStrength(HandValue hand) {
  final categoryScore = (hand.category.index) / 5.0;
  // Sequences use 15 for A-K-Q and 14 for A-2-3, so cap the rank part at 1.
  final topRank = ((hand.tiebreak[0] - 2) / 12.0).clamp(0.0, 1.0);
  final s = categoryScore * 0.8 + topRank * 0.2;
  return s > 1 ? 1 : s;
}

/// Chooses a legal action for a bot. Inputs are the bot's own cards and the public table view only.
GameAction chooseBotAction({
  required List<Card> ownCards,
  required bool seen,
  required int chips,
  required TableView view,
  required double Function() random,
  BotPersonality? personality,
}) {
  final hand = evaluateHand(ownCards);
  final strength = handStrength(hand);
  final stake = view.stake;
  final maxStake = view.maxStake;
  final allowed = view.allowedActions.toSet();
  final aggression = personality?.aggression ?? 0.5;
  final caution = personality?.caution ?? 0.5;
  final blindPref = personality?.blindPreference ?? 0.3;
  final showEager = personality?.showEagerness ?? 0.5;
  int costOf(int amount) => seen ? amount * 2 : amount;
  bool canAfford(int amount) => chips >= costOf(amount);
  final roll = random();

  // Short-stacked: cannot pay the chaal. Go all-in with a playable hand, otherwise pack.
  if (allowed.contains(ActionType.allIn) && !allowed.contains(ActionType.chaal)) {
    if (!seen && allowed.contains(ActionType.seen) && roll < 0.5) return const GameAction(ActionType.seen);
    final threshold = 0.3 + 0.2 * caution - 0.15 * aggression;
    return strength >= threshold || roll < 0.15 ? const GameAction(ActionType.allIn) : const GameAction(ActionType.pack);
  }

  // Pot pressure: 0 at the start of a hand, 1 once the pot reaches 8 boots per player at the table (40 boots
  // with five players, 16 with two). As the pot grows, bots look, compare (Show / Side Show) and fold more
  // readily, so a hand cannot drag on with endless Chaal at any table size.
  final players = view.seats.whereType<SeatView>().length.clamp(2, 5);
  final pressure = (view.pot / (view.boot * 8 * players)).clamp(0.0, 1.0);

  if (allowed.contains(ActionType.seen) && !seen) {
    var lookChance = strength >= 0.35 ? 0.6 : 0.3;
    lookChance *= (1 - blindPref);
    lookChance += 0.5 * pressure;
    if (roll < lookChance) return const GameAction(ActionType.seen);
  }

  final expensive = stake >= view.boot * 8;
  if (seen && strength < 0.2 && expensive && roll < 0.4 + 0.5 * caution && allowed.contains(ActionType.pack)) {
    return const GameAction(ActionType.pack);
  }
  // A weak Seen hand gets harder to keep paying for as the pot grows.
  if (seen && allowed.contains(ActionType.pack) && strength < 0.25 + 0.3 * pressure && roll < pressure * (0.35 + 0.4 * caution)) {
    return const GameAction(ActionType.pack);
  }

  if (strength >= 0.7 && allowed.contains(ActionType.raise) && stake < maxStake && roll < 0.15 + 0.4 * aggression) {
    final raiseTo = (stake + view.boot * 2) < maxStake ? stake + view.boot * 2 : maxStake;
    if (raiseTo > stake && canAfford(raiseTo)) return GameAction(ActionType.raise, raiseTo);
  }
  if (allowed.contains(ActionType.show) && canAfford(stake)) {
    final wantShow = strength >= 0.6 ? 0.2 + 0.5 * showEager : 0.0;
    if (roll < wantShow + 0.6 * pressure) return const GameAction(ActionType.show);
  }

  // Test the previous player privately: a middling hand early on, any playable hand once the pot is large.
  if (allowed.contains(ActionType.sideShow) && strength >= 0.2) {
    final early = (strength >= 0.3 && strength < 0.75) ? 0.12 + 0.25 * showEager : 0.0;
    if (roll < early + 0.6 * pressure) return const GameAction(ActionType.sideShow);
  }

  if (strength < 0.15 && allowed.contains(ActionType.pack) && roll < 0.15 + 0.3 * caution) {
    return const GameAction(ActionType.pack);
  }

  if (allowed.contains(ActionType.chaal) && canAfford(stake)) return const GameAction(ActionType.chaal);
  return const GameAction(ActionType.pack);
}

/// Whether a bot accepts a Side Show asked of it. Stronger hands accept more often; personality and a little
/// randomness keep the four opponents from answering identically.
bool botAcceptsSideShow({required List<Card> ownCards, required double Function() random, BotPersonality? personality}) {
  final strength = handStrength(evaluateHand(ownCards));
  final aggression = personality?.aggression ?? 0.5;
  final caution = personality?.caution ?? 0.5;
  final threshold = 0.42 - 0.15 * aggression + 0.1 * caution;
  final noise = (random() - 0.5) * 0.16;
  return strength + noise >= threshold;
}
