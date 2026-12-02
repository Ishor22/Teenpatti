using System.Collections.Generic;
using System.Linq;
using Newtonsoft.Json.Linq;
using TeenPatti.Core;

namespace TeenPatti.Online
{
    /// <summary>
    /// Turns the server's table view (JSON from match.state) into the shared snapshot. The server sends
    /// only what this viewer may see; this parser does not add anything that was not sent.
    /// </summary>
    public static class OnlineSnapshotParser
    {
        public static TableSnapshot Parse(JObject view, string viewerId)
        {
            var snap = new TableSnapshot
            {
                ViewerId = viewerId ?? "",
                Phase = ParsePhase((string)view["phase"]),
                Version = (int)view["version"],
                RoundNumber = (int)view["roundNumber"],
                Boot = (long)view["boot"],
                Stake = (long)view["stake"],
                MaxStake = (long)view["maxStake"],
                Pot = (long)view["pot"],
                Dealer = (int?)view["dealer"] ?? 0,
                TurnSeat = view["turnSeat"] == null || view["turnSeat"].Type == JTokenType.Null ? -1 : (int)view["turnSeat"],
                AllowedActions = ((JArray)view["allowedActions"] ?? new JArray())
                    .Select(t => ParseAction((string)t))
                    .Where(a => a.HasValue)
                    .Select(a => a.Value)
                    .ToList(),
            };

            foreach (var token in (JArray)view["seats"])
            {
                if (token.Type != JTokenType.Object) continue;
                var s = (JObject)token;
                snap.Seats.Add(new SnapshotSeat
                {
                    Index = (int)s["index"],
                    PlayerId = (string)s["playerId"] ?? "",
                    DisplayName = (string)s["displayName"] ?? "",
                    IsBot = (bool?)s["isBot"] ?? false,
                    Chips = (long)s["chips"],
                    Packed = (string)s["status"] == "packed",
                    Seen = (bool?)s["seen"] ?? false,
                    Contributed = (long)s["contributed"],
                    CardCount = (int)s["cardCount"],
                    Cards = ParseCards(s["cards"] as JArray),
                });
            }

            if (view["lastResult"] is JObject result)
            {
                snap.LastResult = new RoundResult
                {
                    RoundNumber = (int?)result["roundNumber"] ?? 0,
                    Pot = (long?)result["pot"] ?? 0,
                    Reason = (string)result["reason"] == "SHOW" ? RoundEndReason.Show : RoundEndReason.LastOneStanding,
                };
                foreach (var w in (JArray)(result["winners"] ?? new JArray()))
                    snap.LastResult.Winners.Add(new RoundWinner
                    {
                        Seat = (int)w["seat"], PlayerId = (string)w["playerId"] ?? "", Share = (long)w["share"],
                    });
            }
            return snap;
        }

        private static List<Card> ParseCards(JArray array)
        {
            if (array == null) return null;
            return array.Select(c => new Card((int)c["rank"], (int)c["suit"])).ToList();
        }

        public static TablePhase ParsePhase(string phase) => phase switch
        {
            "playing" => TablePhase.Playing,
            "roundOver" => TablePhase.RoundOver,
            "matchOver" => TablePhase.MatchOver,
            _ => TablePhase.Waiting,
        };

        public static ActionType? ParseAction(string name) => name switch
        {
            "seen" => ActionType.Seen,
            "chaal" => ActionType.Chaal,
            "raise" => ActionType.Raise,
            "pack" => ActionType.Pack,
            "show" => ActionType.Show,
            _ => (ActionType?)null,
        };
    }
}
