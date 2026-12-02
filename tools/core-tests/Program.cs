using System;
using System.Collections.Generic;
using System.Linq;
using TeenPatti.Core;

// Minimal dependency-free test runner (no NuGet needed). Exit code 1 on any failure.
internal static class Program
{
    private static int _passed, _failed;
    private static readonly List<string> _failures = new List<string>();

    private static void Check(bool condition, string message)
    {
        if (condition) { _passed++; return; }
        _failed++;
        _failures.Add(message);
    }

    private static void Eq<T>(T expected, T actual, string message)
    {
        Check(Equals(expected, actual), $"{message}: expected {expected}, got {actual}");
    }

    private static Card C(int rank, int suit = 0) => new Card(rank, suit);
    private static HandValue H(params Card[] cards) => HandEvaluator.Evaluate(cards);

    private static int Main(string[] args)
    {
        if (args.Length > 0 && args[0] == "--probe") { ProbeSteps(); return 0; }
        RankingTests();
        SequenceEdgeTests();
        DistributionTest();
        TableTests();
        ConservationTests();
        BotTests();
        HotspotTests();
        SnapshotTests();
        PracticeTests();

        Console.WriteLine($"Passed: {_passed}  Failed: {_failed}");
        foreach (var f in _failures) Console.WriteLine("  FAIL: " + f);
        return _failed == 0 ? 0 : 1;
    }

    // ---------- hand ranking ----------

    private static void RankingTests()
    {
        var trail = H(C(9, 0), C(9, 1), C(9, 2));
        var pure = H(C(5, 0), C(6, 0), C(7, 0));
        var seq = H(C(5, 0), C(6, 1), C(7, 2));
        var color = H(C(2, 3), C(9, 3), C(13, 3));
        var pair = H(C(4, 0), C(4, 1), C(14, 2));
        var high = H(C(2, 0), C(9, 1), C(13, 2));
        var order = new[] { high, pair, color, seq, pure, trail };
        for (int i = 1; i < order.Length; i++)
            Check(HandEvaluator.Compare(order[i], order[i - 1]) > 0, $"category {i} must beat {i - 1}");

        Check(HandEvaluator.Compare(H(C(14, 0), C(14, 1), C(14, 2)), H(C(13, 0), C(13, 1), C(13, 2))) > 0, "trail A beats trail K");
        Check(HandEvaluator.Compare(H(C(10, 0), C(10, 1), C(14, 2)), H(C(10, 2), C(10, 3), C(12, 0))) > 0, "pair AK beats pair AQ");
        Check(HandEvaluator.Compare(H(C(7, 0), C(8, 0), C(9, 0)), H(C(7, 0), C(8, 1), C(9, 2))) > 0, "pure sequence beats sequence");
        Eq(0, HandEvaluator.Compare(H(C(2, 0), C(9, 1), C(13, 2)), H(C(2, 3), C(9, 2), C(13, 1))), "identical strength ties");

        var pairUnordered = H(C(14, 0), C(5, 1), C(5, 2));
        Eq(HandCategory.Pair, pairUnordered.Category, "pair detected regardless of order");
        Eq(5, pairUnordered.Tiebreak[0], "pair rank first");
        Eq(14, pairUnordered.Tiebreak[1], "kicker second");

        ThrowsArg(() => HandEvaluator.Evaluate(new[] { C(2, 0), C(3, 0) }), "two cards rejected");
        ThrowsArg(() => HandEvaluator.Evaluate(new[] { C(2, 0), C(2, 0), C(3, 0) }), "duplicate cards rejected");
    }

    private static void SequenceEdgeTests()
    {
        var a23 = H(C(14, 0), C(2, 1), C(3, 2));
        Eq(HandCategory.Sequence, a23.Category, "A-2-3 is a sequence");
        Eq(3, a23.Tiebreak[0], "A-2-3 top card is 3");
        Check(HandEvaluator.Compare(H(C(2, 0), C(3, 1), C(4, 2)), a23) > 0, "2-3-4 beats A-2-3");

        var qka = H(C(12, 0), C(13, 1), C(14, 2));
        Eq(HandCategory.Sequence, qka.Category, "Q-K-A is a sequence");
        Eq(14, qka.Tiebreak[0], "Q-K-A top card is A");

        Eq(HandCategory.HighCard, H(C(13, 0), C(14, 1), C(2, 2)).Category, "K-A-2 does not wrap");
    }

