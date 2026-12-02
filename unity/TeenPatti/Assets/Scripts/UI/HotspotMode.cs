using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Threading.Tasks;
using TeenPatti.Core;
using TeenPatti.Hotspot;
using UnityEngine;
using UnityEngine.UI;

namespace TeenPatti.UI
{
    /// <summary>
    /// Local play over the host's Wi-Fi hotspot or any shared Wi-Fi. No internet and no server needed.
    /// Points here are TEMPORARY table chips: they never touch the main account and reset when the room ends.
    /// The host phone runs the authoritative table; joiners only show what the host sends them.
    /// </summary>
    public sealed class HotspotMode : MonoBehaviour, ITableController
    {
        private const int DiscoveryPort = 47801;
        private const int TcpPort = 47800;
        private const float BeaconSeconds = 1f;

        private HotspotHost _host;
        private HotspotClient _client;
        private UdpClient _beacon;
        private TableScreen _screen;
        private Text _lobbyText;
        private Transform _lobbyRoot;
        private Transform _listRoot;
        private InputField _addressField, _codeField, _nameField;
        private string _playerId, _token, _name = "Player";
        private float _beaconAt, _reconnectAt = -1f;
        private bool _isHost, _inTable, _closing;
        private string _status = "";

        public string Title => _isHost ? "Hotspot Room (host)" : "Hotspot Room";
        public string StatusLine => _status;

        public static HotspotMode Open(TeenPattiApp app)
        {
            var mode = app.OpenOverlay<HotspotMode>("HotspotLobby");
            mode.BuildLobby();
            return mode;
        }

        // ---------- lobby ----------

