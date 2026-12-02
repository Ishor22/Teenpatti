using System;
using System.Collections.Generic;
using System.Security.Cryptography;

namespace TeenPatti.Core
{
    /// <summary>A playing card. Ranks 2..14 (11=J, 12=Q, 13=K, 14=A). Suits 0=S 1=H 2=D 3=C.</summary>
    public readonly struct Card : IEquatable<Card>
    {
        public readonly int Rank;
        public readonly int Suit;

        public Card(int rank, int suit)
        {
            Rank = rank;
            Suit = suit;
        }

        public bool Equals(Card other) => Rank == other.Rank && Suit == other.Suit;
        public override bool Equals(object obj) => obj is Card c && Equals(c);
        public override int GetHashCode() => Rank * 4 + Suit;
        public override string ToString()
        {
            string[] suits = { "S", "H", "D", "C" };
            string rank = Rank switch { 11 => "J", 12 => "Q", 13 => "K", 14 => "A", _ => Rank.ToString() };
            return rank + suits[Suit];
        }
    }

    /// <summary>Random source. Game dealing uses a cryptographic source; tests inject a seeded one.</summary>
    public interface IRandom
    {
        /// <summary>Returns an integer in [0, maxExclusive).</summary>
        int NextInt(int maxExclusive);
    }

    public sealed class CryptoRandom : IRandom
    {
        public int NextInt(int maxExclusive) => RandomNumberGenerator.GetInt32(maxExclusive);
    }

    public sealed class SeededRandom : IRandom
    {
        private readonly Random _random;
        public SeededRandom(int seed) { _random = new Random(seed); }
        public int NextInt(int maxExclusive) => _random.Next(maxExclusive);
    }

    public static class Deck
    {
        public static List<Card> CreateStandard()
        {
            var deck = new List<Card>(52);
            for (int suit = 0; suit < 4; suit++)
                for (int rank = 2; rank <= 14; rank++)
                    deck.Add(new Card(rank, suit));
            return deck;
        }

        /// <summary>Fisher-Yates shuffle using the supplied random source.</summary>
        public static List<T> Shuffle<T>(IReadOnlyList<T> items, IRandom random)
        {
            var copy = new List<T>(items);
            for (int i = copy.Count - 1; i > 0; i--)
            {
                int j = random.NextInt(i + 1);
                (copy[i], copy[j]) = (copy[j], copy[i]);
            }
            return copy;
        }
    }
}
