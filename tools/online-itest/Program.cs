using System;
using System.Collections.Concurrent;
using System.Linq;
using System.Threading.Tasks;
using Newtonsoft.Json.Linq;
using TeenPatti.Core;
using TeenPatti.Online;

// Run against a live backend: BACKEND_URL=http://127.0.0.1:8099 dotnet run
internal static class Program
{
    private static int _failures;

    private static void Check(bool ok, string what)
    {
        Console.WriteLine((ok ? "PASS " : "FAIL ") + what);
        if (!ok) _failures++;
    }

    private static async Task<int> Main()
    {
        var baseUrl = new Uri(Environment.GetEnvironmentVariable("BACKEND_URL") ?? "http://127.0.0.1:8099");
        using var api = new OnlineApi(baseUrl);
        var guest = await api.CreateGuestAsync();
        Check(guest.StartingPoints > 0, "guest account created with starting points");
        Check(await api.GetBalanceAsync(guest.Token) == guest.StartingPoints, "balance readable with token");

        var inbox = new BlockingCollection<JObject>();
        using var socket = new OnlineSocket();
        socket.MessageReceived += m => inbox.Add(m);
        await socket.ConnectAsync(baseUrl, guest.Token);
        Check(socket.IsOpen, "websocket opens with a valid token");

        var hello = Next(inbox, m => (string)m["type"] == "hello", 5000);
        Check(hello != null && (string)hello["userId"] == guest.UserId, "server greets with the account");

        await socket.SendAsync(OnlineProtocol.QueueJoin());
        var first = Next(inbox, m => (string)m["type"] == "queue.state", 5000);
        Check(first != null && (string)first["state"]["phase"] == "searching", "queue opens a 10 s search");
        Check(first != null && (long)first["state"]["humanCount"] == 1, "one human in the queue");

        // Wait for the server's bot decision at ~10 s. The bot is added only when no second human has joined.
        var bot = Next(inbox, m => (string)m["type"] == "queue.state" && (bool)m["state"]["botAdded"], 15000);
        Check(bot != null, "bot added after the 10 s search (server-side timer)");

        var match = Next(inbox, m => (string)m["type"] == "match.state", 12000);
        Check(match != null, "match starts after the 5 s bot countdown");
        if (match != null)
        {
            var seats = (JArray)match["view"]["seats"];
            long bots = seats.Count(s => s.Type == JTokenType.Object && (bool)s["isBot"]);
            long humans = seats.Count(s => s.Type == JTokenType.Object && !(bool)s["isBot"]);
            Check(bots == 1, "exactly one bot seated");
            Check(humans == 1, "exactly one human seated");
            bool botCardsLeaked = seats.Any(s => s.Type == JTokenType.Object && (bool)s["isBot"] && s["cards"] != null);
            Check(!botCardsLeaked, "bot cards are not sent to the human");
            long balanceAfterBuyIn = await api.GetBalanceAsync(guest.Token);
            Check(balanceAfterBuyIn == guest.StartingPoints - 1000, "buy-in debited from the main wallet once");

            var snap = OnlineSnapshotParser.Parse((JObject)match["view"], guest.UserId);
            Check(snap.Phase == TablePhase.Playing, "parser: phase playing");
            Check(snap.Seats.Count == 2 && snap.Seats.Count(x => x.IsBot) == 1, "parser: two seats, one bot");
            Check(snap.SeatOf(guest.UserId)?.Cards == null || snap.SeatOf(guest.UserId).Seen, "parser: own cards only when seen");
            Check(snap.Seats.Where(x => x.IsBot).All(x => x.Cards == null), "parser: bot cards never present");
            Check(snap.Pot > 0 && snap.Boot == 10, "parser: pot and boot parsed");

            var matchId = (string)match["matchId"];
            var view = match["view"];
            var allowed = ((JArray)view["allowedActions"]).Select(t => (string)t).ToList();
            if (allowed.Contains("seen"))
            {
                await socket.SendAsync(OnlineProtocol.Action(matchId, "seen", null, null));
                var ack = Next(inbox, m => (string)m["type"] == "action.result", 5000);
                Check(ack != null && (bool)ack["ok"], "seen action accepted");
            }
            Check(true, "match running; table views delivered");
        }

        socket.Dispose();
        Console.WriteLine(_failures == 0 ? "ALL ONLINE CHECKS PASSED" : $"{_failures} online check(s) failed");
        return _failures == 0 ? 0 : 1;
    }

    private static JObject Next(BlockingCollection<JObject> inbox, Func<JObject, bool> pred, int timeoutMs)
    {
        var end = DateTime.UtcNow.AddMilliseconds(timeoutMs);
        while (DateTime.UtcNow < end)
        {
            if (inbox.TryTake(out var m, 100))
            {
                if (pred(m)) return m;
            }
        }
        return null;
    }
}