    private static void DistributionTest()
    {
        var deck = Deck.CreateStandard();
        var counts = new Dictionary<HandCategory, int>();
        int total = 0;
        for (int i = 0; i < 52; i++)
            for (int j = i + 1; j < 52; j++)
                for (int k = j + 1; k < 52; k++)
                {
                    var v = HandEvaluator.Evaluate(new[] { deck[i], deck[j], deck[k] });
                    counts[v.Category] = counts.TryGetValue(v.Category, out int n) ? n + 1 : 1;
                    total++;
                }
        Eq(22100, total, "total three-card hands");
        Eq(52, counts[HandCategory.Trail], "trails");
        Eq(48, counts[HandCategory.PureSequence], "pure sequences");
        Eq(720, counts[HandCategory.Sequence], "sequences");
        Eq(1096, counts[HandCategory.Color], "colors");
        Eq(3744, counts[HandCategory.Pair], "pairs");
        Eq(16440, counts[HandCategory.HighCard], "high cards");
    }

    // ---------- table ----------

    private static Table NewTable(int seed, long boot = 10, long maxStake = 640) =>
        new Table(new TableConfig { Boot = boot, MaxStake = maxStake }, new SeededRandom(seed));

    private static void TableTests()
    {
        {
            var t = NewTable(1);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.AddPlayer("c", "C", 1000);
            t.StartRound();
            Eq(30L, t.Pot, "boot pot");
            foreach (var s in t.Seats.Where(s => s != null))
            {
                Eq(3, s.Cards.Count, "three cards");
                Eq(990L, s.Chips, "boot paid");
            }
            var cards = t.Seats.Where(s => s != null).SelectMany(s => s.Cards).Distinct().Count();
            Eq(9, cards, "dealt cards unique");
        }
        {
            var t = NewTable(3);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.StartRound();
            string first = t.Seats[t.TurnSeat].PlayerId;
            long before = t.Seats[t.TurnSeat].Chips;
            Check(t.ApplyAction(first, new GameAction(ActionType.Chaal), "x1", t.Version).Ok, "blind chaal ok");
            Eq(10L, before - t.SeatOf(first).Chips, "blind pays stake");
            string second = t.Seats.First(s => s != null && s.PlayerId != first).PlayerId;
            Check(t.ApplyAction(second, new GameAction(ActionType.Seen), "x2").Ok, "seen ok");
            long secondBefore = t.SeatOf(second).Chips;
            Check(t.ApplyAction(second, new GameAction(ActionType.Chaal), "x3").Ok, "seen chaal ok");
            Eq(20L, secondBefore - t.SeatOf(second).Chips, "seen pays double");
        }
        {
            var t = NewTable(5);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.StartRound();
            string other = t.Seats.First(s => s != null && s.Index != t.TurnSeat).PlayerId;
            Eq(ActionError.NotYourTurn, t.ApplyAction(other, new GameAction(ActionType.Chaal), "k").Error, "turn enforced");
            string mover = t.Seats[t.TurnSeat].PlayerId;
            t.ApplyAction(mover, new GameAction(ActionType.Chaal), "same");
            long pot = t.Pot;
            var replay = t.ApplyAction(mover, new GameAction(ActionType.Chaal), "same");
            Check(replay.Ok && replay.Duplicate, "duplicate id reported");
            Eq(pot, t.Pot, "duplicate does not charge again");
        }
        {
            var t = NewTable(6);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.StartRound();
            string mover = t.Seats[t.TurnSeat].PlayerId;
            Eq(ActionError.VersionMismatch, t.ApplyAction(mover, new GameAction(ActionType.Chaal), "v", t.Version - 1).Error, "stale version rejected");
        }
        {
            var t = NewTable(7, 10, 100);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.AddPlayer("c", "C", 1000);
            t.StartRound();
            string mover = t.Seats[t.TurnSeat].PlayerId;
            Eq(ActionError.InvalidRaise, t.ApplyAction(mover, new GameAction(ActionType.Raise, 10), "r1").Error, "raise must exceed stake");
            Eq(ActionError.InvalidRaise, t.ApplyAction(mover, new GameAction(ActionType.Raise, 101), "r2").Error, "raise capped");
            Check(t.ApplyAction(mover, new GameAction(ActionType.Raise, 40), "r3").Ok, "valid raise");
            Eq(40L, t.Stake, "stake updated");
            string next = t.Seats[t.TurnSeat].PlayerId;
            Check(t.ApplyAction(next, new GameAction(ActionType.Pack), "p1").Ok, "pack ok");
            Eq(ActionError.PlayerPacked, t.ApplyAction(next, new GameAction(ActionType.Chaal), "p2").Error, "packed cannot act");
        }
        {
            var t = NewTable(8);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.AddPlayer("c", "C", 1000);
            t.StartRound();
            long pot = t.Pot;
            int guard = 0;
            while (t.Phase == TablePhase.Playing && guard++ < 10)
            {
                string mover = t.Seats[t.TurnSeat].PlayerId;
                t.ApplyAction(mover, new GameAction(ActionType.Pack), "pk" + t.Version);
            }
            Eq(TablePhase.RoundOver, t.Phase, "round over after packing");
            Eq(RoundEndReason.LastOneStanding, t.LastResult.Reason, "last one standing");
            Eq(pot, t.LastResult.Pot, "pot awarded");
            Eq(0, t.LastResult.Revealed.Count, "no reveal when packed");
        }
        {
            var t = NewTable(11);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.StartRound();
            string mover = t.Seats[t.TurnSeat].PlayerId;
            Check(t.ApplyAction(mover, new GameAction(ActionType.Show), "s1").Ok, "show ok");
            Eq(TablePhase.RoundOver, t.Phase, "round over after show");
            Eq(2, t.LastResult.Revealed.Count, "both hands revealed");
            Eq(t.LastResult.Pot, t.LastResult.Winners.Sum(w => w.Share), "winnings equal pot");
            Eq(2000L, t.TotalChipsInPlay(), "conserved after showdown");
        }
        {
            var t = NewTable(12, 5, 100);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.StartRound();
            t.Seats[0].Cards = new List<Card> { C(9, 0), C(7, 1), C(2, 2) };
            t.Seats[1].Cards = new List<Card> { C(9, 2), C(7, 3), C(2, 0) };
            string mover = t.Seats[t.TurnSeat].PlayerId;
            Check(t.ApplyAction(mover, new GameAction(ActionType.Show), "tie").Ok, "tie show ok");
            Eq(15L, t.LastResult.Pot, "pot includes show call");
            Eq(2, t.LastResult.Winners.Count, "tie splits");
            Eq(15L, t.LastResult.Winners.Sum(w => w.Share), "tie shares sum to pot");
            Eq(2000L, t.TotalChipsInPlay(), "tie conserves chips");
        }
        {
            var t = NewTable(13);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.StartRound();
            var viewA = t.ViewFor("a");
            var aSeat = viewA.Seats.First(s => s != null && s.PlayerId == "a");
            var bSeat = viewA.Seats.First(s => s != null && s.PlayerId == "b");
            Check(aSeat.Cards == null, "blind player does not see own cards");
            Check(bSeat.Cards == null, "opponent cards hidden");
            Eq(3, bSeat.CardCount, "opponent card count visible");
            t.ApplyAction("a", new GameAction(ActionType.Seen), "see-a");
            Eq(3, t.ViewFor("a").Seats.First(s => s != null && s.PlayerId == "a").Cards.Count, "own cards after seen");
            Check(t.ViewFor("b").Seats.First(s => s != null && s.PlayerId == "a").Cards == null, "other viewer cannot see");
        }
        {
            var t = NewTable(14);
            t.AddPlayer("a", "A", 1000);
            t.AddPlayer("b", "B", 1000);
            t.StartRound();
            string mover = t.Seats[t.TurnSeat].PlayerId;
            string other = t.Seats.First(s => s != null && s.PlayerId != mover).PlayerId;
            Check(t.ViewFor(mover).AllowedActions.Contains(ActionType.Show), "show available heads-up on turn");
            Eq(1, t.ViewFor(other).AllowedActions.Count, "off-turn only seen");
        }
    }

