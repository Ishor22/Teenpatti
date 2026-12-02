using System;
using System.Collections;
using System.Collections.Generic;
using TeenPatti.Core;
using UnityEngine;
using UnityEngine.UI;

namespace TeenPatti.UI
{
    /// <summary>
    /// The one table screen used by every mode: red oval table, five seats (you at the bottom), cards,
    /// chips, pot, Blind/Seen badges, turn highlight and the action bar. It renders TableSnapshot only
    /// and never decides a result itself.
    /// </summary>
    public sealed class TableScreen : MonoBehaviour
    {
        // Clockwise from the bottom: you, left, top-left, top-right, right.
        private static readonly Vector2[] SlotAnchors =
        {
            new Vector2(0.50f, 0.25f),
            new Vector2(0.12f, 0.50f),
            new Vector2(0.25f, 0.80f),
            new Vector2(0.75f, 0.80f),
            new Vector2(0.88f, 0.50f),
        };

        private ITableController _controller;
        private RectTransform _root;
        private Text _pot, _stake, _turnBanner, _toast, _title;
        private readonly SeatWidget[] _seats = new SeatWidget[5];
        private readonly Dictionary<ActionType, Button> _actionButtons = new Dictionary<ActionType, Button>();
        private RectTransform _raisePanel;
        private TableSnapshot _snapshot;
        private float _toastUntil;
        private float _lastBackTap = -100f;
        private int _lastRoundShown = -1;
        private bool _dealing;
        private readonly Dictionary<string, long> _lastContributed = new Dictionary<string, long>();
        private bool _resultFlown;
        private static readonly Vector2 PotAnchor = new Vector2(0.5f, 0.57f);

        public static TableScreen Create(Transform parent, ITableController controller)
        {
            var go = new GameObject("TableScreen", typeof(RectTransform));
            go.transform.SetParent(parent, false);
            var screen = go.AddComponent<TableScreen>();
            screen.Build(controller);
            return screen;
        }

