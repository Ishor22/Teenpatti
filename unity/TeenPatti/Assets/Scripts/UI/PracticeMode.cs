using System.Collections.Generic;
using TeenPatti.Core;
using UnityEngine;

namespace TeenPatti.UI
{
    /// <summary>
    /// Offline practice against four computer opponents with their own personalities. The human's chips
    /// come from PracticeChips and are saved when a match ends or the player leaves. Practice chips have
    /// no monetary value and are stored only on this device.
    /// </summary>
    public sealed class PracticeMode : MonoBehaviour, ITableController
    {
        private const string YouId = "you";
        private const float StartDelaySeconds = 1.6f;
        private const float BotThinkSeconds = 1.1f;
        private const float ResultSeconds = 5.0f;

        private enum Stage { Dealing, Playing, Result, Finished }

        private PracticeChips _chips;
        private BotPersonality[] _opponents;
        private Table _table;
        private TableScreen _screen;
        private ResultPanel _result;
        private IRandom _random;
        private System.Random _botRandom;
        private Stage _stage;
        private float _nextAt = -1f;
        private int _renderedVersion = -1;
        private int _seq;
        private bool _closing;

        public string Title => "Practice";

        public string StatusLine
        {
            get
            {
                if (_table == null) return "";
                var you = _table.SeatOf(YouId);
                string chips = you != null ? $"Your chips: {you.Chips}" : "";
                string state = _table.Phase switch
                {
                    TablePhase.Playing => _table.TurnSeat >= 0 && _table.Seats[_table.TurnSeat]?.PlayerId == YouId ? "Your turn" : "Opponents are playing",
                    TablePhase.Waiting => "Dealing soon",
                    _ => "",
                };
                return string.IsNullOrEmpty(state) ? chips : chips + "   " + state;
            }
        }

        public static PracticeMode Open(TeenPattiApp app)
        {
            var mode = app.OpenOverlay<PracticeMode>("PracticeTable");
            mode.Init();
            return mode;
        }

        private void Init()
        {
            _chips = new PracticeChips(new PlayerPrefsStore());
            _opponents = BotPersonality.PracticeOpponents();
            _random = new CryptoRandom();
            _botRandom = new System.Random();
            _screen = TableScreen.Create(transform, this);
            _result = ResultPanel.Create(transform);
            StartMatch();
        }

        /// <summary>Begins a fresh practice match with the saved chips. Offers a reset when the player has no chips left.</summary>
        private void StartMatch()
        {
            if (_chips.Balance < GameConfig.Boot)
            {
                _result.ShowMatchOver("Out of practice chips", _chips.Balance, ResetAndPlay, ReturnHome);
                _stage = Stage.Finished;
                return;
            }
            _table = new Table(new TableConfig { Boot = GameConfig.Boot, MaxStake = GameConfig.MaxStake }, _random);
            _table.AddPlayer(YouId, "You", _chips.Balance);
            for (int i = 0; i < _opponents.Length; i++)
                _table.AddPlayer("bot" + i, _opponents[i].Name, PracticeChips.StartingBalance, isBot: true);
            _result.Hide();
            _stage = Stage.Dealing;
            _nextAt = Time.unscaledTime + StartDelaySeconds;
            Render();
        }

        private void ResetAndPlay()
        {
            _chips.Reset();
            StartMatch();
        }

        private void Update()
        {
            if (_table == null || _closing) return;
            switch (_stage)
            {
                case Stage.Dealing:
                    if (Time.unscaledTime >= _nextAt)
                    {
                        _table.StartRound();
                        _stage = Stage.Playing;
                        Render();
                    }
                    break;
                case Stage.Playing:
                    if (_table.Phase == TablePhase.RoundOver) { EnterResult(); break; }
                    if (_table.TurnSeat >= 0 && _table.Seats[_table.TurnSeat] is Seat seat && seat.IsBot)
                    {
                        if (_nextAt < 0f) _nextAt = Time.unscaledTime + BotThinkSeconds * (0.6f + (float)_botRandom.NextDouble() * 0.8f);
                        if (Time.unscaledTime >= _nextAt) { _nextAt = -1f; PlayBot(seat); }
                    }
                    break;
                case Stage.Result:
                    if (Time.unscaledTime >= _nextAt) ContinueAfterResult();
                    break;
            }
            if (_table.Version != _renderedVersion) Render();
        }

