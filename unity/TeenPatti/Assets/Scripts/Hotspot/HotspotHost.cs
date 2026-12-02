using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using TeenPatti.Core;

namespace TeenPatti.Hotspot
{
    public sealed class HotspotHostOptions
    {
        public int Port = 47800;
        public int DiscoveryPort = 47801;
        public string HostName = "Host";
        /// <summary>Temporary points each player starts a Hotspot session with. Never linked to the main wallet.</summary>
        public long TemporaryStartChips = 1000;
        public long Boot = 10;
        public long MaxStake = 640;
        public int MaxPlayers = 5;
        public long TurnTimeoutMs = 25_000;
        public long AutoStartDelayMs = 3_000;
        public long RoundPauseMs = 4_000;
        public long DisconnectGraceMs = 20_000;
        /// <summary>Bind address. Use IPAddress.Loopback in tests, Any on a device.</summary>
        public IPAddress BindAddress = IPAddress.Any;
    }

    public enum HotspotError
    {
        None,
        NoLanAddress,
        PortInUse,
        NetworkUnavailable,
    }

    public sealed class HotspotException : Exception
    {
        public HotspotError Code { get; }
        public HotspotException(HotspotError code, string message) : base(message) { Code = code; }
    }

    /// <summary>
    /// Authoritative host for a local (hotspot) table. Runs on the host phone. It owns the deck, the
    /// turn order and all hidden cards, and it sends each client only the view it is allowed to see.
    ///
    /// Money: every seat starts with TemporaryStartChips. Those chips exist only inside this object.
    /// This class does not reference the online wallet, and the Hotspot assembly cannot reference it.
    /// Disposing the host discards all temporary chips.
    /// </summary>
    public sealed class HotspotHost : IDisposable
    {
        private readonly HotspotHostOptions _opt;
        private readonly Func<long> _clockMs;
        private readonly Table _table;
        private readonly object _lock = new object();
        private readonly ConcurrentQueue<(Conn Conn, string Line)> _inbox = new ConcurrentQueue<(Conn, string)>();
        private readonly Dictionary<string, Conn> _byPlayer = new Dictionary<string, Conn>();
        private readonly List<Conn> _all = new List<Conn>();
        private readonly IRandom _random;
        /// <summary>Token per seat, issued at first join. Required again to reattach after a drop.</summary>
        private readonly Dictionary<string, string> _tokens = new Dictionary<string, string>();

        private TcpListener _listener;
        private Thread _acceptThread;
        private volatile bool _running;
        private long _lastChangeMs;
        private long _roundEndedMs = -1;
        private long _turnStartedMs = -1;
        private int _lastTurnVersion = -1;

        public string RoomCode { get; }
        public string HostPlayerId { get; }
        public int Port => ((IPEndPoint)_listener?.LocalEndpoint)?.Port ?? _opt.Port;
        public bool IsRunning => _running;

        public HotspotHost(HotspotHostOptions options, Func<long> clockMs = null, IRandom random = null)
        {
            _opt = options ?? new HotspotHostOptions();
            _clockMs = clockMs ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds());
            _random = random ?? new CryptoRandom();
            RoomCode = NewRoomCode(_random);
            HostPlayerId = "host-" + Guid.NewGuid().ToString("N").Substring(0, 8);
            _table = new Table(new TableConfig { Boot = _opt.Boot, MaxStake = _opt.MaxStake, MaxSeats = _opt.MaxPlayers }, _random);
            _lastChangeMs = _clockMs();
        }

        /// <summary>Opens the TCP listener. Throws HotspotException with a clear code instead of pretending to be connected.</summary>
        public void Start()
        {
            if (_running) return;
            try
            {
                _listener = new TcpListener(_opt.BindAddress, _opt.Port);
                _listener.Start(16);
            }
            catch (SocketException ex) when (ex.SocketErrorCode == SocketError.AddressAlreadyInUse)
            {
                throw new HotspotException(HotspotError.PortInUse, $"Port {_opt.Port} is already in use.");
            }
            catch (SocketException ex)
            {
                throw new HotspotException(HotspotError.NetworkUnavailable, "Could not open the local network port: " + ex.Message);
            }
            _running = true;
            _acceptThread = new Thread(AcceptLoop) { IsBackground = true, Name = "hotspot-accept" };
            _acceptThread.Start();

            lock (_lock)
            {
                _table.AddPlayer(HostPlayerId, _opt.HostName, _opt.TemporaryStartChips);
            }
        }

