using System;

namespace TeenPatti.Core
{
    /// <summary>
    /// Four computer opponents with different temperaments. Values are 0..1 and are used by BotStrategy
    /// as tendencies, not fixed rules, so no two bots play the same way.
    /// </summary>
    public sealed class BotPersonality
    {
        public string Name { get; }
        /// <summary>How readily the bot raises a strong hand.</summary>
        public double Aggression { get; }
        /// <summary>How readily the bot folds a weak hand when the stake is high.</summary>
        public double Caution { get; }
        /// <summary>How often the bot plays Blind (not looking at its cards) when it can.</summary>
        public double BlindPreference { get; }
        /// <summary>How readily the bot asks for a Show when only two players remain.</summary>
        public double ShowEagerness { get; }

        public BotPersonality(string name, double aggression, double caution, double blindPreference, double showEagerness)
        {
            Name = name;
            Aggression = Clamp01(aggression);
            Caution = Clamp01(caution);
            BlindPreference = Clamp01(blindPreference);
            ShowEagerness = Clamp01(showEagerness);
        }

        private static double Clamp01(double v) => v < 0 ? 0 : v > 1 ? 1 : v;

        /// <summary>The four seats in practice mode.</summary>
        public static BotPersonality[] PracticeOpponents() => new[]
        {
            new BotPersonality("Asha", aggression: 0.80, caution: 0.20, blindPreference: 0.60, showEagerness: 0.70), // bold, plays blind often
            new BotPersonality("Ravi", aggression: 0.35, caution: 0.80, blindPreference: 0.10, showEagerness: 0.20), // careful, looks at cards
            new BotPersonality("Meera", aggression: 0.55, caution: 0.45, blindPreference: 0.35, showEagerness: 0.50), // balanced
            new BotPersonality("Dev", aggression: 0.65, caution: 0.55, blindPreference: 0.20, showEagerness: 0.90),  // shows early
        };
    }
}