        private void PlayBot(Seat seat)
        {
            var personality = _opponents[int.Parse(seat.PlayerId.Substring(3))];
            var view = _table.ViewFor(seat.PlayerId);
            var action = BotStrategy.Choose(seat.Cards, seat.Seen, seat.Chips, view, () => _botRandom.NextDouble(), personality);
            var result = _table.ApplyAction(seat.PlayerId, action, $"bot{_seq++}-{_table.Version}", _table.Version);
            if (!result.Ok) _table.ApplyAction(seat.PlayerId, new GameAction(ActionType.Pack), $"fallback{_seq++}", _table.Version);
            Render();
        }

        /// <summary>Round finished: show the Game Result overlay, then continue (or finish the match).</summary>
        private void EnterResult()
        {
            _stage = Stage.Result;
            _nextAt = Time.unscaledTime + ResultSeconds;
            var last = _table.LastResult;
            var youWinner = last.Winners.Find(w => w.PlayerId == YouId);
            var you = _table.SeatOf(YouId);
            long net = (youWinner != null ? youWinner.Share : 0) - (you != null ? you.Contributed : 0);

            var winnerSeat = last.Winners.Count > 0 ? _table.Seats[last.Winners[0].Seat] : null;
            string winnerName = winnerSeat != null ? winnerSeat.DisplayName : "";
            var revealed = last.Revealed.Find(r => r.PlayerId == (winnerSeat != null ? winnerSeat.PlayerId : ""));
            string cards = revealed != null ? ResultPanel.FormatCards(revealed.Cards) : "";
            string category = revealed != null ? ResultPanel.DescribeHand(revealed.Cards) : "";

            long balanceNow = you != null ? you.Chips : 0;
            _result.ShowRound(winnerName, cards, category, net, balanceNow, youWinner != null,
                "Next round", ContinueNow, ReturnHome);
            if (youWinner != null)
            {
                AppSettings.Vibrate();
                SoundFx.Play(Sfx.Win);
            }
            Render();
        }

        private void ContinueNow()
        {
            if (_stage == Stage.Result) ContinueAfterResult();
        }

        private void ContinueAfterResult()
        {
            _result.Hide();
            _table.NextRound();
            if (_table.Phase == TablePhase.MatchOver || _table.FinalChips(YouId) < GameConfig.Boot)
            {
                FinishMatch();
                return;
            }
            _stage = Stage.Dealing;
            _nextAt = Time.unscaledTime + StartDelaySeconds;
            Render();
        }

        /// <summary>Saves the chips and offers Play again, or a reset if the player is out.</summary>
        private void FinishMatch()
        {
            _stage = Stage.Finished;
            long finalChips = _table.FinalChips(YouId);
            _chips.SetBalance(finalChips);
            if (finalChips < GameConfig.Boot)
                _result.ShowMatchOver("Out of practice chips", finalChips, ResetAndPlay, ReturnHome);
            else
                _result.ShowMatchOver("Practice finished", finalChips, StartMatch, ReturnHome);
            Render();
        }

        public bool TryAct(ActionType type, long amount, out string reason)
        {
            reason = null;
            if (_table == null || _stage != Stage.Playing) { reason = "Wait for the next round."; return false; }
            var you = _table.SeatOf(YouId);
            if (you == null || _table.TurnSeat != you.Index) { reason = "Wait for your turn."; return false; }
            if (type == ActionType.Raise && !_chips.CanAfford(amount)) { reason = "Not enough chips for that raise."; return false; }
            var view = _table.ViewFor(YouId);
            if (!view.AllowedActions.Contains(type)) { reason = "That move is not allowed right now."; return false; }
            var result = _table.ApplyAction(YouId, new GameAction(type, amount), System.Guid.NewGuid().ToString("N"), _table.Version);
            if (!result.Ok) { reason = "Not allowed: " + result.Error; return false; }
            Render();
            return true;
        }

        private void Render()
        {
            if (_screen == null || _table == null) return;
            _renderedVersion = _table.Version;
            var snap = TableSnapshotBuilder.From(_table.ViewFor(YouId), YouId);
            _screen.Render(snap);
        }

        /// <summary>
        /// Leaving saves the chips you hold right now. Chips already in this round's pot are forfeited, the same
        /// as packing. Once a match has been saved it is not saved again.
        /// </summary>
        public void Leave()
        {
            if (_closing) return;
            _closing = true;
            SaveChips();
            TeenPattiApp.Instance.ShowMenu();
        }

        private void ReturnHome() => Leave();

        private void SaveChips()
        {
            if (_table == null || _stage == Stage.Finished) return;
            var you = _table.SeatOf(YouId);
            _chips.SetBalance(you != null ? you.Chips : _table.FinalChips(YouId));
        }
    }
}
