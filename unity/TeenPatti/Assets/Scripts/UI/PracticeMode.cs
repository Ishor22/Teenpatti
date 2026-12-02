using System.Collections.Generic;
using TeenPatti.Core;
using UnityEngine;

namespace TeenPatti.UI
{
    /// <summary>
    /// Practice against bots, fully offline. Uses practice chips that reset each session. They are never
    /// written to the main account and never sent to the server.
    /// </summary>
    public sealed class PracticeMode : MonoBehaviour, ITableController
    {
        private const string YouId = "you";
        private const int BotCount = 4;
        private const float BotThinkSeconds = 1.2f;
        private const float RoundPauseSeconds = 3.5f;
        private const float StartDelaySeconds = 1.5f;

        private Table _table;
        private TableScreen _screen;
        private IRandom _random;
        private System.Random _botRandom;
        private float _nextAt = -1f;
        private int _renderedVersion = -1;
        private TablePhase _renderedPhase = (TablePhase)(-1);

        public string Title => "Practice with Bots";
        public string StatusLine
        {
            get
            {
                if (_table == null) return "";
                return _table.Phase switch
                {
                    TablePhase.Waiting => "Dealing soon",
                    TablePhase.Playing => _table.TurnSeat >= 0 && _table.Seats[_table.TurnSeat]?.PlayerId == YouId
                        ? "Your turn" : "Bots are playing",
                    TablePhase.RoundOver => "Round over",
                    _ => "Practice ended",
                };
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
            _random = new CryptoRandom();
            _botRandom = new System.Random();
            _table = new Table(new TableConfig { Boot = GameConfig.Boot, MaxStake = GameConfig.MaxStake }, _random);
            _table.AddPlayer(YouId, "You", GameConfig.TemporaryStartChips);
            for (int i = 1; i <= BotCount; i++)
                _table.AddPlayer("bot" + i, "Bot " + i, GameConfig.TemporaryStartChips, isBot: true);
            _screen = TableScreen.Create(transform, this);
            _nextAt = Time.unscaledTime + StartDelaySeconds;
            Render();
        }

        private void Update()
        {
            if (_table == null) return;
            if (_table.Phase == TablePhase.Waiting && Time.unscaledTime >= _nextAt)
            {
                _table.StartRound();
                Render();
            }
            else if (_table.Phase == TablePhase.Playing && _table.TurnSeat >= 0)
            {
                var seat = _table.Seats[_table.TurnSeat];
                if (seat.IsBot)
                {
                    if (_nextAt < 0f) _nextAt = Time.unscaledTime + BotThinkSeconds;
                    if (Time.unscaledTime >= _nextAt)
                    {
                        _nextAt = -1f;
                        PlayBot(seat);
                    }
                }
            }
            else if (_table.Phase == TablePhase.RoundOver)
            {
                if (_nextAt < 0f) _nextAt = Time.unscaledTime + RoundPauseSeconds;
                if (Time.unscaledTime >= _nextAt)
                {
                    _nextAt = -1f;
                    _table.NextRound();
                    if (_table.Phase == TablePhase.MatchOver)
                    {
                        Render();
                        return;
                    }
                    _nextAt = Time.unscaledTime + StartDelaySeconds;
                }
            }
            if (_table.Version != _renderedVersion || _table.Phase != _renderedPhase) Render();
        }

        private void PlayBot(Seat seat)
        {
            var view = _table.ViewFor(seat.PlayerId);
            var action = BotStrategy.Choose(seat.Cards, seat.Seen, seat.Chips, view, () => _botRandom.NextDouble());
            var result = _table.ApplyAction(seat.PlayerId, action, "bot-" + _table.Version + "-" + Time.frameCount, _table.Version);
            if (!result.Ok) _table.ApplyAction(seat.PlayerId, new GameAction(ActionType.Pack), "bot-fallback-" + _table.Version, _table.Version);
            Render();
        }

        public bool TryAct(ActionType type, long amount, out string reason)
        {
            reason = null;
            var you = _table.SeatOf(YouId);
            if (_table.Phase != TablePhase.Playing) { reason = "Wait for the round to start."; return false; }
            if (_table.TurnSeat != you.Index) { reason = "Wait for your turn."; return false; }
            var view = _table.ViewFor(YouId);
            if (!view.AllowedActions.Contains(type)) { reason = "That move is not allowed right now."; return false; }
            var result = _table.ApplyAction(YouId, new GameAction(type, amount), System.Guid.NewGuid().ToString("N"), _table.Version);
            if (!result.Ok) { reason = "Not allowed: " + result.Error; return false; }
            Render();
            return true;
        }

        private void Render()
        {
            if (_screen == null) return;
            _renderedVersion = _table.Version;
            _renderedPhase = _table.Phase;
            _screen.Render(TableSnapshotBuilder.From(_table.ViewFor(YouId), YouId));
        }

        public void Leave()
        {
            TeenPattiApp.Instance.ShowMenu();
        }
    }
}
