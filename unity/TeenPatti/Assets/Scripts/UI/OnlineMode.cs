using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using TeenPatti.Core;
using TeenPatti.Online;
using Newtonsoft.Json.Linq;
using UnityEngine;

namespace TeenPatti.UI
{
    /// <summary>
    /// Online play. All timers (10 s search, 5 s bot countdown, turn timeouts) run on the server. The phone
    /// only shows the countdown the server reports, corrected for the server's clock. Balance changes
    /// are shown from the server's replies, never computed locally.
    /// </summary>
    public sealed class OnlineMode : MonoBehaviour, ITableController
    {
        private static readonly float[] BackoffSeconds = { 1f, 2f, 4f, 8f, 15f };

        private OnlineSocket _socket;
        private TableScreen _screen;
        private TableSnapshot _snap;
        private string _matchId;
        private string _lobbyPhase = "idle";
        private long _countdownEndsAt;
        private long _serverOffsetMs;
        private bool _hasOffset;
        private string _notice = "Connecting...";
        private bool _closing;
        private int _retries;
        private float _reconnectAt = -1f;
        private bool _searching;
        private float _matchOverAt = -1f;

        public string Title => "Online Match";
        public string StatusLine => _notice + CountdownText();

        public static OnlineMode Open(TeenPattiApp app)
        {
            var mode = app.OpenOverlay<OnlineMode>("OnlineTable");
            mode.Init();
            return mode;
        }

        private void Init()
        {
            _screen = TableScreen.Create(transform, this);
            _screen.Render(new TableSnapshot { ViewerId = TeenPattiApp.Instance.UserId ?? "", Phase = TablePhase.Waiting });
            _ = ConnectAsync();
        }

        private string CountdownText()
        {
            if (_lobbyPhase == "idle" || _countdownEndsAt == 0) return "";
            long nowServer = NowMs() + _serverOffsetMs;
            long remaining = Math.Max(0, (_countdownEndsAt - nowServer) / 1000);
            return _lobbyPhase == "botCountdown" ? $"  Bot joined. Starting in {remaining}s" : $"  Searching for players... {remaining}s";
        }

        private static long NowMs() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

        private async Task ConnectAsync()
        {
            var app = TeenPattiApp.Instance;
            if (string.IsNullOrEmpty(app.Token))
            {
                SetNotice("You are offline. Online play needs the server.");
                return;
            }
            try
            {
                _socket?.Dispose();
                _socket = new OnlineSocket();
                _socket.MessageReceived += m => MainThread.Post(() => OnMessage(m));
                _socket.Closed += reason => MainThread.Post(() => OnClosed(reason));
                await _socket.ConnectAsync(app.Api.BaseUrl, app.Token);
                MainThread.Post(() =>
                {
                    _retries = 0;
                    SetNotice("Connected.");
                });
            }
            catch (Exception ex)
            {
                MainThread.Post(() => ScheduleReconnect("Could not connect: " + ex.Message));
            }
        }

        private void OnClosed(string reason)
        {
            if (_closing) return;
            ScheduleReconnect("Connection dropped (" + reason + ").");
        }

        private void ScheduleReconnect(string why)
        {
            if (_closing) return;
            if (_retries >= BackoffSeconds.Length)
            {
                SetNotice("Could not reconnect. Check your internet connection and leave the table to try again.");
                return;
            }
            float wait = BackoffSeconds[_retries++];
            _reconnectAt = Time.unscaledTime + wait;
            SetNotice($"{why} Reconnecting in {wait:0}s...");
        }

        private void Update()
        {
            if (_reconnectAt > 0 && Time.unscaledTime >= _reconnectAt)
            {
                _reconnectAt = -1f;
                _ = ConnectAsync();
            }
            if (_matchOverAt > 0 && Time.unscaledTime >= _matchOverAt)
            {
                Leave();
                return;
            }
            if (_screen != null) _screen.Render(_snap ?? new TableSnapshot { ViewerId = TeenPattiApp.Instance.UserId ?? "", Phase = TablePhase.Waiting });
        }

