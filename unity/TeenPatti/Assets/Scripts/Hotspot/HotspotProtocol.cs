using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using TeenPatti.Core;

namespace TeenPatti.Hotspot
{
    /// <summary>
    /// Line protocol for local (hotspot) play. One message per line, fields separated by '|'.
    /// Free text is percent-encoded so it can never break the framing.
    ///
    /// Client -> Host:
    ///   JOIN|roomCode|playerId|token|name
    ///   PING|playerId
    ///   ACT|playerId|actionId|expectedVersion|type|amount
    ///   LEAVE|playerId
    /// Host -> Client:
    ///   WELCOME|playerId
    ///   REJECT|code|message
    ///   PONG
    ///   ACK|actionId|ok|error|duplicate
    ///   STATE|version|phase|round|boot|stake|maxStake|pot|dealer|turnSeat   (snapshot start)
    ///   SEAT|index|playerId|name|isBot|chips|status|seen|contributed|cardCount|cards
    ///   ALLOW|action,action,...
    ///   RESULT|round|pot|reason
    ///   WIN|seat|playerId|share
    ///   REVEAL|seat|playerId|category|cards
    ///   END|version                                                          (snapshot end; apply atomically)
    /// </summary>
    public static class HotspotProtocol
    {
        public const int MaxLineLength = 1024;
        public const char Sep = '|';

        public static string Escape(string s) => Uri.EscapeDataString(s ?? "");
        public static string Unescape(string s) => Uri.UnescapeDataString(s ?? "");

        public static string Join(params string[] fields) => string.Join(Sep.ToString(), fields);

        public static string[] Split(string line) => line.Split(Sep);

        public static string CardList(IEnumerable<Card> cards)
        {
            if (cards == null) return "-";
            var list = cards.Select(c => c.ToString()).ToList();
            return list.Count == 0 ? "-" : string.Join(",", list);
        }

        public static List<Card> ParseCards(string field)
        {
            var result = new List<Card>();
            if (string.IsNullOrEmpty(field) || field == "-") return result;
            foreach (var token in field.Split(','))
            {
                if (token.Length < 2) throw new FormatException("bad card " + token);
                char suitChar = token[token.Length - 1];
                string rankPart = token.Substring(0, token.Length - 1);
                int rank = rankPart switch { "J" => 11, "Q" => 12, "K" => 13, "A" => 14, _ => int.Parse(rankPart, CultureInfo.InvariantCulture) };
                int suit = suitChar switch { 'S' => 0, 'H' => 1, 'D' => 2, 'C' => 3, _ => throw new FormatException("bad suit") };
                result.Add(new Card(rank, suit));
            }
            return result;
        }

        public static string ActionName(ActionType t) => t switch
        {
            ActionType.Seen => "seen",
            ActionType.Chaal => "chaal",
            ActionType.Raise => "raise",
            ActionType.Pack => "pack",
            ActionType.Show => "show",
            _ => throw new ArgumentOutOfRangeException(nameof(t)),
        };

        public static bool TryParseAction(string name, out ActionType type)
        {
            switch (name)
            {
                case "seen": type = ActionType.Seen; return true;
                case "chaal": type = ActionType.Chaal; return true;
                case "raise": type = ActionType.Raise; return true;
                case "pack": type = ActionType.Pack; return true;
                case "show": type = ActionType.Show; return true;
                default: type = default; return false;
            }
        }

        /// <summary>Encodes what one viewer is allowed to know, as a list of lines.</summary>
        public static List<string> EncodeView(TableView view)
        {
            var lines = new List<string>();
            lines.Add(Join("STATE", view.Version.ToString(), view.Phase.ToString(), view.RoundNumber.ToString(),
                view.Boot.ToString(), view.Stake.ToString(), view.MaxStake.ToString(), view.Pot.ToString(),
                view.Dealer.ToString(), view.TurnSeat.ToString()));
            foreach (var s in view.Seats)
            {
                if (s == null) continue;
                lines.Add(Join("SEAT", s.Index.ToString(), Escape(s.PlayerId), Escape(s.DisplayName),
                    s.IsBot ? "1" : "0", s.Chips.ToString(), s.Status == SeatStatus.Active ? "A" : "P",
                    s.Seen ? "1" : "0", s.Contributed.ToString(), s.CardCount.ToString(), CardList(s.Cards)));
            }
            lines.Add(Join("ALLOW", view.AllowedActions.Count == 0 ? "-" : string.Join(",", view.AllowedActions.Select(ActionName))));
            if (view.LastResult != null)
            {
                var r = view.LastResult;
                lines.Add(Join("RESULT", r.RoundNumber.ToString(), r.Pot.ToString(), r.Reason.ToString()));
                foreach (var w in r.Winners) lines.Add(Join("WIN", w.Seat.ToString(), Escape(w.PlayerId), w.Share.ToString()));
                foreach (var rv in r.Revealed)
                    lines.Add(Join("REVEAL", rv.Seat.ToString(), Escape(rv.PlayerId), rv.Hand.Category.ToString(), CardList(rv.Cards)));
            }
            lines.Add(Join("END", view.Version.ToString()));
            return lines;
        }
    }