        /// <summary>Call regularly from the game loop (Unity Update or a timer). Processes messages and timers.</summary>
        public void Pump()
        {
            if (!_running) return;
            lock (_lock)
            {
                while (_inbox.TryDequeue(out var item)) HandleInbound(item.Conn, item.Line);
                RunTimers();
            }
        }

        /// <summary>Host player's own action (the host is also seated at the table).</summary>
        public ActionResult HostAction(ActionType type, long amount = 0, int? expectedVersion = null)
        {
            lock (_lock)
            {
                var res = _table.ApplyAction(HostPlayerId, new GameAction(type, amount), Guid.NewGuid().ToString("N"), expectedVersion);
                if (res.Ok) OnTableChanged();
                return res;
            }
        }

        /// <summary>The table as one seat sees it. Used by the host's own screen. Never includes hidden cards.</summary>
        public TableView ViewFor(string playerId)
        {
            lock (_lock) return _table.ViewFor(playerId);
        }

        public int SeatedCount { get { lock (_lock) return _table.SeatedCount(); } }
        public TablePhase Phase { get { lock (_lock) return _table.Phase; } }
        public int Version { get { lock (_lock) return _table.Version; } }

        /// <summary>Stops accepting, closes sockets, and discards all temporary chips.</summary>
        public void Dispose()
        {
            if (!_running && _listener == null) return;
            _running = false;
            try { _listener?.Stop(); } catch (SocketException) { }
            lock (_lock)
            {
                foreach (var c in _all) c.Close();
                _all.Clear();
                _byPlayer.Clear();
            }
        }

        // ---------- networking threads ----------

        private void AcceptLoop()
        {
            while (_running)
            {
                TcpClient tcp;
                try { tcp = _listener.AcceptTcpClient(); }
                catch (Exception) { break; }
                var conn = new Conn(tcp);
                lock (_lock) _all.Add(conn);
                var reader = new Thread(() => ReadLoop(conn)) { IsBackground = true, Name = "hotspot-read" };
                reader.Start();
            }
        }

        private void ReadLoop(Conn conn)
        {
            try
            {
                string line;
                while ((line = conn.Reader.ReadLine()) != null)
                {
                    if (line.Length > HotspotProtocol.MaxLineLength) continue;
                    conn.LastSeenMs = _clockMs();
                    _inbox.Enqueue((conn, line));
                }
            }
            catch (Exception) { /* socket closed */ }
            finally
            {
                _inbox.Enqueue((conn, null));
            }
        }

        // ---------- message handling (called under lock) ----------

        private void HandleInbound(Conn conn, string line)
        {
            if (line == null)
            {
                conn.Connected = false;
                conn.DisconnectedAtMs = _clockMs();
                return;
            }
            var f = HotspotProtocol.Split(line);
            try
            {
                switch (f[0])
                {
                    case "JOIN": HandleJoin(conn, f); break;
                    case "PING": Send(conn, "PONG"); break;
                    case "ACT": HandleAct(conn, f); break;
                    case "LEAVE": HandleLeave(conn, f); break;
                    default: Send(conn, HotspotProtocol.Join("REJECT", "UNKNOWN", "unknown message")); break;
                }
            }
            catch (FormatException)
            {
                Send(conn, HotspotProtocol.Join("REJECT", "MALFORMED", "malformed message"));
            }
        }

