using System.Linq;
using NUnit.Framework;
using TeenPatti.Core;

namespace TeenPatti.Tests
{
    /// <summary>Runs inside the Unity editor (Test Runner or -runTests). Same rules as tools/core-tests.</summary>
    public sealed class CoreRulesTests
    {
        private static Card C(int r, int s = 0) => new Card(r, s);

        [Test]
        public void Categories_are_ordered()
        {
            var order = new[]
            {
                HandEvaluator.Evaluate(new[] { C(2, 0), C(9, 1), C(13, 2) }),
                HandEvaluator.Evaluate(new[] { C(4, 0), C(4, 1), C(14, 2) }),
                HandEvaluator.Evaluate(new[] { C(2, 3), C(9, 3), C(13, 3) }),
                HandEvaluator.Evaluate(new[] { C(5, 0), C(6, 1), C(7, 2) }),
                HandEvaluator.Evaluate(new[] { C(5, 0), C(6, 0), C(7, 0) }),
                HandEvaluator.Evaluate(new[] { C(9, 0), C(9, 1), C(9, 2) }),
            };
            for (int i = 1; i < order.Length; i++)
                Assert.Greater(HandEvaluator.Compare(order[i], order[i - 1]), 0);
        }

        [Test]
        public void Ace_low_sequence_is_lowest_straight()
        {
            var a23 = HandEvaluator.Evaluate(new[] { C(14, 0), C(2, 1), C(3, 2) });
            Assert.AreEqual(HandCategory.Sequence, a23.Category);
            Assert.AreEqual(3, a23.Tiebreak[0]);
            Assert.AreEqual(HandCategory.HighCard, HandEvaluator.Evaluate(new[] { C(13, 0), C(14, 1), C(2, 2) }).Category);
        }

        [Test]
        public void Table_conserves_chips_across_a_round()
        {
            var table = new Table(new TableConfig { Boot = 10, MaxStake = 640 }, new SeededRandom(4));
            table.AddPlayer("a", "A", 1000);
            table.AddPlayer("b", "B", 1000, isBot: true);
            table.StartRound();
            long total = table.TotalChipsInPlay();
            while (table.Phase == TablePhase.Playing)
            {
                var seat = table.Seats[table.TurnSeat];
                table.ApplyAction(seat.PlayerId, new GameAction(ActionType.Pack), "p" + table.Version, table.Version);
            }
            Assert.AreEqual(total, table.TotalChipsInPlay());
            Assert.AreEqual(TablePhase.RoundOver, table.Phase);
        }

        [Test]
        public void Hidden_cards_are_not_visible_to_other_players()
        {
            var table = new Table(new TableConfig { Boot = 10, MaxStake = 640 }, new SeededRandom(9));
            table.AddPlayer("a", "A", 1000);
            table.AddPlayer("b", "B", 1000);
            table.StartRound();
            var view = table.ViewFor("a");
            Assert.IsNull(view.Seats.First(s => s != null && s.PlayerId == "b").Cards);
        }
    }
}
