using TeenPatti.Core;

namespace TeenPatti.UI
{
    /// <summary>
    /// What the table screen needs from a game mode. Practice, Hotspot and Online each implement it.
    /// The screen never decides a result itself; it only shows snapshots and forwards player choices.
    /// </summary>
    public interface ITableController
    {
        string Title { get; }
        /// <summary>Human-readable status, such as "Waiting for players" or a countdown.</summary>
        string StatusLine { get; }
        /// <summary>Requests an action. Returns false and a reason if it cannot be sent right now.</summary>
        bool TryAct(ActionType type, long amount, out string reason);
        /// <summary>Leaves the table. The mode cleans up its own resources.</summary>
        void Leave();
    }
}
