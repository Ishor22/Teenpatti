using System.Collections.Generic;
using System.Linq;

namespace TeenPatti.Core
{
    /// <summary>
    /// Engine-free picture of a table as one viewer sees it. Every mode (practice, hotspot, online)
    /// converts its own state into this, and the single table screen renders it.
    /// </summary>
    public sealed class TableSnapshot
    {
        public string ViewerId = "";
        public TablePhase Phase;
        public int Version;
        public int RoundNumber;
        public long Pot;
        public long Stake;
        public long MaxStake;
        public long Boot;
        public int TurnSeat = -1;
        public int Dealer;
        public List<SnapshotSeat> Seats = new List<SnapshotSeat>();
        public List<ActionType> AllowedActions = new List<ActionType>();
        public RoundResult LastResult;

        public SnapshotSeat SeatOf(string playerId) => Seats.FirstOrDefault(s => s.PlayerId == playerId);
    }

    public sealed class SnapshotSeat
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
        /// <summary>Own cards once seen, or revealed showdown cards. Null otherwise.</summary>
        public List<Card> Cards;
    }

    public static class TableSnapshotBuilder
    {
        /// <summary>From the authoritative table (practice mode, or the host of a hotspot room).</summary>
        public static TableSnapshot From(TableView view, string viewerId)
        {
            var snapshot = new TableSnapshot
            {
                ViewerId = viewerId ?? "",
                Phase = view.Phase,
                Version = view.Version,
                RoundNumber = view.RoundNumber,
                Pot = view.Pot,
                Stake = view.Stake,
                MaxStake = view.MaxStake,
                Boot = view.Boot,
                TurnSeat = view.TurnSeat,
                Dealer = view.Dealer,
                AllowedActions = new List<ActionType>(view.AllowedActions),
                LastResult = view.LastResult,
            };
            foreach (var s in view.Seats)
            {
                if (s == null) continue;
                snapshot.Seats.Add(new SnapshotSeat
                {
                    Index = s.Index,
                    PlayerId = s.PlayerId,
                    DisplayName = s.DisplayName,
                    IsBot = s.IsBot,
                    Chips = s.Chips,
                    Packed = s.Status == SeatStatus.Packed,
                    Seen = s.Seen,
                    Contributed = s.Contributed,
                    CardCount = s.CardCount,
                    Cards = s.Cards,
                });
            }
            return snapshot;
        }
    }
}
