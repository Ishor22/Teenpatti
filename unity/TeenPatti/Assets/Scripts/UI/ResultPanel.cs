using System;
using System.Collections.Generic;
using TeenPatti.Core;
using UnityEngine;
using UnityEngine.UI;

namespace TeenPatti.UI
{
    /// <summary>The Game Result overlay: winner, winning cards, hand category, amount won, balance and buttons.</summary>
    public sealed class ResultPanel : MonoBehaviour
    {
        private Text _title, _winner, _cards, _amount, _balance, _detail;
        private Button _primary, _secondary;
        private Text _primaryCaption, _secondaryCaption;
        private Action _onPrimary, _onSecondary;

        public static ResultPanel Create(Transform parent)
        {
            var go = new GameObject("ResultPanel", typeof(RectTransform));
            go.transform.SetParent(parent, false);
            var rt = go.GetComponent<RectTransform>();
            rt.anchorMin = Vector2.zero; rt.anchorMax = Vector2.one; rt.offsetMin = rt.offsetMax = Vector2.zero;
            var panel = go.AddComponent<ResultPanel>();
            panel.Build(go.transform);
            panel.gameObject.SetActive(false);
            return panel;
        }

        private void Build(Transform root)
        {
            Ui.Box(root, "Dim", new Color(0, 0, 0, 0.6f), Vector2.zero, Vector2.one).raycastTarget = true;
            Ui.Box(root, "Card", Ui.Panel, new Vector2(0.06f, 0.24f), new Vector2(0.94f, 0.78f));
            _title = Ui.Label(root, "Title", "Round result", 44, new Vector2(0.08f, 0.70f), new Vector2(0.92f, 0.76f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            _winner = Ui.Label(root, "Winner", "", 34, new Vector2(0.08f, 0.62f), new Vector2(0.92f, 0.70f), Color.white, TextAnchor.MiddleCenter, FontStyle.Bold);
            _cards = Ui.Label(root, "WinningCards", "", 30, new Vector2(0.08f, 0.50f), new Vector2(0.92f, 0.62f), Ui.FeltEdge, TextAnchor.MiddleCenter, FontStyle.Bold);
            _detail = Ui.Label(root, "Hand", "", 28, new Vector2(0.08f, 0.43f), new Vector2(0.92f, 0.50f), Color.white, TextAnchor.MiddleCenter);
            _amount = Ui.Label(root, "Amount", "", 40, new Vector2(0.08f, 0.35f), new Vector2(0.92f, 0.43f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            _balance = Ui.Label(root, "Balance", "", 28, new Vector2(0.08f, 0.29f), new Vector2(0.92f, 0.35f), Color.white, TextAnchor.MiddleCenter);
            _primary = Ui.Button(root, "Primary", "Next round", Ui.Green, new Vector2(0.12f, 0.16f), new Vector2(0.88f, 0.27f), () => _onPrimary?.Invoke(), 34);
            _primaryCaption = _primary.GetComponentInChildren<Text>();
            _secondary = Ui.Button(root, "Secondary", "Home", Ui.Grey, new Vector2(0.12f, 0.04f), new Vector2(0.88f, 0.14f), () => _onSecondary?.Invoke(), 30);
            _secondaryCaption = _secondary.GetComponentInChildren<Text>();
        }

        /// <summary>Shows a finished round. winnerName/cards/category may be empty when everyone else packed.</summary>
        public void ShowRound(string winnerName, string cardsText, string categoryText, long net, long balance, bool youWon,
            string primaryCaption, Action onPrimary, Action onSecondary)
        {
            _title.text = youWon ? "You won the pot!" : "Round over";
            _winner.text = "Winner: " + (string.IsNullOrEmpty(winnerName) ? "-" : winnerName);
            _cards.text = string.IsNullOrEmpty(cardsText) ? "Everyone else packed" : cardsText;
            _detail.text = string.IsNullOrEmpty(categoryText) ? "" : "Hand: " + categoryText;
            _amount.text = net >= 0 ? $"+{net} chips" : $"{net} chips";
            _balance.text = $"Your chips: {balance}";
            SetButtons(primaryCaption, onPrimary, "Home", onSecondary);
            gameObject.SetActive(true);
        }

        /// <summary>Shows the end of a practice match, with Play again and Home.</summary>
        public void ShowMatchOver(string headline, long balance, Action onPlayAgain, Action onHome)
        {
            _title.text = headline;
            _winner.text = "Practice match finished";
            _cards.text = "";
            _detail.text = "Practice chips are for practice only and have no value.";
            _amount.text = "";
            _balance.text = $"Your chips: {balance}";
            SetButtons("Play again", onPlayAgain, "Home", onHome);
            gameObject.SetActive(true);
        }

        public void Hide() => gameObject.SetActive(false);

        private void SetButtons(string primary, Action onPrimary, string secondary, Action onSecondary)
        {
            _primaryCaption.text = primary;
            _secondaryCaption.text = secondary;
            _onPrimary = onPrimary;
            _onSecondary = onSecondary;
        }

        /// <summary>Short text for a hand, e.g. "Pair of Kings with Ace" or "Trail of Sevens".</summary>
        public static string DescribeHand(IReadOnlyList<Card> cards)
        {
            if (cards == null || cards.Count != 3) return "";
            var hand = HandEvaluator.Evaluate(cards);
            string Name(int r) => r switch { 14 => "Aces", 13 => "Kings", 12 => "Queens", 11 => "Jacks", _ => r + "s" };
            string Single(int r) => r switch { 14 => "Ace", 13 => "King", 12 => "Queen", 11 => "Jack", _ => r.ToString() };
            switch (hand.Category)
            {
                case HandCategory.Trail: return "Trail of " + Name(hand.Tiebreak[0]);
                case HandCategory.PureSequence: return "Pure sequence, high " + Single(hand.Tiebreak[0]);
                case HandCategory.Sequence: return "Sequence, high " + Single(hand.Tiebreak[0]);
                case HandCategory.Color: return "Colour, high " + Single(hand.Tiebreak[0]);
                case HandCategory.Pair: return "Pair of " + Name(hand.Tiebreak[0]);
                default: return "High card " + Single(hand.Tiebreak[0]);
            }
        }

        public static string FormatCards(IReadOnlyList<Card> cards)
        {
            if (cards == null) return "";
            var parts = new List<string>();
            foreach (var c in cards) parts.Add(c.ToString());
            return string.Join("  ", parts);
        }
    }
}
