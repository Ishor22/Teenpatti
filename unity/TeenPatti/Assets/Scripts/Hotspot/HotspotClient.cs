using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using TeenPatti.Core;

namespace TeenPatti.Hotspot
{
    public enum ClientConnectionState { Disconnected, Connecting, Joined, Lost }

    /// <summary>
    /// Joins a local table. Keeps the same player id and token across reconnects so the host can
    /// reattach the seat. Heartbeats let both sides detect a dead Wi-Fi link within a few seconds.
    /// </summary>
    public sealed class HotspotClient : IDisposable
    {
        public const long HeartbeatMs = 2000;
        public const long LostAfterMs = 7000;

        private readonly Func<long> _clockMs;
        private readonly ConcurrentQueue<string> _inbox = new ConcurrentQueue<string>();
        private readonly SnapshotReader _reader = new SnapshotReader();
        private TcpClient _tcp;
        private StreamWriter _writer;
        private Thread _readThread;
        private readonly object _sendLock = new object();
        private long _lastHeartbeatSentMs;
        private long _lastReceivedMs;

        public string PlayerId { get; private set; }
        public string Token { get; private set; }
        public ClientConnectionState State { get; private set; } = ClientConnectionState.Disconnected;
        public string LastError { get; private set; }
        public ClientTableState Table { get; } = new ClientTableState();

        public HotspotClient(string playerId, string token, Func<long> clockMs = null)
        {
            PlayerId = playerId;
            Token = token;
            _clockMs = clockMs ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds());
        }

        public static string NewToken(IRandom random)
        {
            var bytes = new byte[24];
            for (int i = 0; i < bytes.Length; i++) bytes[i] = (byte)random.NextInt(256);
            return Convert.ToBase64String(bytes).Replace('+', '-').Replace('/', '_').TrimEnd('=');
        }

        /// <summary>Connects and sends JOIN. Returns false and sets LastError on failure (no silent "connected" state).</summary>
        public string LastHost { get; private set; }
        public int LastPort { get; private set; }
        public string LastCode { get; private set; }
        public string LastName { get; private set; }

        public bool Connect(string hostAddress, int port, string roomCode, string displayName, int timeoutMs = 5000)
        {
            LastHost = hostAddress;
            LastPort = port;
            LastCode = roomCode;
            LastName = displayName;
            State = ClientConnectionState.Connecting;
            LastError = null;
            try
            {
                _tcp = new TcpClient();
                var connect = _tcp.ConnectAsync(hostAddress, port);
                if (!connect.Wait(timeoutMs) || !_tcp.Connected)
                {
                    LastError = "Could not reach the host. Check that both phones are on the same Wi-Fi/hotspot.";
                    State = ClientConnectionState.Disconnected;
                    return false;
                }
                var stream = _tcp.GetStream();
                _writer = new StreamWriter(stream, new UTF8Encoding(false)) { AutoFlush = true, NewLine = "\n" };
                _lastReceivedMs = _clockMs();
                _readThread = new Thread(ReadLoop) { IsBackground = true, Name = "hotspot-client-read" };
                _readThread.Start();
                Send(HotspotProtocol.Join("JOIN", roomCode, PlayerId, Token, HotspotProtocol.Escape(displayName)));
                State = ClientConnectionState.Joined;
                return true;
            }
            catch (Exception ex) when (ex is SocketException || ex is AggregateException || ex is IOException)
            {
                LastError = "Connection failed: " + ex.Message;
                State = ClientConnectionState.Disconnected;
                return false;
            }
        }

        /// <summary>Call every frame. Applies complete snapshots and emits heartbeats.</summary>
        public List<string> Pump()
        {
            var messages = new List<string>();
            while (_inbox.TryDequeue(out var line))
            {
                if (line == null)
                {
                    State = ClientConnectionState.Lost;
                    LastError = "Connection to the host was lost. Reconnecting...";
                    continue;
                }
                _lastReceivedMs = _clockMs();
                if (State == ClientConnectionState.Lost) State = ClientConnectionState.Joined;
                if (line.StartsWith("REJECT|", StringComparison.Ordinal))
                {
                    var f = HotspotProtocol.Split(line);
                    LastError = f.Length > 2 ? f[2] : "Rejected by host";
                }
                _reader.TryApply(line, Table);
                messages.Add(line);
            }
            long now = _clockMs();
            if (State == ClientConnectionState.Joined && now - _lastReceivedMs > LostAfterMs)
            {
                State = ClientConnectionState.Lost;
                LastError = "No response from host. Reconnecting...";
            }
            if (State != ClientConnectionState.Disconnected && now - _lastHeartbeatSentMs >= HeartbeatMs)
            {
                _lastHeartbeatSentMs = now;
                try { Send(HotspotProtocol.Join("PING", PlayerId)); } catch (IOException) { }
            }
            return messages;
        }

        /// <summary>
        /// Reattaches to the same seat after a drop. Uses the same player id and token, so the host
        /// accepts it only for the device that originally joined.
        /// </summary>
        public bool Reconnect(string hostAddress, int port, string roomCode, string displayName, int timeoutMs = 5000)
        {
            Dispose();
            return Connect(hostAddress, port, roomCode, displayName, timeoutMs);
        }

        public string Act(ActionType type, long amount = 0, int? expectedVersion = null)
        {
            string actionId = Guid.NewGuid().ToString("N");
            string version = expectedVersion?.ToString() ?? "";
            Send(HotspotProtocol.Join("ACT", PlayerId, actionId, version, HotspotProtocol.ActionName(type), amount.ToString()));
            return actionId;
        }

        public void Leave()
        {
            try { Send(HotspotProtocol.Join("LEAVE", PlayerId)); } catch (IOException) { }
            Dispose();
        }

        private void Send(string line)
        {
            lock (_sendLock)
            {
                if (_writer == null) throw new IOException("not connected");
                _writer.WriteLine(line);
            }
        }

        private void ReadLoop()
        {
            try
            {
                var reader = new StreamReader(_tcp.GetStream(), Encoding.UTF8);
                string line;
                while ((line = reader.ReadLine()) != null)
                {
                    if (line.Length > HotspotProtocol.MaxLineLength) continue;
                    _inbox.Enqueue(line);
                }
            }
            catch (Exception) { }
            finally { _inbox.Enqueue(null); }
        }

        public void Dispose()
        {
            State = ClientConnectionState.Disconnected;
            try { _tcp?.Close(); } catch (Exception) { }
        }
    }
}