    /// <summary>What a client knows about the table, built only from snapshots the host sent.</summary>
    public sealed class ClientTableState
    {
        public int Version = -1;
        public TablePhase Phase = TablePhase.Waiting;
        public int RoundNumber;
        public long Boot, Stake, MaxStake, Pot;
        public int Dealer, TurnSeat = -1;
        public List<ClientSeat> Seats = new List<ClientSeat>();
        public List<ActionType> AllowedActions = new List<ActionType>();
        public string ResultReason;
        public long ResultPot;
        public List<(int Seat, string PlayerId, long Share)> Winners = new List<(int, string, long)>();
        public List<(int Seat, string PlayerId, HandCategory Category, List<Card> Cards)> Reveals =
            new List<(int, string, HandCategory, List<Card>)>();
    }

    public sealed class ClientSeat
    {
        public int Index;
        public string PlayerId = "";
        public string DisplayName = "";
        public bool IsBot;
        public long Chips;
        public bool Packed;
        public bool Seen;
        public long Contributed;
        public int CardCount;
        public List<Card> Cards = new List<Card>();
    }

    /// <summary>Applies a complete snapshot (STATE ... END) atomically. Partial snapshots are discarded.</summary>
    public sealed class SnapshotReader
    {
        private ClientTableState _pending;

        public bool TryApply(string line, ClientTableState target)
        {
            var f = HotspotProtocol.Split(line);
            switch (f[0])
            {
                case "STATE":
                    _pending = new ClientTableState
                    {
                        Version = int.Parse(f[1], CultureInfo.InvariantCulture),
                        Phase = Enum.Parse<TablePhase>(f[2]),
                        RoundNumber = int.Parse(f[3], CultureInfo.InvariantCulture),
                        Boot = long.Parse(f[4], CultureInfo.InvariantCulture),
                        Stake = long.Parse(f[5], CultureInfo.InvariantCulture),
                        MaxStake = long.Parse(f[6], CultureInfo.InvariantCulture),
                        Pot = long.Parse(f[7], CultureInfo.InvariantCulture),
                        Dealer = int.Parse(f[8], CultureInfo.InvariantCulture),
                        TurnSeat = int.Parse(f[9], CultureInfo.InvariantCulture),
                    };
                    return false;
                case "SEAT" when _pending != null:
                    _pending.Seats.Add(new ClientSeat
                    {
                        Index = int.Parse(f[1], CultureInfo.InvariantCulture),
                        PlayerId = HotspotProtocol.Unescape(f[2]),
                        DisplayName = HotspotProtocol.Unescape(f[3]),
                        IsBot = f[4] == "1",
                        Chips = long.Parse(f[5], CultureInfo.InvariantCulture),
                        Packed = f[6] == "P",
                        Seen = f[7] == "1",
                        Contributed = long.Parse(f[8], CultureInfo.InvariantCulture),
                        CardCount = int.Parse(f[9], CultureInfo.InvariantCulture),
                        Cards = HotspotProtocol.ParseCards(f[10]),
                    });
                    return false;
                case "ALLOW" when _pending != null:
                    if (f[1] != "-")
                        foreach (var name in f[1].Split(','))
                            if (HotspotProtocol.TryParseAction(name, out var t)) _pending.AllowedActions.Add(t);
                    return false;
                case "RESULT" when _pending != null:
                    _pending.ResultReason = f[3];
                    _pending.ResultPot = long.Parse(f[2], CultureInfo.InvariantCulture);
                    return false;
                case "WIN" when _pending != null:
                    _pending.Winners.Add((int.Parse(f[1], CultureInfo.InvariantCulture), HotspotProtocol.Unescape(f[2]), long.Parse(f[3], CultureInfo.InvariantCulture)));
                    return false;
                case "REVEAL" when _pending != null:
                    _pending.Reveals.Add((int.Parse(f[1], CultureInfo.InvariantCulture), HotspotProtocol.Unescape(f[2]),
                        Enum.Parse<HandCategory>(f[3]), HotspotProtocol.ParseCards(f[4])));
                    return false;
                case "END" when _pending != null:
                    if (int.Parse(f[1], CultureInfo.InvariantCulture) != _pending.Version) { _pending = null; return false; }
                    CopyInto(_pending, target);
                    _pending = null;
                    return true;
                default:
                    return false;
            }
        }

        private static void CopyInto(ClientTableState src, ClientTableState dst)
        {
            dst.Version = src.Version;
            dst.Phase = src.Phase;
            dst.RoundNumber = src.RoundNumber;
            dst.Boot = src.Boot;
            dst.Stake = src.Stake;
            dst.MaxStake = src.MaxStake;
            dst.Pot = src.Pot;
            dst.Dealer = src.Dealer;
            dst.TurnSeat = src.TurnSeat;
            dst.Seats = src.Seats;
            dst.AllowedActions = src.AllowedActions;
            dst.ResultReason = src.ResultReason;
            dst.ResultPot = src.ResultPot;
            dst.Winners = src.Winners;
            dst.Reveals = src.Reveals;
        }
    }
}