        private void BuildLobby()
        {
            _name = string.IsNullOrEmpty(TeenPattiApp.Instance.DisplayName) ? "Player" : TeenPattiApp.Instance.DisplayName;
            _playerId = "h-" + Guid.NewGuid().ToString("N").Substring(0, 12);
            _token = HotspotClient.NewToken(new CryptoRandom());

            _lobbyRoot = Ui.Rect(transform, "LobbyRoot", Vector2.zero, Vector2.one).transform;
            Ui.Box(_lobbyRoot, "Panel", Ui.Panel, new Vector2(0.04f, 0.04f), new Vector2(0.96f, 0.96f));
            Ui.Label(_lobbyRoot, "Heading", "Play on local Wi-Fi", 44, new Vector2(0.06f, 0.88f), new Vector2(0.94f, 0.95f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            _lobbyText = Ui.Label(_lobbyRoot, "Text", HotspotInstructions, 26, new Vector2(0.07f, 0.66f), new Vector2(0.93f, 0.87f), Color.white, TextAnchor.UpperLeft);
            Ui.Button(_lobbyRoot, "Host", "Create room (host)", Ui.Green, new Vector2(0.08f, 0.56f), new Vector2(0.92f, 0.65f), CreateRoom, 32);
            Ui.Button(_lobbyRoot, "Find", "Find rooms nearby", Ui.Blue, new Vector2(0.08f, 0.46f), new Vector2(0.92f, 0.55f), FindRooms, 32);
            _addressField = MakeField("Host address (e.g. 192.168.43.1)", new Vector2(0.08f, 0.38f), new Vector2(0.92f, 0.44f));
            _codeField = MakeField("Room code (6 digits)", new Vector2(0.08f, 0.30f), new Vector2(0.92f, 0.36f));
            Ui.Button(_lobbyRoot, "JoinManual", "Join by address", Ui.Orange, new Vector2(0.08f, 0.22f), new Vector2(0.92f, 0.28f), JoinManual, 30);
            Ui.Button(_lobbyRoot, "Back", "Back to menu", Ui.Grey, new Vector2(0.08f, 0.10f), new Vector2(0.92f, 0.18f), () => Leave(), 30);
            _listRoot = Ui.Rect(_lobbyRoot, "Rooms", new Vector2(0.08f, 0.0f), new Vector2(0.92f, 0.09f)).transform;
            _status = "Points here are temporary table chips. They are not added to your main account.";
        }

        private InputField MakeField(string placeholder, Vector2 min, Vector2 max)
        {
            var box = Ui.Box(_lobbyRoot, placeholder, Color.white, min, max);
            var field = box.gameObject.AddComponent<InputField>();
            var text = Ui.Label(box.transform, "Text", "", 26, new Vector2(0.02f, 0f), new Vector2(0.98f, 1f), Color.black, TextAnchor.MiddleLeft);
            var hint = Ui.Label(box.transform, "Hint", placeholder, 24, new Vector2(0.02f, 0f), new Vector2(0.98f, 1f), new Color(0.4f, 0.4f, 0.4f), TextAnchor.MiddleLeft);
            field.textComponent = text;
            field.placeholder = hint;
            return field;
        }

        private const string HotspotInstructions =
            "1. One player: turn on the Wi-Fi hotspot in Android Settings > Network & internet > Hotspot & tethering > Wi-Fi hotspot, then tap Create room.\n" +
            "2. Other players: connect to that hotspot's Wi-Fi, then tap Find rooms or enter the address and code.\n" +
            "No internet is needed. Up to five players.";

        private void CreateRoom()
        {
            var addresses = HotspotSnapshot.LocalIPv4Addresses();
            if (addresses.Count == 0)
            {
                SetLobby("No Wi-Fi or hotspot address found. Turn on the Wi-Fi hotspot (or join a Wi-Fi network) and try again. Nothing has been started.");
                return;
            }
            try
            {
                _host = new HotspotHost(new HotspotHostOptions
                {
                    Port = TcpPort,
                    DiscoveryPort = DiscoveryPort,
                    HostName = _name,
                    TemporaryStartChips = GameConfig.TemporaryStartChips,
                    Boot = GameConfig.Boot,
                    MaxStake = GameConfig.MaxStake,
                });
                _host.Start();
            }
            catch (HotspotException ex)
            {
                _host = null;
                SetLobby(ex.Message + " Nothing has been started. Close other apps using this port and try again.");
                return;
            }
            _beacon = new UdpClient { EnableBroadcast = true };
            _isHost = true;
            _inTable = true;
            _playerId = _host.HostPlayerId;
            Ui.Clear(_lobbyRoot);
            _screen = TableScreen.Create(transform, this);
            _status = $"Room code {_host.RoomCode}  address {string.Join(" or ", addresses)}  port {TcpPort}";
        }

        private void FindRooms()
        {
            SetLobby("Searching for rooms for 3 seconds...");
            Ui.Clear(_listRoot);
            Task.Run(() => HotspotDiscovery.Listen(DiscoveryPort, 3000)).ContinueWith(t =>
            {
                MainThread.Post(() =>
                {
                    if (t.IsFaulted || t.Result.Length == 0)
                    {
                        SetLobby("No rooms found. Check that you are on the host's Wi-Fi, or join by address.");
                        return;
                    }
                    SetLobby("Tap a room to join:");
                    int i = 0;
                    foreach (var room in t.Result)
                    {
                        var r = room;
                        float y = 0.8f - i * 0.22f;
                        if (y < 0.05f) break;
                        Ui.Button(_listRoot, "Room" + i, $"{r.HostName}  {r.Seated}/{r.Max}  ({r.HostAddress})", Ui.Blue,
                            new Vector2(0.0f, y - 0.2f), new Vector2(1f, y), () => ConnectTo(r.HostAddress, r.Port, r.RoomCode), 26);
                        i++;
                    }
                });
            });
        }

        private void JoinManual()
        {
            string address = _addressField.text.Trim();
            string code = _codeField.text.Trim();
            if (!IPAddress.TryParse(address, out var ip) || ip.AddressFamily != AddressFamily.InterNetwork)
            {
                SetLobby("Enter the host's IPv4 address, such as 192.168.43.1.");
                return;
            }
            if (code.Length != 6 || !code.All(char.IsDigit))
            {
                SetLobby("The room code has six digits. Ask the host for it.");
                return;
            }
            ConnectTo(address, TcpPort, code);
        }

        private void ConnectTo(string address, int port, string code)
        {
            _client?.Dispose();
            _client = new HotspotClient(_playerId, _token);
            if (!_client.Connect(address, port, code, _name))
            {
                SetLobby(_client.LastError ?? "Could not connect.");
                _client = null;
                return;
            }
            _isHost = false;
            _inTable = true;
            if (_lobbyRoot != null) Destroy(_lobbyRoot.gameObject);
            _screen = TableScreen.Create(transform, this);
            _status = "Joined. Waiting for the host to deal.";
        }

        private void SetLobby(string text)
        {
            if (_lobbyText != null) _lobbyText.text = text;
        }

        // ---------- table ----------

        private void Update()
        {
            if (_closing) return;
            if (_isHost && _host != null)
            {
                _host.Pump();
                if (Time.unscaledTime >= _beaconAt && _beacon != null)
                {
                    _beaconAt = Time.unscaledTime + BeaconSeconds;
                    try
                    {
                        HotspotDiscovery.Broadcast(_beacon, new RoomAdvert
                        {
                            RoomCode = _host.RoomCode, HostName = _name, Port = TcpPort,
                            Seated = _host.SeatedCount, Max = 5,
                        }, DiscoveryPort);
                    }
                    catch (SocketException) { /* the network may be briefly unavailable; the next beacon retries */ }
                }
                if (_screen != null) _screen.Render(HostSnapshot());
            }
            else if (!_isHost && _client != null)
            {
                _client.Pump();
                if (_client.State == ClientConnectionState.Lost && _reconnectAt < 0f)
                {
                    _reconnectAt = Time.unscaledTime + 3f;
                    _status = _client.LastError ?? "Reconnecting...";
                }
                if (_reconnectAt > 0f && Time.unscaledTime >= _reconnectAt)
                {
                    _reconnectAt = -1f;
                    _client.Reconnect(_client.LastHost, _client.LastPort, _client.LastCode, _client.LastName);
                }
                if (_screen != null) _screen.Render(HotspotSnapshot.From(_client.Table, _playerId));
            }
        }

        private TableSnapshot HostSnapshot() =>
            TableSnapshotBuilder.From(_host.ViewFor(_playerId), _playerId);

        public bool TryAct(ActionType type, long amount, out string reason)
        {
            reason = null;
            if (_isHost && _host != null)
            {
                var result = _host.HostAction(type, amount);
                if (!result.Ok) reason = "Not allowed: " + result.Error;
                return result.Ok;
            }
            if (_client == null || _client.State != ClientConnectionState.Joined)
            {
                reason = "Reconnecting to the host...";
                return false;
            }
            if (!_client.Table.AllowedActions.Contains(type)) { reason = "That move is not allowed now."; return false; }
            _client.Act(type, amount, _client.Table.Version);
            return true;
        }

        public void Leave()
        {
            if (_closing) return;
            _closing = true;
            try
            {
                _client?.Leave();
                _client = null;
                _host?.Dispose();
                _host = null;
                _beacon?.Close();
                _beacon = null;
            }
            catch (Exception) { }
            TeenPattiApp.Instance.ShowMenu();
        }

        private void OnDestroy()
        {
            _closing = true;
            _client?.Dispose();
            _host?.Dispose();
            _beacon?.Close();
        }
    }
}