        private void HandleJoin(Conn conn, string[] f)
        {
            if (f.Length < 5) { Reject(conn, "MALFORMED", "JOIN needs code, id, token, name"); return; }
            if (!ConstantTimeEquals(f[1], RoomCode)) { Reject(conn, "BAD_CODE", "Room code does not match"); return; }
            string playerId = f[2];
            string token = f[3];
            string name = Clean(HotspotProtocol.Unescape(f[4]));
            if (playerId.Length == 0 || playerId.Length > 64 || token.Length < 16) { Reject(conn, "MALFORMED", "bad player id or token"); return; }

            if (_table.SeatOf(playerId) != null)
            {
                // Reconnect: the token must match the one issued at first join.
                if (!_tokens.TryGetValue(playerId, out var expected) || !ConstantTimeEquals(expected, token))
                {
                    Reject(conn, "BAD_TOKEN", "This seat belongs to another device");
                    return;
                }
                Attach(conn, playerId);
                Send(conn, HotspotProtocol.Join("WELCOME", playerId));
                SendViewTo(conn);
                return;
            }

            if (_table.Phase == TablePhase.Playing) { Reject(conn, "ROUND_IN_PROGRESS", "Wait for the round to finish"); return; }
            if (_table.SeatedCount() >= _opt.MaxPlayers) { Reject(conn, "TABLE_FULL", "The table is full"); return; }

            _table.AddPlayer(playerId, name.Length == 0 ? "Player" : name, _opt.TemporaryStartChips);
            _tokens[playerId] = token;
            Attach(conn, playerId);
            Send(conn, HotspotProtocol.Join("WELCOME", playerId));
            OnTableChanged();
        }

        private void HandleAct(Conn conn, string[] f)
        {
            // ACT|playerId|actionId|expectedVersion|type|amount
            if (f.Length < 6) { Send(conn, HotspotProtocol.Join("ACK", "", "0", "MALFORMED", "0")); return; }
            string playerId = f[1];
            string actionId = f[2];
            if (!conn.Owns(playerId)) { Send(conn, HotspotProtocol.Join("ACK", actionId, "0", "NOT_YOUR_SEAT", "0")); return; }
            if (!HotspotProtocol.TryParseAction(f[4], out var type)) { Send(conn, HotspotProtocol.Join("ACK", actionId, "0", "BAD_ACTION", "0")); return; }
            long amount = 0;
            if (type == ActionType.Raise && !long.TryParse(f[5], NumberStyles.Integer, CultureInfo.InvariantCulture, out amount))
            {
                Send(conn, HotspotProtocol.Join("ACK", actionId, "0", "BAD_AMOUNT", "0")); return;
            }
            int? expected = int.TryParse(f[3], NumberStyles.Integer, CultureInfo.InvariantCulture, out int ev) ? ev : (int?)null;
            var res = _table.ApplyAction(playerId, new GameAction(type, amount), actionId, expected);
            if (res.Ok && !res.Duplicate) OnTableChanged();
            Send(conn, HotspotProtocol.Join("ACK", actionId, res.Ok ? "1" : "0", res.Error.ToString(), res.Duplicate ? "1" : "0"));
        }

        private void HandleLeave(Conn conn, string[] f)
        {
            string playerId = f.Length > 1 ? f[1] : "";
            if (!conn.Owns(playerId)) return;
            if (_table.Phase == TablePhase.Playing)
            {
                // Leaving mid-round counts as a pack. Chips stay in the table's departed ledger.
                _table.ApplyAction(playerId, new GameAction(ActionType.Pack), "leave:" + Guid.NewGuid().ToString("N"));
            }
            else
            {
                _table.RemovePlayer(playerId);
            }
            _byPlayer.Remove(playerId);
            conn.PlayerId = null;
            OnTableChanged();
        }

        // ---------- timers ----------

