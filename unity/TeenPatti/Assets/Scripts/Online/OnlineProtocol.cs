using System;

namespace TeenPatti.Online
{
    /// <summary>Builders for client-to-server messages. Field names match backend/src/online/hub.ts.</summary>
    public static class OnlineProtocol
    {
        public static object QueueJoin() => new { type = "queue.join" };
        public static object QueueLeave() => new { type = "queue.leave" };
        public static object Ping() => new { type = "ping" };

        /// <summary>
        /// A player action. actionId must be unique per attempt; retrying the same id is safe because the
        /// server applies each id at most once. expectedVersion stops the action being applied to a stale table.
        /// </summary>
        public static object Action(string matchId, string actionType, long? amount, int? expectedVersion)
        {
            var actionId = Guid.NewGuid().ToString("N");
            object action = amount.HasValue ? (object)new { type = actionType, amount = amount.Value } : new { type = actionType };
            return new { type = "table.action", matchId, actionId, action, expectedVersion };
        }
    }
}
