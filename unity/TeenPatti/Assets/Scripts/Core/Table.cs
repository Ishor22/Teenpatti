using System;
using System.Collections.Generic;
using System.Linq;

namespace TeenPatti.Core
{
    public enum SeatStatus { Active, Packed }
    public enum ActionType { Seen, Chaal, Raise, Pack, Show }
    public enum TablePhase { Waiting, Playing, RoundOver, MatchOver }
    public enum RoundEndReason { LastOneStanding, Show }

    public enum ActionError
    {
        None,
        GameNotPlaying,
        NotSeated,
        NotYourTurn,
        PlayerPacked,
        AlreadySeen,
        InsufficientChips,
        InvalidRaise,
        ShowNotAllowed,
        VersionMismatch,
        InvalidAction,
    }

    public sealed class TableConfig
    {
        public long Boot;
        public long MaxStake;
        public int MaxSeats = 5;
    }

    public readonly struct GameAction
    {
        public readonly ActionType Type;
        /// <summary>Only used by Raise: the new stake unit.</summary>
        public readonly long Amount;

        public GameAction(ActionType type, long amount = 0)
        {
            Type = type;
            Amount = amount;
        }
    }

    public readonly struct ActionResult
    {
        public readonly bool Ok;
        public readonly bool Duplicate;
        public readonly ActionError Error;

        public ActionResult(bool ok, bool duplicate = false, ActionError error = ActionError.None)
        {
            Ok = ok;
            Duplicate = duplicate;
            Error = error;
        }
    }

    public sealed class Seat
    {
        public int Index;
        public string PlayerId = "";
        public string DisplayName = "";
        public bool IsBot;
        public long Chips;
        public SeatStatus Status;
        public bool Seen;
        /// <summary>Chips this player put into the pot this round (boot included).</summary>
        public long Contributed;
        public List<Card> Cards = new List<Card>();
    }

    public sealed class RoundWinner
    {
        public int Seat;
        public string PlayerId = "";
        public long Share;
    }

    public sealed class RevealedHand
    {
        public int Seat;
        public string PlayerId = "";
        public List<Card> Cards = new List<Card>();
        public HandValue Hand;
    }

    public sealed class RoundResult
    {
        public int RoundNumber;
        public long Pot;
        public List<RoundWinner> Winners = new List<RoundWinner>();
        /// <summary>Hands revealed at a showdown. Empty when the round ended by packing.</summary>
        public List<RevealedHand> Revealed = new List<RevealedHand>();
        public RoundEndReason Reason;
    }

    public sealed class SeatView
    {
        public int Index;
        public string PlayerId = "";
        public string DisplayName = "";
        public bool IsBot;
        public long Chips;
        public SeatStatus Status;
        public bool Seen;
        public long Contributed;
        public int CardCount;
        /// <summary>Only set for the viewer's own seat once seen, or for revealed showdown hands. Otherwise null.</summary>
        public List<Card> Cards;
    }

    public sealed class TableView
    {
        public TablePhase Phase;
        public int Version;
        public int RoundNumber;
        public long Boot;
        public long Stake;
        public long MaxStake;
        public long Pot;
        public int Dealer;
        /// <summary>Seat whose turn it is, or -1.</summary>
        public int TurnSeat;
        public SeatView[] Seats;
        public RoundResult LastResult;
        public List<ActionType> AllowedActions = new List<ActionType>();
    }

    /// <summary>
    /// Authoritative Teen Patti table: pure state machine with no timers or I/O. Mirrors
    /// backend/src/game/table.ts. On a phone in Hotspot mode the host device runs this.
    /// </summary>
    public sealed class Table
    {
        public readonly TableConfig Config;
        public readonly Seat[] Seats;
        public TablePhase Phase { get; private set; } = TablePhase.Waiting;
        public int Version { get; private set; }
        public int RoundNumber { get; private set; }
        public int Dealer { get; private set; }
        /// <summary>Seat index whose turn it is, or -1.</summary>
        public int TurnSeat { get; private set; } = -1;
        public long Stake { get; private set; }
        public long Pot { get; private set; }
        public RoundResult LastResult { get; private set; }
        /// <summary>Chips of players who left the table. Kept so no chips ever vanish.</summary>
        public readonly Dictionary<string, long> Departed = new Dictionary<string, long>();
        /// <summary>Sum of every buy-in ever seated. Chips in play must always equal this.</summary>
        public long TotalBuyIns { get; private set; }

