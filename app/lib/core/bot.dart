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

  /// The four computer opponents in practice mode.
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
  final topRank = (hand.tiebreak[0] - 2) / 12.0;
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

  if (allowed.contains(ActionType.seen) && !seen) {
    var lookChance = strength >= 0.35 ? 0.6 : 0.3;
    lookChance *= (1 - blindPref);
    if (roll < lookChance) return const GameAction(ActionType.seen);
  }

  final expensive = stake >= view.boot * 8;
  if (seen && strength < 0.2 && expensive && roll < 0.4 + 0.5 * caution && allowed.contains(ActionType.pack)) {
    return const GameAction(ActionType.pack);
  }

  if (strength >= 0.7 && allowed.contains(ActionType.raise) && stake < maxStake && roll < 0.15 + 0.4 * aggression) {
    final raiseTo = (stake + view.boot * 2) < maxStake ? stake + view.boot * 2 : maxStake;
    if (raiseTo > stake && canAfford(raiseTo)) return GameAction(ActionType.raise, raiseTo);
  }
  if (strength >= 0.6 && allowed.contains(ActionType.show) && canAfford(stake) && roll < 0.2 + 0.5 * showEager) {
    return const GameAction(ActionType.show);
  }

  if (strength < 0.15 && allowed.contains(ActionType.pack) && roll < 0.15 + 0.3 * caution) {
    return const GameAction(ActionType.pack);
  }

  if (allowed.contains(ActionType.chaal) && canAfford(stake)) return const GameAction(ActionType.chaal);
  return const GameAction(ActionType.pack);
}