        private void OnMessage(JObject m)
        {
            switch ((string)m["type"])
            {
                case "hello":
                    SetNotice(_searching ? "Searching..." : "Signed in.");
                    if (!_searching && _snap == null) SendQueueJoin();
                    break;
                case "queue.state":
                    ApplyQueueState((JObject)m["state"]);
                    break;
                case "match.state":
                    _matchId = (string)m["matchId"];
                    _searching = false;
                    _lobbyPhase = "idle";
                    _snap = OnlineSnapshotParser.Parse((JObject)m["view"], TeenPattiApp.Instance.UserId);
                    _notice = "";
                    break;
                case "action.result":
                    if (!(bool)m["ok"]) _screen.Toast("Move refused: " + ((string)m["error"] ?? "unknown"));
                    break;
                case "round.result":
                    break;
                case "match.over":
                    long net = (long)m["net"];
                    _screen.Toast($"Match over. Your change: {(net >= 0 ? "+" : "")}{net} points (main account).");
                    _matchOverAt = Time.unscaledTime + 5f;
                    break;
                case "match.cancelled":
                    SetNotice("Match cancelled: " + (string)m["reason"]);
                    _searching = false;
                    break;
                case "error":
                    _screen.Toast((string)m["message"] ?? (string)m["code"]);
                    break;
            }
        }

        private void ApplyQueueState(JObject state)
        {
            _lobbyPhase = (string)state["phase"] ?? "idle";
            _countdownEndsAt = (long?)state["countdownEndsAt"] ?? 0;
            long serverTime = (long?)state["serverTime"] ?? NowMs();
            _serverOffsetMs = serverTime - NowMs();
            _hasOffset = true;
            _searching = _lobbyPhase != "idle";
            SetNotice(_lobbyPhase == "botCountdown" ? "A bot is joining." : "Looking for another player.");
        }

        private void SendQueueJoin()
        {
            _searching = true;
            _ = _socket.SendAsync(OnlineProtocol.QueueJoin());
        }

        private void SetNotice(string text)
        {
            _notice = text;
        }

        public bool TryAct(ActionType type, long amount, out string reason)
        {
            reason = null;
            if (_snap == null || string.IsNullOrEmpty(_matchId)) { reason = "No match yet. Waiting for players."; return false; }
            if (!_snap.AllowedActions.Contains(type)) { reason = _snap.TurnSeat < 0 || !IsMyTurn() ? "Wait for your turn." : "That move is not allowed now."; return false; }
            if (_socket == null || !_socket.IsOpen) { reason = "Reconnecting. Try again in a moment."; return false; }
            long? amt = type == ActionType.Raise ? amount : (long?)null;
            _ = _socket.SendAsync(OnlineProtocol.Action(_matchId, OnlineSnapshotActionName(type), amt, _snap.Version));
            return true;
        }

        private bool IsMyTurn()
        {
            var me = _snap?.SeatOf(TeenPattiApp.Instance.UserId);
            return me != null && _snap.TurnSeat == me.Index;
        }

        private static string OnlineSnapshotActionName(ActionType t) => t switch
        {
            ActionType.Seen => "seen",
            ActionType.Chaal => "chaal",
            ActionType.Raise => "raise",
            ActionType.Pack => "pack",
            _ => "show",
        };

        public void Leave()
        {
            if (_closing) return;
            _closing = true;
            try
            {
                if (_socket != null && _socket.IsOpen)
                {
                    if (_searching) _ = _socket.SendAsync(OnlineProtocol.QueueLeave());
                }
            }
            catch (Exception) { }
            _socket?.Dispose();
            TeenPattiApp.Instance.ShowMenu();
        }

        private void OnDestroy()
        {
            _closing = true;
            _socket?.Dispose();
        }
    }
}