        private readonly IRandom _random;
        private readonly HashSet<string> _processedActions = new HashSet<string>();

        public Table(TableConfig config, IRandom random)
        {
            if (config.Boot <= 0) throw new ArgumentException("boot must be positive");
            if (config.MaxStake < config.Boot) throw new ArgumentException("maxStake must be >= boot");
            if (config.MaxSeats < 2 || config.MaxSeats > 5) throw new ArgumentException("maxSeats must be 2..5");
            Config = config;
            Seats = new Seat[config.MaxSeats];
            Stake = config.Boot;
            _random = random ?? throw new ArgumentNullException(nameof(random));
        }

        // ---------- seating ----------

        public int AddPlayer(string playerId, string displayName, long chips, bool isBot = false)
        {
            if (Phase == TablePhase.Playing) throw new InvalidOperationException("Cannot seat players during a round");
            if (chips < 0) throw new ArgumentException("chips must be non-negative");
            if (Seats.Any(s => s != null && s.PlayerId == playerId)) throw new InvalidOperationException("Player already seated");
            int index = Array.FindIndex(Seats, s => s == null);
            if (index < 0) throw new InvalidOperationException("Table is full");
            Seats[index] = new Seat
            {
                Index = index, PlayerId = playerId, DisplayName = displayName, IsBot = isBot,
                Chips = chips, Status = SeatStatus.Active,
            };
            TotalBuyIns += chips;
            Version++;
            return index;
        }

        public void RemovePlayer(string playerId)
        {
            if (Phase == TablePhase.Playing) throw new InvalidOperationException("Cannot unseat during a round; pack first");
            int i = Array.FindIndex(Seats, s => s != null && s.PlayerId == playerId);
            if (i >= 0)
            {
                Departed[Seats[i].PlayerId] = Seats[i].Chips;
                Seats[i] = null;
            }
            Version++;
        }

        public Seat SeatOf(string playerId) => Seats.FirstOrDefault(s => s != null && s.PlayerId == playerId);

        public int SeatedCount() => Seats.Count(s => s != null);

        // ---------- round lifecycle ----------

        public void StartRound()
        {
            if (Phase == TablePhase.Playing) throw new InvalidOperationException("A round is already in progress");
            int funded = Seats.Count(s => s != null && s.Chips >= Config.Boot);
            if (funded < 2) throw new InvalidOperationException("At least two funded players are required");

            foreach (var seat in Seats)
                if (seat != null && seat.Chips < Config.Boot) seat.Status = SeatStatus.Packed;

            RoundNumber++;
            Pot = 0;
            Stake = Config.Boot;
            LastResult = null;
            _processedActions.Clear();

            var deck = Deck.Shuffle(Deck.CreateStandard(), _random);
            int cursor = 0;
            foreach (var seat in Seats)
            {
                if (seat == null) continue;
                seat.Seen = false;
                seat.Contributed = 0;
                seat.Cards = new List<Card>();
                if (seat.Chips < Config.Boot) continue;
                seat.Status = SeatStatus.Active;
                seat.Chips -= Config.Boot;
                seat.Contributed = Config.Boot;
                Pot += Config.Boot;
                seat.Cards.Add(deck[cursor]);
                seat.Cards.Add(deck[cursor + 1]);
                seat.Cards.Add(deck[cursor + 2]);
                cursor += 3;
            }

            Phase = TablePhase.Playing;
            TurnSeat = NextActiveSeat(Dealer);
            Version++;
            AssertChipConservation();
        }

        public ActionResult ApplyAction(string playerId, GameAction action, string actionId, int? expectedVersion = null)
        {
            if (_processedActions.Contains(actionId)) return new ActionResult(true, duplicate: true);
            if (Phase != TablePhase.Playing) return Fail(ActionError.GameNotPlaying);
            if (expectedVersion.HasValue && expectedVersion.Value != Version) return Fail(ActionError.VersionMismatch);

            var seat = SeatOf(playerId);
            if (seat == null) return Fail(ActionError.NotSeated);
            if (seat.Status == SeatStatus.Packed) return Fail(ActionError.PlayerPacked);

            if (action.Type == ActionType.Seen)
            {
                if (seat.Seen) return Fail(ActionError.AlreadySeen);
                seat.Seen = true;
                Version++;
                _processedActions.Add(actionId);
                return new ActionResult(true);
            }

            if (TurnSeat != seat.Index) return Fail(ActionError.NotYourTurn);

            ActionResult result;
            switch (action.Type)
            {
                case ActionType.Chaal:
                    result = PayAndAdvance(seat, ChaalCost(seat, Stake));
                    break;
                case ActionType.Raise:
                    result = Raise(seat, action.Amount);
                    break;
                case ActionType.Pack:
                    seat.Status = SeatStatus.Packed;
                    AfterAction();
                    result = new ActionResult(true);
                    break;
                case ActionType.Show:
                    result = Show(seat);
                    break;
                default:
                    return Fail(ActionError.InvalidAction);
            }

            if (result.Ok) _processedActions.Add(actionId);
            AssertChipConservation();
            return result;
        }