    private static void ConservationTests()
    {
        for (int seed = 1; seed <= 200; seed++)
        {
            var t = new Table(new TableConfig { Boot = 5, MaxStake = 200 }, new SeededRandom(seed));
            for (int p = 0; p < 5; p++) t.AddPlayer("p" + p, "P" + p, 300);
            long start = t.TotalChipsInPlay();
            int guard = 0;
            t.StartRound();
            var pick = new Random(seed);
            while (t.Phase != TablePhase.MatchOver && guard++ < 2_000_000)
            {
                if (t.Phase == TablePhase.Playing)
                {
                    var seat = t.Seats[t.TurnSeat];
                    var actions = t.ViewFor(seat.PlayerId).AllowedActions;
                    var type = actions[pick.Next(actions.Count)];
                    long amount = type == ActionType.Raise ? Math.Min(t.Config.MaxStake, t.Stake + 5) : 0;
                    var res = t.ApplyAction(seat.PlayerId, new GameAction(type, amount), $"s{seed}-{guard}");
                    if (!res.Ok) t.ApplyAction(seat.PlayerId, new GameAction(ActionType.Pack), $"f{seed}-{guard}");
                    Eq(start, t.TotalChipsInPlay(), $"seed {seed} conserved");
                    foreach (var s in t.Seats) if (s != null) Check(s.Chips >= 0, "no negative stacks");
                }
                else if (t.Phase == TablePhase.RoundOver)
                {
                    t.NextRound();
                    if (t.Phase != TablePhase.MatchOver) t.StartRound();
                }
            }
            Eq(TablePhase.MatchOver, t.Phase, $"seed {seed} terminates");
            Eq(start, t.TotalChipsInPlay(), $"seed {seed} conserved to end");
        }
    }

