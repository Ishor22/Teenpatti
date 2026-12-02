using System;

namespace TeenPatti.Core
{
    /// <summary>Storage for a single integer. The game supplies PlayerPrefs; tests supply memory.</summary>
    public interface IKeyValueStore
    {
        bool TryGetLong(string key, out long value);
        void SetLong(string key, long value);
    }

    public sealed class MemoryKeyValueStore : IKeyValueStore
    {
        private readonly System.Collections.Generic.Dictionary<string, long> _values = new System.Collections.Generic.Dictionary<string, long>();
        public bool TryGetLong(string key, out long value) => _values.TryGetValue(key, out value);
        public void SetLong(string key, long value) => _values[key] = value;
    }

    /// <summary>
    /// Virtual practice chips for v1.0. These are game points with no monetary value. They are not an online
    /// wallet, are never sent anywhere, and cannot go below zero.
    /// </summary>
    public sealed class PracticeChips
    {
        public const string BalanceKey = "practice.chips";
        public const long StartingBalance = 5000;

        private readonly IKeyValueStore _store;
        public long Balance { get; private set; }

        public PracticeChips(IKeyValueStore store)
        {
            _store = store ?? throw new ArgumentNullException(nameof(store));
            Balance = _store.TryGetLong(BalanceKey, out long saved) && saved >= 0 ? saved : StartingBalance;
        }

        /// <summary>Sets the balance after a finished practice match. The table already settled every chip.</summary>
        public void SetBalance(long newBalance)
        {
            if (newBalance < 0) throw new ArgumentOutOfRangeException(nameof(newBalance), "practice chips cannot be negative");
            Balance = newBalance;
            _store.SetLong(BalanceKey, Balance);
        }

        /// <summary>Starts again with the default amount. Used by the Settings reset and when the player runs out.</summary>
        public void Reset() => SetBalance(StartingBalance);

        /// <summary>True when the player can cover a stake without going below zero.</summary>
        public bool CanAfford(long amount) => amount >= 0 && amount <= Balance;
    }
}