        public void NextRound()
        {
            if (Phase != TablePhase.RoundOver) throw new InvalidOperationException("Round is not finished");
            // Players who cannot cover the boot leave the table; their chips are kept as departed.
            for (int i = 0; i < Seats.Length; i++)
            {
                var seat = Seats[i];
                if (seat != null && seat.Chips < Config.Boot)
                {
                    Departed[seat.PlayerId] = seat.Chips;
                    Seats[i] = null;
                }
            }
            if (SeatedCount() < 2)
            {
                Phase = TablePhase.MatchOver;
                Version++;
                return;
            }
            Dealer = NextSeatWithChips(Dealer);
            Phase = TablePhase.Waiting;
            Version++;
        }

        /// <summary>A player's stack for settlement: their seat if still seated, otherwise what they left with.</summary>
        public long FinalChips(string playerId)
        {
            var seat = SeatOf(playerId);
            if (seat != null) return seat.Chips;
            return Departed.TryGetValue(playerId, out long gone) ? gone : 0;
        }

        public long TotalChipsInPlay()
        {
            long onSeats = Seats.Where(s => s != null).Sum(s => s.Chips);
            long gone = Departed.Values.Sum();
            return onSeats + Pot + gone;
        }

        // ---------- views ----------

        public TableView ViewFor(string viewerId)
        {
            var seats = new SeatView[Seats.Length];
            for (int i = 0; i < Seats.Length; i++)
            {
                var seat = Seats[i];
                if (seat == null) continue;
                var view = new SeatView
                {
                    Index = seat.Index, PlayerId = seat.PlayerId, DisplayName = seat.DisplayName, IsBot = seat.IsBot,
                    Chips = seat.Chips, Status = seat.Status, Seen = seat.Seen, Contributed = seat.Contributed,
                    CardCount = seat.Cards.Count,
                };
                if (viewerId != null && viewerId == seat.PlayerId && seat.Seen) view.Cards = new List<Card>(seat.Cards);
                if (LastResult != null && LastResult.Revealed.Any(r => r.Seat == seat.Index))
                    view.Cards = new List<Card>(seat.Cards);
                seats[i] = view;
            }

            var viewer = viewerId == null ? null : SeatOf(viewerId);
            return new TableView
            {
                Phase = Phase,
                Version = Version,
                RoundNumber = RoundNumber,
                Boot = Config.Boot,
                Stake = Stake,
                MaxStake = Config.MaxStake,
                Pot = Pot,
                Dealer = Dealer,
                TurnSeat = Phase == TablePhase.Playing ? TurnSeat : -1,
                Seats = seats,
                LastResult = LastResult,
                AllowedActions = viewer == null ? new List<ActionType>() : AllowedActionsFor(viewer),
            };
        }

        // ---------- internals ----------

        private ActionResult Fail(ActionError error) => new ActionResult(false, error: error);

        private List<ActionType> AllowedActionsFor(Seat seat)
        {
            var actions = new List<ActionType>();
            if (Phase != TablePhase.Playing || seat.Status == SeatStatus.Packed) return actions;
            if (!seat.Seen) actions.Add(ActionType.Seen);
            if (TurnSeat == seat.Index)
            {
                actions.Add(ActionType.Chaal);
                actions.Add(ActionType.Pack);
                if (seat.Chips >= Stake * (seat.Seen ? 2 : 1) && Stake < Config.MaxStake) actions.Add(ActionType.Raise);
                if (ActiveSeats().Count == 2 && seat.Chips >= ChaalCost(seat, Stake)) actions.Add(ActionType.Show);
            }
            return actions;
        }

        private static long ChaalCost(Seat seat, long stake) => seat.Seen ? stake * 2 : stake;