    private static void BotTests()
    {
        for (int seed = 1; seed <= 300; seed++)
        {
            var t = new Table(new TableConfig { Boot = 10, MaxStake = 640 }, new SeededRandom(seed));
            t.AddPlayer("bot", "Bot", 500, isBot: true);
            t.AddPlayer("human", "H", 500);
            t.StartRound();
            var rng = new SeededRandom(seed * 7);
            for (int step = 0; step < 50 && t.Phase == TablePhase.Playing; step++)
            {
                var seat = t.Seats[t.TurnSeat];
                var view = t.ViewFor(seat.PlayerId);
                var action = BotStrategy.Choose(seat.Cards, seat.Seen, seat.Chips, view, () => rng.NextInt(1000) / 1000.0);
                var res = t.ApplyAction(seat.PlayerId, action, $"b{seed}-{step}", t.Version);
                Check(res.Ok, $"seed {seed}: bot chose illegal {action.Type}: {res.Error}");
                if (!seat.IsBot) break;
            }
        }
    }

    private static void ProbeSteps()
    {
        int max = 0, unfinished = 0; long total = 0;
        for (int seed = 1; seed <= 200; seed++)
        {
            var t = new Table(new TableConfig { Boot = 5, MaxStake = 200 }, new SeededRandom(seed));
            for (int p = 0; p < 5; p++) t.AddPlayer("p" + p, "P" + p, 300);
            int guard = 0; t.StartRound(); var pick = new Random(seed);
            while (t.Phase != TablePhase.MatchOver && guard < 2_000_000)
            {
                guard++;
                if (t.Phase == TablePhase.Playing)
                {
                    var seat = t.Seats[t.TurnSeat];
                    var actions = t.ViewFor(seat.PlayerId).AllowedActions;
                    var type = actions[pick.Next(actions.Count)];
                    long amount = type == ActionType.Raise ? Math.Min(t.Config.MaxStake, t.Stake + 5) : 0;
                    if (!t.ApplyAction(seat.PlayerId, new GameAction(type, amount), $"s{seed}-{guard}").Ok)
                        t.ApplyAction(seat.PlayerId, new GameAction(ActionType.Pack), $"f{seed}-{guard}");
                }
                else if (t.Phase == TablePhase.RoundOver) { t.NextRound(); if (t.Phase != TablePhase.MatchOver) t.StartRound(); }
            }
            if (t.Phase != TablePhase.MatchOver) unfinished++;
            max = Math.Max(max, guard); total += guard;
        }
        Console.WriteLine($"probe: max steps={max} avg={total / 200} unfinished(2M budget)={unfinished}");
    }

