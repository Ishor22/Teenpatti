using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using TeenPatti.Core;

namespace TeenPatti.Hotspot
{
    /// <summary>Converts the hotspot client's table knowledge into the shared snapshot the screen renders.</summary>
    public static class HotspotSnapshot
    {
        public static TableSnapshot From(ClientTableState state, string viewerId)
        {
            var snap = new TableSnapshot
            {
                ViewerId = viewerId ?? "",
                Phase = state.Phase,
                Version = state.Version,
                RoundNumber = state.RoundNumber,
                Pot = state.Pot,
                Stake = state.Stake,
                MaxStake = state.MaxStake,
                Boot = state.Boot,
                TurnSeat = state.TurnSeat,
                Dealer = state.Dealer,
                AllowedActions = new List<ActionType>(state.AllowedActions),
            };
            foreach (var s in state.Seats)
            {
                snap.Seats.Add(new SnapshotSeat
                {
                    Index = s.Index,
                    PlayerId = s.PlayerId,
                    DisplayName = s.DisplayName,
                    IsBot = s.IsBot,
                    Chips = s.Chips,
                    Packed = s.Packed,
                    Seen = s.Seen,
                    Contributed = s.Contributed,
                    CardCount = s.CardCount,
                    Cards = s.Cards.Count > 0 ? s.Cards : null,
                });
            }
            return snap;
        }

        /// <summary>
        /// IPv4 addresses this device can be reached on. Used to show the host address to other players.
        /// Returns an empty list when there is no usable network: the UI must then say so, not pretend.
        /// </summary>
        public static List<string> LocalIPv4Addresses()
        {
            var result = new List<string>();
            try
            {
                foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
                {
                    if (ni.OperationalStatus != OperationalStatus.Up) continue;
                    if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                    foreach (var addr in ni.GetIPProperties().UnicastAddresses)
                    {
                        if (addr.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                        if (IPAddress.IsLoopback(addr.Address)) continue;
                        result.Add(addr.Address.ToString());
                    }
                }
            }
            catch (System.Exception)
            {
                // Some Android versions restrict interface enumeration; the caller shows a clear error.
            }
            return result.Distinct().OrderBy(a => a.StartsWith("192.168.") ? 0 : 1).ToList();
        }
    }
}