        private void RunTimers()
        {
            long now = _clockMs();

            if (_table.Phase == TablePhase.RoundOver)
            {
                if (_roundEndedMs < 0) _roundEndedMs = now;
                if (now - _roundEndedMs >= _opt.RoundPauseMs)
                {
                    _roundEndedMs = -1;
                    _table.NextRound();
                    if (_table.Phase == TablePhase.MatchOver) { _lastChangeMs = now; OnTableChanged(); return; }
                    OnTableChanged();
                }
                return;
            }

            if (_table.Phase == TablePhase.Waiting && _table.SeatedCount() >= 2 && now - _lastChangeMs >= _opt.AutoStartDelayMs)
            {
                _table.StartRound();
                OnTableChanged();
                return;
            }

            if (_table.Phase == TablePhase.Playing)
            {
                if (_lastTurnVersion != _table.Version)
                {
                    _lastTurnVersion = _table.Version;
                    _turnStartedMs = now;
                }
                var turn = _table.Seats[_table.TurnSeat];
                bool turnOwnerGone = turn != null && _byPlayer.TryGetValue(turn.PlayerId, out var c) && !c.Connected
                    && turn.PlayerId != HostPlayerId;
                long limit = turnOwnerGone ? _opt.DisconnectGraceMs : _opt.TurnTimeoutMs;
                if (turn != null && now - _turnStartedMs >= limit)
                {
                    _table.ApplyAction(turn.PlayerId, new GameAction(ActionType.Pack), $"timeout:{_table.Version}");
                    OnTableChanged();
                }
            }
        }

        // ---------- broadcasting ----------

        private void OnTableChanged()
        {
            _lastChangeMs = _clockMs();
            foreach (var conn in _all.ToList())
            {
                if (conn.Connected && conn.PlayerId != null) SendViewTo(conn);
            }
        }

        private void SendViewTo(Conn conn)
        {
            var view = _table.ViewFor(conn.PlayerId);
            foreach (var line in HotspotProtocol.EncodeView(view)) Send(conn, line);
        }

        private void Attach(Conn conn, string playerId)
        {
            if (_byPlayer.TryGetValue(playerId, out var old) && old != conn) old.PlayerId = null;
            conn.PlayerId = playerId;
            _byPlayer[playerId] = conn;
        }

        private void Reject(Conn conn, string code, string message) =>
            Send(conn, HotspotProtocol.Join("REJECT", code, Clean(message)));

        private static void Send(Conn conn, string line)
        {
            if (!conn.Connected) return;
            try { conn.Send(line); }
            catch (IOException) { conn.Connected = false; }
            catch (ObjectDisposedException) { conn.Connected = false; }
        }

        private static string Clean(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            var sb = new StringBuilder();
            foreach (char ch in s)
            {
                if (char.IsControl(ch) || ch == '|') continue;
                sb.Append(ch);
                if (sb.Length >= 24) break;
            }
            return sb.ToString();
        }

        private static bool ConstantTimeEquals(string a, string b)
        {
            var x = Encoding.UTF8.GetBytes(a ?? "");
            var y = Encoding.UTF8.GetBytes(b ?? "");
            if (x.Length != y.Length) return false;
            int diff = 0;
            for (int i = 0; i < x.Length; i++) diff |= x[i] ^ y[i];
            return diff == 0;
        }

        /// <summary>Six digit room code, unpredictable so a stranger on the same hotspot cannot guess it.</summary>
        public static string NewRoomCode(IRandom random) => random.NextInt(1_000_000).ToString("D6", CultureInfo.InvariantCulture);

        /// <summary>One client socket. Owned by the host; never exposed to game code.</summary>
        private sealed class Conn
        {
            private readonly TcpClient _tcp;
            public readonly StreamReader Reader;
            private readonly StreamWriter _writer;
            public string PlayerId;
            public bool Connected = true;
            public long LastSeenMs;
            public long DisconnectedAtMs;

            public Conn(TcpClient tcp)
            {
                _tcp = tcp;
                var stream = tcp.GetStream();
                Reader = new StreamReader(stream, Encoding.UTF8);
                _writer = new StreamWriter(stream, new UTF8Encoding(false)) { AutoFlush = true, NewLine = "\n" };
            }

            public bool Owns(string playerId) => PlayerId != null && PlayerId == playerId;

            public void Send(string line)
            {
                lock (_writer) _writer.WriteLine(line);
            }

            public void Close()
            {
                Connected = false;
                try { _tcp.Close(); } catch (Exception) { }
            }
        }
    }
}