    // ---------- hotspot (real loopback sockets, controlled clock) ----------

    private sealed class ManualClock
    {
        public long Now = 1_000_000;
        public long Get() => Now;
    }

    private static void WaitUntil(Func<bool> condition, Action pump, int timeoutMs = 8000)
    {
        var end = DateTime.UtcNow.AddMilliseconds(timeoutMs);
        while (DateTime.UtcNow < end)
        {
            pump();
            if (condition()) return;
            System.Threading.Thread.Sleep(5);
        }
    }

    private static void HotspotTests()
    {
        // 1. Protocol round trip, including names containing the separator and cards.
        {
            var t = new Table(new TableConfig { Boot = 10, MaxStake = 640 }, new SeededRandom(3));
            t.AddPlayer("a|b", "Ann|x", 1000);
            t.AddPlayer("c", "Cy", 1000);
            t.StartRound();
            t.ApplyAction("a|b", new GameAction(ActionType.Seen), "s");
            var lines = TeenPatti.Hotspot.HotspotProtocol.EncodeView(t.ViewFor("a|b"));
            var reader = new TeenPatti.Hotspot.SnapshotReader();
            var state = new TeenPatti.Hotspot.ClientTableState();
            bool applied = false;
            foreach (var l in lines) applied = reader.TryApply(l, state) || applied;
            Check(applied, "snapshot applied on END");
            var mine = state.Seats.First(s => s.PlayerId == "a|b");
            Eq("Ann|x", mine.DisplayName, "name survives escaping");
            Eq(3, mine.Cards.Count, "own cards decoded after seen");
            var theirs = state.Seats.First(s => s.PlayerId == "c");
            Eq(0, theirs.Cards.Count, "opponent cards not in snapshot");
            Eq(3, theirs.CardCount, "opponent card count visible");
        }
        // 2. A snapshot without END is never applied (no half-updated table).
        {
            var reader = new TeenPatti.Hotspot.SnapshotReader();
            var state = new TeenPatti.Hotspot.ClientTableState();
            reader.TryApply("STATE|5|Playing|1|10|10|640|30|0|1", state);
            reader.TryApply("SEAT|0|x|X|0|990|A|0|10|3|-", state);
            Eq(-1, state.Version, "partial snapshot not applied");
        }
        // 3. Full session over loopback: join, play, reject bad code, cap at five players, see no hidden cards.
        {
            var clock = new ManualClock();
            var opt = new TeenPatti.Hotspot.HotspotHostOptions
            {
                Port = 0, BindAddress = System.Net.IPAddress.Loopback, TemporaryStartChips = 1000,
                AutoStartDelayMs = 3000, TurnTimeoutMs = 25_000,
            };
            var host = new TeenPatti.Hotspot.HotspotHost(opt, clock.Get, new SeededRandom(99));
            try
            {
                host.Start();
                int port = host.Port;
                string code = host.RoomCode;
                var c1 = new TeenPatti.Hotspot.HotspotClient("p1", TeenPatti.Hotspot.HotspotClient.NewToken(new SeededRandom(1)));
                var c2 = new TeenPatti.Hotspot.HotspotClient("p2", TeenPatti.Hotspot.HotspotClient.NewToken(new SeededRandom(2)));
                var bad = new TeenPatti.Hotspot.HotspotClient("px", "0123456789abcdefXYZ");
                var rejects = new System.Collections.Generic.List<string>();

                Check(c1.Connect("127.0.0.1", port, code, "One"), "client 1 connects");
                Check(c2.Connect("127.0.0.1", port, code, "Two"), "client 2 connects");
                Check(bad.Connect("127.0.0.1", port, "000000", "Bad"), "bad-code client can open socket");
                WaitUntil(() => { c1.Pump(); c2.Pump(); bad.Pump(); return bad.LastError != null; }, () => host.Pump());
                Check(bad.LastError != null && bad.LastError.Contains("code"), "wrong room code rejected: " + bad.LastError);

                WaitUntil(() => { c1.Pump(); c2.Pump(); return c1.Table.Seats.Count == 3 && c2.Table.Seats.Count == 3; }, () => host.Pump());
                Eq(3, host.SeatedCount, "host plus two players seated");

                // Auto-start after the delay, driven by the injected clock.
                clock.Now += 3000;
                host.Pump();
                WaitUntil(() => { c1.Pump(); c2.Pump(); return c1.Table.Phase == TablePhase.Playing && c2.Table.Phase == TablePhase.Playing; }, () => host.Pump());
                Eq(TablePhase.Playing, c1.Table.Phase, "round started on clients");

                // Hidden information: each client's view contains only its own cards (and only once seen).
                var s1 = c1.Table.Seats.First(s => s.PlayerId == "p1");
                var s2 = c1.Table.Seats.First(s => s.PlayerId == "p2");
                Eq(0, s1.Cards.Count, "blind player does not receive own cards yet");
                Eq(0, s2.Cards.Count, "opponent cards hidden from client 1");
                Eq(3, s2.CardCount, "opponent card count only");

                // Temporary points: money is conserved inside the session.
                long total = c1.Table.Seats.Sum(s => s.Chips) + c1.Table.Pot;
                Eq(3000L, total, "temporary chips conserved (3 x 1000)");

                // Play out the turn order with the player whose turn it is, until the round ends.
                var byId = new System.Collections.Generic.Dictionary<string, TeenPatti.Hotspot.HotspotClient> { ["p1"] = c1, ["p2"] = c2 };
                int guard = 0;
                while (c1.Table.Phase == TablePhase.Playing && guard++ < 200)
                {
                    c1.Pump(); c2.Pump(); host.Pump();
                    int turn = c1.Table.TurnSeat;
                    var seat = c1.Table.Seats.FirstOrDefault(s => s.Index == turn);
                    if (seat != null && byId.TryGetValue(seat.PlayerId, out var c))
                        c.Act(ActionType.Pack, 0, c1.Table.Version);
                    System.Threading.Thread.Sleep(5);
                }
                WaitUntil(() => { c1.Pump(); c2.Pump(); return c1.Table.Phase == TablePhase.RoundOver; }, () => host.Pump());
                Eq(TablePhase.RoundOver, c1.Table.Phase, "round finished over the network");
                Check(c1.Table.Winners.Count == 1, "single winner reported on a packed round");

                // Reconnect with the right token re-attaches; a wrong token is refused.
                c1.Dispose();
                var again = new TeenPatti.Hotspot.HotspotClient("p1", c1Token(c1));
                Check(again.Connect("127.0.0.1", port, code, "One"), "reconnect socket opens");
                WaitUntil(() => { again.Pump(); return again.Table.Version > 0; }, () => host.Pump());
                Check(again.Table.Version > 0, "reattached and received the table");
                var stolen = new TeenPatti.Hotspot.HotspotClient("p2", "not-the-token-value-1");
                Check(stolen.Connect("127.0.0.1", port, code, "Thief"), "thief socket opens");
                WaitUntil(() => { stolen.Pump(); return stolen.LastError != null; }, () => host.Pump());
                Check(stolen.LastError != null, "wrong token refused: " + stolen.LastError);

                again.Dispose(); c2.Dispose(); bad.Dispose(); stolen.Dispose();
            }
            finally
            {
                host.Dispose();
            }
        }
        // 4. Five-player cap.
        {
            var clock = new ManualClock();
            var host = new TeenPatti.Hotspot.HotspotHost(new TeenPatti.Hotspot.HotspotHostOptions
            {
                Port = 0, BindAddress = System.Net.IPAddress.Loopback, MaxPlayers = 5,
            }, clock.Get, new SeededRandom(5));
            var clients = new System.Collections.Generic.List<TeenPatti.Hotspot.HotspotClient>();
            try
            {
                host.Start();
                for (int i = 0; i < 5; i++)
                {
                    var c = new TeenPatti.Hotspot.HotspotClient("q" + i, TeenPatti.Hotspot.HotspotClient.NewToken(new SeededRandom(100 + i)));
                    c.Connect("127.0.0.1", host.Port, host.RoomCode, "Q" + i);
                    clients.Add(c);
                }
                var sixth = new TeenPatti.Hotspot.HotspotClient("q9", TeenPatti.Hotspot.HotspotClient.NewToken(new SeededRandom(200)));
                sixth.Connect("127.0.0.1", host.Port, host.RoomCode, "Q9");
                WaitUntil(() => { sixth.Pump(); return sixth.LastError != null; }, () => host.Pump());
                Eq(5, host.SeatedCount, "host + 4 clients = 5 seats, the sixth is refused");
                Check(sixth.LastError != null && sixth.LastError.Contains("full"), "table full message: " + sixth.LastError);
                sixth.Dispose();
            }
            finally
            {
                foreach (var c in clients) c.Dispose();
                host.Dispose();
            }
        }
        // 5. A second host on the same port reports a clear error instead of pretending to work.
        {
            var first = new TeenPatti.Hotspot.HotspotHost(new TeenPatti.Hotspot.HotspotHostOptions
            {
                Port = 47999, BindAddress = System.Net.IPAddress.Loopback,
            });
            var second = new TeenPatti.Hotspot.HotspotHost(new TeenPatti.Hotspot.HotspotHostOptions
            {
                Port = 47999, BindAddress = System.Net.IPAddress.Loopback,
            });
            try
            {
                first.Start();
                try { second.Start(); Check(false, "second host should fail"); }
                catch (TeenPatti.Hotspot.HotspotException ex)
                {
                    Eq(TeenPatti.Hotspot.HotspotError.PortInUse, ex.Code, "port in use reported");
                }
            }
            finally { first.Dispose(); second.Dispose(); }
        }
        // 6. Joining the wrong host (nothing listening) reports an error.
        {
            var c = new TeenPatti.Hotspot.HotspotClient("z", TeenPatti.Hotspot.HotspotClient.NewToken(new SeededRandom(7)));
            Check(!c.Connect("127.0.0.1", 47998, "123456", "Z", 1000), "no host means connect fails");
            Check(c.LastError != null, "connect failure explained");
        }
        // 7. Room code and tokens are random and of the expected shape.
        {
            string code = TeenPatti.Hotspot.HotspotHost.NewRoomCode(new SeededRandom(11));
            Eq(6, code.Length, "room code has six digits");
            Check(TeenPatti.Hotspot.HotspotClient.NewToken(new SeededRandom(3)).Length >= 16, "token is long enough");
        }
    }

