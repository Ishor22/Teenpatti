using System;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

namespace TeenPatti.Hotspot
{
    public sealed class RoomAdvert
    {
        public string RoomCode;
        public string HostName;
        public string HostAddress;
        public int Port;
        public int Seated;
        public int Max;
    }

    /// <summary>
    /// UDP broadcast discovery on the local network (works on a phone hotspot subnet). Players can
    /// also join by typing the host's address and the room code, which is the fallback when broadcast is blocked.
    /// </summary>
    public static class HotspotDiscovery
    {
        private const string Magic = "TPROOM1";

        public static string Encode(RoomAdvert a) =>
            string.Join("|", Magic, a.RoomCode, Uri.EscapeDataString(a.HostName), a.Port.ToString(CultureInfo.InvariantCulture),
                a.Seated.ToString(CultureInfo.InvariantCulture), a.Max.ToString(CultureInfo.InvariantCulture));

        public static bool TryDecode(string text, string sourceAddress, out RoomAdvert advert)
        {
            advert = null;
            var f = text.Split('|');
            if (f.Length != 6 || f[0] != Magic) return false;
            if (!int.TryParse(f[3], NumberStyles.Integer, CultureInfo.InvariantCulture, out int port)) return false;
            if (!int.TryParse(f[4], NumberStyles.Integer, CultureInfo.InvariantCulture, out int seated)) return false;
            if (!int.TryParse(f[5], NumberStyles.Integer, CultureInfo.InvariantCulture, out int max)) return false;
            advert = new RoomAdvert
            {
                RoomCode = f[1], HostName = Uri.UnescapeDataString(f[2]), HostAddress = sourceAddress,
                Port = port, Seated = seated, Max = max,
            };
            return true;
        }

        /// <summary>Sends one advert to the broadcast address. Call about once a second from the host.</summary>
        public static void Broadcast(UdpClient udp, RoomAdvert advert, int discoveryPort, IPAddress target = null)
        {
            var bytes = Encoding.UTF8.GetBytes(Encode(advert));
            udp.Send(bytes, bytes.Length, new IPEndPoint(target ?? IPAddress.Broadcast, discoveryPort));
        }

        /// <summary>Listens for adverts until the timeout. Returns the rooms heard.</summary>
        public static RoomAdvert[] Listen(int discoveryPort, int timeoutMs)
        {
            var found = new System.Collections.Generic.Dictionary<string, RoomAdvert>();
            using (var udp = new UdpClient(new IPEndPoint(IPAddress.Any, discoveryPort)))
            {
                udp.Client.ReceiveTimeout = 250;
                var end = DateTime.UtcNow.AddMilliseconds(timeoutMs);
                while (DateTime.UtcNow < end)
                {
                    try
                    {
                        var remote = new IPEndPoint(IPAddress.Any, 0);
                        var data = udp.Receive(ref remote);
                        if (TryDecode(Encoding.UTF8.GetString(data), remote.Address.ToString(), out var advert))
                            found[advert.HostAddress + ":" + advert.Port] = advert;
                    }
                    catch (SocketException) { /* timeout tick */ }
                }
            }
            var list = new System.Collections.Generic.List<RoomAdvert>(found.Values);
            return list.ToArray();
        }
    }
}
