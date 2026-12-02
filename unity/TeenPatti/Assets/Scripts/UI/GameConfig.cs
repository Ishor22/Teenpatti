namespace TeenPatti.UI
{
    /// <summary>
    /// Build-time settings. No secrets live here. The backend secret is server-side only.
    /// BackendBaseUrl must be set to the deployed backend before a release build (see docs/RELEASE.md).
    /// </summary>
    public static class GameConfig
    {
        public const string AppVersion = "1.0.0";
        public const string PackageName = "com.ishor22.teenpatti";

        /// <summary>Android emulator reaches the host machine at 10.0.2.2. Replace with the production URL for release.</summary>
        public const string BackendBaseUrl = "http://10.0.2.2:8080";

        public const long OnlineBuyIn = 1000;
        public const long Boot = 10;
        public const long MaxStake = 640;

        /// <summary>Practice and Hotspot chips. Practice chips reset every session and are never stored.</summary>
        public const long TemporaryStartChips = 1000;

        public const string PrivacyPolicyUrl = "https://teenpatti-download.example/privacy";
    }
}
