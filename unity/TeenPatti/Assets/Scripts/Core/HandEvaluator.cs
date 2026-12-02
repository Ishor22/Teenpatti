using System;
using System.Collections.Generic;

namespace TeenPatti.Core
{
    public enum HandCategory
    {
        HighCard = 1,
        Pair = 2,
        Color = 3,
        Sequence = 4,
        PureSequence = 5,
        Trail = 6,
    }

    public readonly struct HandValue
    {
        public readonly HandCategory Category;
        /// <summary>Ordered tie-break values, most significant first.</summary>
        public readonly int[] Tiebreak;

        public HandValue(HandCategory category, int[] tiebreak)
        {
            Category = category;
            Tiebreak = tiebreak;
        }

        public override string ToString() => Category.ToString();
    }

    /// <summary>Teen Patti hand evaluation. Must match backend/src/rules/evaluate.ts exactly.</summary>
    public static class HandEvaluator
    {
        public static HandValue Evaluate(IReadOnlyList<Card> cards)
        {
            if (cards == null || cards.Count != 3)
                throw new ArgumentException("A Teen Patti hand must have exactly 3 cards.");
            if (cards[0].Equals(cards[1]) || cards[1].Equals(cards[2]) || cards[0].Equals(cards[2]))
                throw new ArgumentException("A hand cannot contain duplicate cards.");

            int[] ranks = { cards[0].Rank, cards[1].Rank, cards[2].Rank };
            Array.Sort(ranks);
            Array.Reverse(ranks); // descending
            bool sameSuit = cards[0].Suit == cards[1].Suit && cards[1].Suit == cards[2].Suit;
            int sequenceHigh = StraightHighCard(ranks);
            bool isTrail = ranks[0] == ranks[1] && ranks[1] == ranks[2];

            if (isTrail) return new HandValue(HandCategory.Trail, new[] { ranks[0] });
            if (sequenceHigh > 0 && sameSuit) return new HandValue(HandCategory.PureSequence, new[] { sequenceHigh });
            if (sequenceHigh > 0) return new HandValue(HandCategory.Sequence, new[] { sequenceHigh });
            if (sameSuit) return new HandValue(HandCategory.Color, ranks);
            if (ranks[0] == ranks[1]) return new HandValue(HandCategory.Pair, new[] { ranks[0], ranks[2] });
            if (ranks[1] == ranks[2]) return new HandValue(HandCategory.Pair, new[] { ranks[1], ranks[0] });
            return new HandValue(HandCategory.HighCard, ranks);
        }

        /// <summary>
        /// Returns the top card of a straight (0 when not a straight). Ace is high (Q-K-A) or low (A-2-3, top card 3).
        /// K-A-2 does not wrap around.
        /// </summary>
        private static int StraightHighCard(int[] descRanks)
        {
            int a = descRanks[0], b = descRanks[1], c = descRanks[2];
            if (a == b || b == c) return 0;
            if (a == 14 && b == 3 && c == 2) return 3;
            if (a - b == 1 && b - c == 1) return a;
            return 0;
        }

        /// <summary>Returns &gt;0 if a beats b, &lt;0 if b beats a, 0 for an exact tie.</summary>
        public static int Compare(HandValue a, HandValue b)
        {
            if (a.Category != b.Category) return (int)a.Category - (int)b.Category;
            int len = Math.Max(a.Tiebreak.Length, b.Tiebreak.Length);
            for (int i = 0; i < len; i++)
            {
                int av = i < a.Tiebreak.Length ? a.Tiebreak[i] : 0;
                int bv = i < b.Tiebreak.Length ? b.Tiebreak[i] : 0;
                if (av != bv) return av - bv;
            }
            return 0;
        }
    }
}
