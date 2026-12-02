using System;
using System.Collections.Generic;

namespace TeenPatti.Core
{
    /// <summary>
    /// Bot decisions. Inputs are the bot's OWN cards and the public table view only. Hidden cards of
    /// other players are never passed in. Mirrors backend/src/bot/strategy.ts.
    /// </summary>
    public static class BotStrategy
    {
        /// <summary>Hand strength in [0, 1]. Category dominates; the top rank breaks ties.</summary>
        public static double Strength(HandValue hand)
        {
            double categoryScore = ((int)hand.Category - 1) / 5.0;
            double topRank = (hand.Tiebreak[0] - 2) / 12.0;
            return Math.Min(1.0, categoryScore * 0.8 + topRank * 0.2);
        }

        public static GameAction Choose(IReadOnlyList<Card> ownCards, bool seen, long chips, TableView view, Func<double> random)
        {
            var hand = HandEvaluator.Evaluate(ownCards);
            double strength = Strength(hand);
            long stake = view.Stake;
            long maxStake = view.MaxStake;
            var allowed = new HashSet<ActionType>(view.AllowedActions);
            Func<long, long> costOf = amount => seen ? amount * 2 : amount;
            Func<long, bool> canAfford = amount => chips >= costOf(amount);
            double roll = random();

            if (allowed.Contains(ActionType.Seen) && !seen && strength >= 0.35 && roll < 0.6)
                return new GameAction(ActionType.Seen);

            bool expensive = stake >= view.Boot * 8;
            if (seen && strength < 0.2 && expensive && roll < 0.7 && allowed.Contains(ActionType.Pack))
                return new GameAction(ActionType.Pack);

            if (strength >= 0.7 && allowed.Contains(ActionType.Raise) && stake < maxStake && roll < 0.35)
            {
                long raiseTo = Math.Min(maxStake, stake + view.Boot * 2);
                if (raiseTo > stake && canAfford(raiseTo)) return new GameAction(ActionType.Raise, raiseTo);
            }
            if (strength >= 0.6 && allowed.Contains(ActionType.Show) && canAfford(stake) && roll < 0.4)
                return new GameAction(ActionType.Show);

            if (strength < 0.15 && allowed.Contains(ActionType.Pack) && roll < 0.25)
                return new GameAction(ActionType.Pack);

            if (allowed.Contains(ActionType.Chaal) && canAfford(stake)) return new GameAction(ActionType.Chaal);
            return new GameAction(ActionType.Pack);
        }
    }
}