    private static string c1Token(TeenPatti.Hotspot.HotspotClient c) => c.Token;

    private static void SnapshotTests()
    {
        var t = new Table(new TableConfig { Boot = 10, MaxStake = 640 }, new SeededRandom(21));
        t.AddPlayer("me", "Me", 1000);
        t.AddPlayer("bot", "Bot", 1000, isBot: true);
        t.StartRound();
        var snap = TableSnapshotBuilder.From(t.ViewFor("me"), "me");
        Eq(2, snap.Seats.Count, "snapshot has both seats");
        Eq(null, snap.SeatOf("bot").Cards, "bot cards hidden from me in snapshot");
        Eq(3, snap.SeatOf("bot").CardCount, "bot card count shown");
        Eq(10L, snap.Boot, "boot carried over");
        Check(snap.AllowedActions.Count > 0 || t.Seats[t.TurnSeat].PlayerId != "me", "allowed actions consistent with turn");
    }

    private static void PracticeTests()
    {
        // Virtual chips: start, bet guard, persistence, reset.
        var store = new MemoryKeyValueStore();
        var chips = new PracticeChips(store);
        Eq(PracticeChips.StartingBalance, chips.Balance, "fresh practice balance");
        Check(chips.CanAfford(chips.Balance), "can bet full balance");
        Check(!chips.CanAfford(chips.Balance + 1), "cannot bet more than balance");
        ThrowsArg(() => chips.SetBalance(-1), "negative balance rejected");
        chips.SetBalance(1234);
        Eq(1234L, new PracticeChips(store).Balance, "balance persists");
        chips.Reset();
        Eq(PracticeChips.StartingBalance, chips.Balance, "reset restores starting chips");
        Eq(PracticeChips.StartingBalance, new PracticeChips(store).Balance, "reset persists");

        // A corrupt stored value falls back to the starting balance instead of crashing.
        var bad = new MemoryKeyValueStore();
        bad.SetLong(PracticeChips.BalanceKey, -50);
        Eq(PracticeChips.StartingBalance, new PracticeChips(bad).Balance, "negative saved value ignored");

        // Personalities: four distinct seats, and bots never choose illegal actions with any personality.
        var opponents = BotPersonality.PracticeOpponents();
        Eq(4, opponents.Length, "four computer opponents");
        Eq(4, opponents.Select(o => o.Name).Distinct().Count(), "distinct names");
        foreach (var personality in opponents)
        {
            for (int seed = 1; seed <= 150; seed++)
            {
                var t = new Table(new TableConfig { Boot = 10, MaxStake = 640 }, new SeededRandom(seed));
                t.AddPlayer("me", "Me", 500);
                t.AddPlayer("bot", personality.Name, 500, isBot: true);
                t.StartRound();
                var rng = new SeededRandom(seed * 13);
                for (int step = 0; step < 60 && t.Phase == TablePhase.Playing; step++)
                {
                    var seat = t.Seats[t.TurnSeat];
                    var view = t.ViewFor(seat.PlayerId);
                    var action = BotStrategy.Choose(seat.Cards, seat.Seen, seat.Chips, view, () => rng.NextInt(1000) / 1000.0, personality);
                    var res = t.ApplyAction(seat.PlayerId, action, $"{personality.Name}{seed}-{step}", t.Version);
                    Check(res.Ok, $"{personality.Name} seed {seed}: illegal {action.Type} ({res.Error})");
                    if (!seat.IsBot) { t.ApplyAction(seat.PlayerId, new GameAction(ActionType.Pack), "x" + step); }
                    if (!res.Ok) break;
                }
            }
        }

        // Personalities differ: over many identical hands the bold bot plays Blind more often than the careful one.
        int blindBold = 0, blindCareful = 0;
        var bold = opponents[0]; var careful = opponents[1];
        for (int i = 0; i < 2000; i++)
        {
            var cards = new List<Card> { C(9, 0), C(4, 1), C(2, 2) };
            var t = new Table(new TableConfig { Boot = 10, MaxStake = 640 }, new SeededRandom(i + 1));
            t.AddPlayer("a", "A", 1000); t.AddPlayer("b", "B", 1000);
            t.StartRound();
            var view = t.ViewFor("a");
            var r1 = new SeededRandom(i * 7 + 3);
            if (BotStrategy.Choose(cards, false, 1000, view, () => r1.NextInt(1000) / 1000.0, bold).Type == ActionType.Seen) blindBold++;
            var r2 = new SeededRandom(i * 7 + 3);
            if (BotStrategy.Choose(cards, false, 1000, view, () => r2.NextInt(1000) / 1000.0, careful).Type == ActionType.Seen) blindCareful++;
        }
        Check(blindCareful > blindBold, $"careful bot looks more often than bold bot ({blindCareful} vs {blindBold})");
    }

    private static void ThrowsArg(Action a, string message)
    {
        try { a(); Check(false, message + " (no exception)"); }
        catch (ArgumentException) { Check(true, message); }
    }
}