        private ActionResult PayAndAdvance(Seat seat, long amount)
        {
            if (seat.Chips < amount) return Fail(ActionError.InsufficientChips);
            seat.Chips -= amount;
            seat.Contributed += amount;
            Pot += amount;
            AfterAction();
            return new ActionResult(true);
        }

        private ActionResult Raise(Seat seat, long amount)
        {
            if (amount <= Stake || amount > Config.MaxStake) return Fail(ActionError.InvalidRaise);
            long cost = ChaalCost(seat, amount);
            if (seat.Chips < cost) return Fail(ActionError.InsufficientChips);
            Stake = amount;
            return PayAndAdvance(seat, cost);
        }

        private ActionResult Show(Seat seat)
        {
            var active = ActiveSeats();
            if (active.Count != 2) return Fail(ActionError.ShowNotAllowed);
            long cost = ChaalCost(seat, Stake);
            if (seat.Chips < cost) return Fail(ActionError.InsufficientChips);
            seat.Chips -= cost;
            seat.Contributed += cost;
            Pot += cost;
            FinishShowdown(active);
            return new ActionResult(true);
        }

        private void AfterAction()
        {
            Version++;
            var active = ActiveSeats();
            if (active.Count == 1)
            {
                FinishLastStanding(active[0]);
                return;
            }
            TurnSeat = NextActiveSeat(TurnSeat >= 0 ? TurnSeat : Dealer);
        }

        private void FinishLastStanding(Seat winner)
        {
            long share = Pot;
            winner.Chips += share;
            LastResult = new RoundResult
            {
                RoundNumber = RoundNumber,
                Pot = share,
                Reason = RoundEndReason.LastOneStanding,
            };
            LastResult.Winners.Add(new RoundWinner { Seat = winner.Index, PlayerId = winner.PlayerId, Share = share });
            Pot = 0;
            EndRound();
        }

        private void FinishShowdown(List<Seat> participants)
        {
            var evaluated = participants.Select(s => (Seat: s, Hand: HandEvaluator.Evaluate(s.Cards))).ToList();
            var best = evaluated[0];
            foreach (var entry in evaluated.Skip(1))
                if (HandEvaluator.Compare(entry.Hand, best.Hand) > 0) best = entry;

            var winners = evaluated
                .Where(e => HandEvaluator.Compare(e.Hand, best.Hand) == 0)
                .OrderBy(e => e.Seat.Index)
                .ToList();

            // Split evenly; any odd chips go to the earliest winner in seat order.
            long pot = Pot;
            long baseShare = pot / winners.Count;
            long remainder = pot - baseShare * winners.Count;

            var result = new RoundResult { RoundNumber = RoundNumber, Pot = pot, Reason = RoundEndReason.Show };
            foreach (var w in winners)
            {
                long share = baseShare + (remainder > 0 ? 1 : 0);
                if (remainder > 0) remainder--;
                w.Seat.Chips += share;
                result.Winners.Add(new RoundWinner { Seat = w.Seat.Index, PlayerId = w.Seat.PlayerId, Share = share });
            }
            foreach (var e in evaluated)
            {
                result.Revealed.Add(new RevealedHand
                {
                    Seat = e.Seat.Index, PlayerId = e.Seat.PlayerId, Cards = new List<Card>(e.Seat.Cards), Hand = e.Hand,
                });
            }
            LastResult = result;
            Pot = 0;
            EndRound();
        }

        private void EndRound()
        {
            Phase = TablePhase.RoundOver;
            TurnSeat = -1;
            Version++;
        }

        private List<Seat> ActiveSeats() =>
            Seats.Where(s => s != null && s.Status == SeatStatus.Active).ToList();

        private int NextActiveSeat(int from)
        {
            int n = Seats.Length;
            for (int step = 1; step <= n; step++)
            {
                int idx = (from + step) % n;
                var s = Seats[idx];
                if (s != null && s.Status == SeatStatus.Active) return idx;
            }
            throw new InvalidOperationException("No active seat to pass the turn to");
        }

        private int NextSeatWithChips(int from)
        {
            int n = Seats.Length;
            for (int step = 1; step <= n; step++)
            {
                int idx = (from + step) % n;
                if (Seats[idx] != null) return idx;
            }
            return from;
        }

        private void AssertChipConservation()
        {
            if (TotalChipsInPlay() != TotalBuyIns) throw new InvalidOperationException("Chip conservation violated");
            foreach (var s in Seats)
                if (s != null && s.Chips < 0) throw new InvalidOperationException("Negative chips");
        }
    }
}
