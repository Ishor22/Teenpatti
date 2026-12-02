using System;
using System.Net.WebSockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace TeenPatti.Online
{
    /// <summary>
    /// WebSocket connection to /ws. Messages arrive on a background thread: the game must marshal
    /// them to the main thread (the Unity bridge does this). Reconnects are the caller's responsibility,
    /// using the same token; the server reattaches the seat and resends the current table view.
    /// </summary>
    public sealed class OnlineSocket : IDisposable
    {
        private readonly ClientWebSocket _ws = new ClientWebSocket();
        private CancellationTokenSource _cts;

        /// <summary>Raw JSON text for every server message.</summary>
        public event Action<JObject> MessageReceived;
        public event Action<string> Closed;

        public bool IsOpen => _ws.State == WebSocketState.Open;

        public async Task ConnectAsync(Uri baseUrl, string token)
        {
            var builder = new UriBuilder(baseUrl)
            {
                Scheme = baseUrl.Scheme == "https" ? "wss" : "ws",
                Path = "/ws",
                Query = "token=" + Uri.EscapeDataString(token),
            };
            _cts = new CancellationTokenSource();
            await _ws.ConnectAsync(builder.Uri, _cts.Token);
            _ = Task.Run(ReceiveLoopAsync);
        }

        public Task SendAsync(object message)
        {
            var bytes = Encoding.UTF8.GetBytes(JsonConvert.SerializeObject(message));
            return _ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, _cts.Token);
        }

        private async Task ReceiveLoopAsync()
        {
            var buffer = new byte[16 * 1024];
            var builder = new StringBuilder();
            try
            {
                while (_ws.State == WebSocketState.Open)
                {
                    var result = await _ws.ReceiveAsync(new ArraySegment<byte>(buffer), _cts.Token);
                    if (result.MessageType == WebSocketMessageType.Close) break;
                    builder.Append(Encoding.UTF8.GetString(buffer, 0, result.Count));
                    if (!result.EndOfMessage) continue;
                    var text = builder.ToString();
                    builder.Clear();
                    MessageReceived?.Invoke(JObject.Parse(text));
                }
                Closed?.Invoke("closed");
            }
            catch (Exception ex) when (!(ex is OperationCanceledException))
            {
                Closed?.Invoke(ex.Message);
            }
        }

        public void Dispose()
        {
            try { _cts?.Cancel(); } catch (ObjectDisposedException) { }
            _ws.Dispose();
        }
    }
}