        private void Build(ITableController controller)
        {
            _controller = controller;
            _root = GetComponent<RectTransform>();
            _root.anchorMin = Vector2.zero;
            _root.anchorMax = Vector2.one;
            _root.offsetMin = _root.offsetMax = Vector2.zero;
            SoundFx.Attach(this);

            Ui.Box(_root, "Background", Ui.Background, Vector2.zero, Vector2.one);
            Ui.Box(_root, "Rim", Ui.FeltEdge, new Vector2(0.04f, 0.30f), new Vector2(0.96f, 0.74f), ProceduralArt.Ellipse(Ui.FeltEdge));
            Ui.Box(_root, "Felt", Ui.Felt, new Vector2(0.065f, 0.32f), new Vector2(0.935f, 0.72f), ProceduralArt.Ellipse(Ui.Felt));

            // Top bar.
            var top = Ui.Box(_root, "TopBar", Ui.Panel, new Vector2(0f, 0.93f), Vector2.one);
            _title = Ui.Label(top.transform, "Title", controller.Title, 34, new Vector2(0.22f, 0f), new Vector2(0.78f, 1f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            Ui.Button(top.transform, "Back", "Back", Ui.Grey, new Vector2(0.01f, 0.12f), new Vector2(0.19f, 0.88f), OnBackPressed, 30);
            Ui.Button(top.transform, "Info", "Info", Ui.Blue, new Vector2(0.80f, 0.12f), new Vector2(0.89f, 0.88f), () => Toast(Rules), 26);
            Ui.Button(top.transform, "Players", "List", Ui.Blue, new Vector2(0.90f, 0.12f), new Vector2(0.99f, 0.88f), () => Toast(PlayersSummary()), 26);

            // Centre of the felt.
            _pot = Ui.Label(_root, "Pot", "Pot 0", 46, new Vector2(0.25f, 0.52f), new Vector2(0.75f, 0.62f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            _stake = Ui.Label(_root, "Stake", controller.StatusLine, 26, new Vector2(0.10f, 0.44f), new Vector2(0.90f, 0.51f), Color.white);
            _turnBanner = Ui.Label(_root, "Turn", "", 30, new Vector2(0.15f, 0.36f), new Vector2(0.85f, 0.43f), Ui.FeltEdge, TextAnchor.MiddleCenter, FontStyle.Bold);

            for (int i = 0; i < 5; i++) _seats[i] = new SeatWidget(_root, SlotAnchors[i], i == 0);

            // Action bar. Buttons are enabled only when the rules or the server allow the action now.
            var bar = Ui.Box(_root, "ActionBar", Ui.Panel, new Vector2(0f, 0f), new Vector2(1f, 0.155f));
            var actions = new (ActionType Type, string Caption, Color Color)[]
            {
                (ActionType.Seen, "Seen", Ui.Blue),
                (ActionType.Chaal, "Blind / Chaal", Ui.Green),
                (ActionType.Raise, "Raise", Ui.Orange),
                (ActionType.Show, "Show", Ui.Gold),
                (ActionType.Pack, "Pack", Ui.Danger),
            };
            for (int i = 0; i < actions.Length; i++)
            {
                float x0 = 0.01f + i * 0.198f;
                var a = actions[i];
                _actionButtons[a.Type] = Ui.Button(bar.transform, a.Type + "Button", a.Caption, a.Color,
                    new Vector2(x0, 0.52f), new Vector2(x0 + 0.184f, 0.97f), () => OnActionPressed(a.Type), 30);
            }
            // Placeholders are labelled as such and say what is coming, rather than looking like working features.
            Ui.Button(bar.transform, "ChatSoon", "Chat (soon)", Ui.Grey, new Vector2(0.01f, 0.03f), new Vector2(0.33f, 0.47f),
                () => Toast("Chat is coming in a later update."), 26);
            Ui.Button(bar.transform, "GiftSoon", "Gift (soon)", Ui.Grey, new Vector2(0.34f, 0.03f), new Vector2(0.66f, 0.47f),
                () => Toast("Gifts are coming in a later update."), 26);
            Ui.Button(bar.transform, "TipSoon", "Tip (soon)", Ui.Grey, new Vector2(0.67f, 0.03f), new Vector2(0.99f, 0.47f),
                () => Toast("Tips are coming in a later update."), 26);

            var raise = Ui.Box(_root, "RaisePresets", Ui.Panel, new Vector2(0.08f, 0.165f), new Vector2(0.92f, 0.25f));
            _raisePanel = raise.rectTransform;
            _raisePanel.gameObject.SetActive(false);

            _toast = Ui.Label(_root, "Toast", "", 28, new Vector2(0.05f, 0.86f), new Vector2(0.95f, 0.92f), Color.white);
            _toast.gameObject.AddComponent<Outline>();
            _toast.gameObject.SetActive(false);
        }

        public const string Rules =
            "Teen Patti: three cards each. Trail > Pure sequence > Sequence > Color > Pair > High card. " +
            "Blind costs the stake; Seen costs double. Show (two players left) compares hands.";

        private string PlayersSummary()
        {
            if (_snapshot == null) return "No table yet.";
            var lines = new List<string>();
            foreach (var s in _snapshot.Seats)
            {
                string state = s.Packed ? "Packed" : (s.Seen ? "Seen" : "Blind");
                lines.Add($"{s.DisplayName}{(s.IsBot ? " (bot)" : "")}: {s.Chips} pts, {state}");
            }
            return string.Join("   ", lines);
        }

        // ---------- rendering ----------

        public void Render(TableSnapshot snap)
        {
            _snapshot = snap;
            _pot.text = $"Pot {snap.Pot}   Boot {snap.Boot}";
            _stake.text = snap.Phase == TablePhase.Playing
                ? $"Stake {snap.Stake}  (max {snap.MaxStake})   {_controller.StatusLine}"
                : _controller.StatusLine;
            _title.text = _controller.Title;

            int viewerSeat = ViewerSeatIndex(snap);
            if (snap.Phase == TablePhase.Playing && snap.RoundNumber != _lastRoundShown) _lastContributed.Clear();
            foreach (var seat in _seats) seat.Hide();
            foreach (var s in snap.Seats)
            {
                int slot = SlotOf(s.Index, viewerSeat);
                bool isTurn = snap.Phase == TablePhase.Playing && snap.TurnSeat == s.Index;
                _seats[slot].Show(s, isTurn);

                // New money in front of a player flies from their seat into the pot.
                _lastContributed.TryGetValue(s.PlayerId, out long before);
                if (s.Contributed > before) SpawnChip(SlotAnchors[slot], PotAnchor, 0.35f);
                _lastContributed[s.PlayerId] = s.Contributed;
            }
            if (snap.Phase == TablePhase.Playing && snap.RoundNumber != _lastRoundShown) _resultFlown = false;
            if (snap.Phase == TablePhase.RoundOver && snap.LastResult != null && !_resultFlown)
            {
                _resultFlown = true;
                foreach (var w in snap.LastResult.Winners)
                {
                    var target = snap.Seats.Find(x => x.Index == w.Seat);
                    if (target == null) continue;
                    SpawnChip(PotAnchor, SlotAnchors[SlotOf(w.Seat, viewerSeat)], 0.6f);
                }
            }

            bool myTurn = snap.Phase == TablePhase.Playing && viewerSeat >= 0 && snap.TurnSeat == viewerSeat;
            _turnBanner.text = myTurn ? "YOUR TURN" : "";
            if (myTurn) SoundFx.Play(Sfx.Turn);

            if (snap.Phase == TablePhase.Playing && snap.RoundNumber != _lastRoundShown)
            {
                _lastRoundShown = snap.RoundNumber;
                StartCoroutine(DealAnimation());
            }

            foreach (var kv in _actionButtons) Ui.SetInteractable(kv.Value, snap.AllowedActions.Contains(kv.Key));
            if (!snap.AllowedActions.Contains(ActionType.Raise)) _raisePanel.gameObject.SetActive(false);
        }

        private static int Mod(int a, int n) => ((a % n) + n) % n;

        /// <summary>Visual slot 0 is the viewer (bottom); the others follow clockwise.</summary>
        private static int SlotOf(int seatIndex, int viewerSeat) => viewerSeat < 0 ? seatIndex : Mod(seatIndex - viewerSeat, 5);

        /// <summary>A small gold chip that glides from one anchor point to another, then disappears.</summary>
        private void SpawnChip(Vector2 from, Vector2 to, float seconds)
        {
            var chip = Ui.Box(_root, "FlyingChip", Ui.Gold, from - new Vector2(0.02f, 0.02f), from + new Vector2(0.02f, 0.02f), ProceduralArt.Circle(Ui.Gold));
            chip.raycastTarget = false;
            StartCoroutine(MoveChip(chip.rectTransform, from, to, seconds));
        }

        private IEnumerator MoveChip(RectTransform rect, Vector2 from, Vector2 to, float seconds)
        {
            float t = 0f;
            while (t < 1f && rect != null)
            {
                t += Time.unscaledDeltaTime / seconds;
                float e = Mathf.SmoothStep(0f, 1f, Mathf.Min(1f, t));
                Vector2 p = Vector2.Lerp(from, to, e);
                rect.anchorMin = p - new Vector2(0.02f, 0.02f);
                rect.anchorMax = p + new Vector2(0.02f, 0.02f);
                yield return null;
            }
            if (rect != null) Destroy(rect.gameObject);
        }

        /// <summary>Your seat index, or -1 when you are only watching.</summary>
        private static int ViewerSeatIndex(TableSnapshot snap)
        {
            var me = snap.SeatOf(snap.ViewerId);
            return me == null ? -1 : me.Index;
        }

        /// <summary>Cards pop into each seat in turn, one card at a time, with a short deal sound.</summary>
        private IEnumerator DealAnimation()
        {
            if (_dealing) yield break;
            _dealing = true;
            for (int card = 0; card < 3; card++)
            {
                foreach (var seat in _seats)
                {
                    if (!seat.Active) continue;
                    seat.PopCard(card);
                    SoundFx.Play(Sfx.Deal);
                    yield return new WaitForSeconds(0.08f);
                }
            }
            _dealing = false;
        }

        public void Toast(string message)
        {
            _toast.text = message;
            _toast.gameObject.SetActive(true);
            _toastUntil = Time.unscaledTime + 3.2f;
        }

        private void Update()
        {
            if (_toast != null && _toast.gameObject.activeSelf && Time.unscaledTime > _toastUntil)
                _toast.gameObject.SetActive(false);
        }

        // ---------- input ----------

        private void OnActionPressed(ActionType type)
        {
            if (type == ActionType.Raise)
            {
                ToggleRaisePresets();
                return;
            }
            Send(type, 0);
        }

        private void ToggleRaisePresets()
        {
            if (_snapshot == null) return;
            bool show = !_raisePanel.gameObject.activeSelf;
            _raisePanel.gameObject.SetActive(show);
            if (!show) return;
            Ui.Clear(_raisePanel);
            long stake = _snapshot.Stake;
            var presets = new List<long>();
            foreach (long candidate in new[] { stake + _snapshot.Boot, stake * 2, _snapshot.MaxStake })
                if (candidate > stake && candidate <= _snapshot.MaxStake && !presets.Contains(candidate)) presets.Add(candidate);
            for (int i = 0; i < presets.Count; i++)
            {
                long amount = presets[i];
                float width = 1f / presets.Count;
                Ui.Button(_raisePanel, "Raise" + amount, $"Raise to {amount}", Ui.Orange,
                    new Vector2(i * width + 0.01f, 0.1f), new Vector2((i + 1) * width - 0.01f, 0.9f),
                    () => { _raisePanel.gameObject.SetActive(false); Send(ActionType.Raise, amount); }, 28);
            }
        }

        private void Send(ActionType type, long amount)
        {
            if (_controller == null) return;
            if (_controller.TryAct(type, amount, out string reason)) SoundFx.Play(type == ActionType.Pack ? Sfx.Pack : Sfx.Chip);
            else Toast(reason);
        }

        private void OnBackPressed()
        {
            // Leaving counts as a pack mid-round, so the first tap asks and the second confirms within 3 s.
            if (Time.unscaledTime - _lastBackTap < 3f)
            {
                _controller.Leave();
                return;
            }
            _lastBackTap = Time.unscaledTime;
            Toast("Tap Back again to leave the table.");
        }

        public void Close()
        {
            Destroy(gameObject);
        }

        // ---------- one seat ----------

        private sealed class SeatWidget
        {
            private readonly RectTransform _root;
            private readonly Image _glow, _avatar;
            private readonly Text _initials, _name, _chips, _badge;
            private readonly Image[] _cards = new Image[3];
            private readonly Text[] _faces = new Text[3];
            private readonly RectTransform[] _cardRects = new RectTransform[3];

            public bool Active { get; private set; }

            public SeatWidget(Transform parent, Vector2 anchor, bool isYou)
            {
                float w = isYou ? 0.34f : 0.22f;
                float h = isYou ? 0.16f : 0.12f;
                _root = Ui.Rect(parent, isYou ? "Seat_You" : "Seat", anchor - new Vector2(w / 2, h / 2), anchor + new Vector2(w / 2, h / 2));
                _glow = Ui.Box(_root, "TurnGlow", Ui.FeltEdge, new Vector2(-0.06f, -0.12f), new Vector2(1.06f, 1.12f), ProceduralArt.RoundedRect(Ui.FeltEdge));
                _glow.gameObject.SetActive(false);

                // Top row: avatar (initials on a generated colour) and name/chips.
                _avatar = Ui.Box(_root, "Avatar", Color.gray, new Vector2(0.00f, 0.52f), new Vector2(0.24f, 1.00f), ProceduralArt.Circle(Color.gray));
                _initials = Ui.Label(_avatar.transform, "Initials", "", isYou ? 30 : 22, Vector2.zero, Vector2.one, Color.white, TextAnchor.MiddleCenter, FontStyle.Bold);
                _name = Ui.Label(_root, "Name", "", isYou ? 26 : 19, new Vector2(0.26f, 0.74f), new Vector2(1f, 1f), Color.white, TextAnchor.MiddleLeft, FontStyle.Bold);
                _chips = Ui.Label(_root, "Chips", "", isYou ? 24 : 17, new Vector2(0.26f, 0.52f), new Vector2(1f, 0.74f), Ui.Gold, TextAnchor.MiddleLeft);

                // Bottom row: three cards, with the Blind/Seen/Packed badge below the name when there is room.
                for (int i = 0; i < 3; i++)
                {
                    float x = i * 0.335f;
                    _cards[i] = Ui.Box(_root, "Card" + i, Color.white, new Vector2(x, 0.02f), new Vector2(x + 0.31f, 0.50f), ProceduralArt.CardFace(Color.white));
                    _faces[i] = Ui.Label(_cards[i].transform, "Face", "", isYou ? 30 : 20, Vector2.zero, Vector2.one, Color.black, TextAnchor.MiddleCenter, FontStyle.Bold);
                    _cardRects[i] = _cards[i].rectTransform;
                    _cards[i].gameObject.SetActive(false);
                }
                _badge = Ui.Label(_root, "Badge", "", isYou ? 22 : 16, new Vector2(0.0f, 0.00f), new Vector2(1f, 0.02f), Ui.FeltEdge, TextAnchor.MiddleCenter, FontStyle.Bold);
                _root.gameObject.SetActive(false);
            }

            public void Hide()
            {
                Active = false;
                _root.gameObject.SetActive(false);
            }

            public void Show(SnapshotSeat s, bool isTurn)
            {
                Active = true;
                _root.gameObject.SetActive(true);
                _glow.gameObject.SetActive(isTurn);
                _avatar.color = AvatarColor(s.PlayerId);
                _initials.text = Initials(s.DisplayName);
                _name.text = (s.IsBot ? "[Bot] " : "") + s.DisplayName;
                _chips.text = s.Contributed > 0 ? $"{s.Chips} pts  bet {s.Contributed}" : $"{s.Chips} pts";
                _badge.text = s.Packed ? "PACKED" : (s.Seen ? "SEEN" : "BLIND");
                _badge.color = s.Packed ? Ui.Danger : (s.Seen ? Ui.Green : Ui.FeltEdge);

                for (int i = 0; i < 3; i++)
                {
                    bool face = s.Cards != null && i < s.Cards.Count;
                    bool back = !face && i < s.CardCount;
                    _cards[i].gameObject.SetActive(face || back);
                    if (face)
                    {
                        _cards[i].color = Color.white;
                        _faces[i].text = CardLabel(s.Cards[i]);
                        _faces[i].color = IsRed(s.Cards[i]) ? new Color(0.75f, 0.05f, 0.1f) : Color.black;
                    }
                    else
                    {
                        _cards[i].color = new Color(0.2f, 0.25f, 0.6f);
                        _faces[i].text = "";
                    }
                    _cardRects[i].localScale = Vector3.one;
                }
            }

            /// <summary>Scales one card up from nothing, so the deal reads as cards arriving.</summary>
            public void PopCard(int index)
            {
                if (index < 0 || index >= _cardRects.Length || !_cards[index].gameObject.activeSelf) return;
                _cardRects[index].localScale = new Vector3(0.2f, 0.2f, 1f);
                var pop = _cardRects[index].GetComponent<PopIn>() ?? _cardRects[index].gameObject.AddComponent<PopIn>();
                pop.Restart();
            }

            private static string Initials(string name)
            {
                if (string.IsNullOrWhiteSpace(name)) return "?";
                var parts = name.Trim().Split(' ');
                return parts.Length > 1
                    ? (parts[0].Substring(0, 1) + parts[1].Substring(0, 1)).ToUpperInvariant()
                    : name.Substring(0, Math.Min(2, name.Length)).ToUpperInvariant();
            }

            private static Color AvatarColor(string id)
            {
                int h = 0;
                foreach (char c in id ?? "") h = unchecked(h * 31 + c);
                return Color.HSVToRGB(((h & 0x7fffffff) % 360) / 360f, 0.55f, 0.75f);
            }

            private static string CardLabel(Card c)
            {
                string rank = c.Rank switch { 11 => "J", 12 => "Q", 13 => "K", 14 => "A", _ => c.Rank.ToString() };
                string suit = c.Suit switch { 0 => "S", 1 => "H", 2 => "D", _ => "C" };
                return rank + "\n" + suit;
            }

            private static bool IsRed(Card c) => c.Suit == 1 || c.Suit == 2;
        }
    }

    /// <summary>Eases a card's scale back to 1 over a short time.</summary>
    public sealed class PopIn : MonoBehaviour
    {
        private float _t = 1f;

        public void Restart() => _t = 0f;

        private void Update()
        {
            if (_t >= 1f) return;
            _t = Mathf.Min(1f, _t + Time.unscaledDeltaTime / 0.18f);
            float s = Mathf.SmoothStep(0.2f, 1f, _t);
            transform.localScale = new Vector3(s, s, 1f);
        }
    }
}
