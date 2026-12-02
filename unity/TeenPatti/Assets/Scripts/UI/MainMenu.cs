using System;
using TeenPatti.Core;
using UnityEngine;
using UnityEngine.UI;

namespace TeenPatti.UI
{
    /// <summary>
    /// Version 1.0 home screen: Play (offline practice), Settings, How to Play, About.
    /// Online and Hotspot code remains in the project for future releases and is not reachable from here.
    /// </summary>
    public sealed class MainMenu : MonoBehaviour
    {
        private TeenPattiApp _app;
        private Text _chips;

        public static MainMenu Create(Transform parent, TeenPattiApp app)
        {
            var go = new GameObject("MainMenu", typeof(RectTransform));
            go.transform.SetParent(parent, false);
            var rt = go.GetComponent<RectTransform>();
            rt.anchorMin = Vector2.zero; rt.anchorMax = Vector2.one; rt.offsetMin = rt.offsetMax = Vector2.zero;
            var menu = go.AddComponent<MainMenu>();
            menu._app = app;
            menu.Build();
            return menu;
        }

        private void Build()
        {
            Ui.Box(transform, "Felt", Ui.Felt, new Vector2(0f, 0.60f), new Vector2(1f, 1f), ProceduralArt.Ellipse(Ui.Felt));
            // Logo: three original cards fanned behind the title.
            Ui.Box(transform, "LogoCardA", Color.white, new Vector2(0.33f, 0.70f), new Vector2(0.45f, 0.86f), ProceduralArt.CardFace(Color.white)).rectTransform.localRotation = Quaternion.Euler(0, 0, -12);
            Ui.Box(transform, "LogoCardB", Color.white, new Vector2(0.44f, 0.70f), new Vector2(0.56f, 0.86f), ProceduralArt.CardFace(Color.white));
            Ui.Box(transform, "LogoCardC", Color.white, new Vector2(0.55f, 0.70f), new Vector2(0.67f, 0.86f), ProceduralArt.CardFace(Color.white)).rectTransform.localRotation = Quaternion.Euler(0, 0, 12);
            Ui.Label(transform, "LogoAce", "A♠", 44, new Vector2(0.44f, 0.76f), new Vector2(0.56f, 0.82f), new Color(0.7f, 0.05f, 0.1f), TextAnchor.MiddleCenter, FontStyle.Bold);
            Ui.Label(transform, "Logo", "TEEN PATTI", 78, new Vector2(0.05f, 0.62f), new Vector2(0.95f, 0.70f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            Ui.Label(transform, "Tagline", "Three cards. One table. Virtual practice chips.", 26, new Vector2(0.05f, 0.555f), new Vector2(0.95f, 0.61f), Color.white);

            _chips = Ui.Label(transform, "Chips", "", 30, new Vector2(0.05f, 0.47f), new Vector2(0.95f, 0.53f), Ui.FeltEdge, TextAnchor.MiddleCenter, FontStyle.Bold);

            Ui.Button(transform, "Play", "Play practice", Ui.Green, new Vector2(0.10f, 0.36f), new Vector2(0.90f, 0.45f), () => PracticeMode.Open(_app), 38);
            Ui.Button(transform, "HowToPlay", "How to play", Ui.Blue, new Vector2(0.10f, 0.25f), new Vector2(0.90f, 0.33f), ShowHowToPlay, 32);
            Ui.Button(transform, "Settings", "Settings", Ui.Orange, new Vector2(0.10f, 0.14f), new Vector2(0.90f, 0.22f), () => SettingsPanel.Open(_app), 32);
            Ui.Button(transform, "About", "About", Ui.Grey, new Vector2(0.10f, 0.03f), new Vector2(0.90f, 0.11f), ShowAbout, 30);
            Ui.Label(transform, "Version", $"Version {GameConfig.AppVersion}", 22, new Vector2(0.05f, 0.0f), new Vector2(0.95f, 0.025f), new Color(1, 1, 1, 0.5f));
        }

        public void Refresh()
        {
            if (_chips != null) _chips.text = $"Practice chips: {new PracticeChips(new PlayerPrefsStore()).Balance}";
            MusicPlayer.Refresh();
        }

        private void OnEnable()
        {
            if (_chips != null) Refresh();
        }

        private void ShowHowToPlay()
        {
            var overlay = _app.OpenOverlay<InfoPanel>("HowToPlay");
            overlay.Show("How to play", HowToPlayText);
        }

        private void ShowAbout()
        {
            var overlay = _app.OpenOverlay<InfoPanel>("About");
            overlay.Show("About Teen Patti",
                $"Teen Patti {GameConfig.AppVersion}\n" +
                "An original three-card game for Android.\n\n" +
                "This version plays offline against four computer opponents. Practice chips are virtual: they have no money value and cannot be bought, withdrawn or exchanged.\n\n" +
                "No account, internet connection or permissions beyond vibration are needed.\n\n" +
                "Privacy: the app stores only your practice chips and settings on this device.");
        }

        public const string HowToPlayText =
            "GOAL\nWin the pot by holding the best three-card hand, or by making everyone else fold.\n\n" +
            "SETUP\nEach round every player puts in the BOOT (10 chips). You get three cards.\n\n" +
            "BLIND or SEEN\nBlind: bet without looking. Seen: look at your cards first. Looking costs nothing, but a seen player pays double.\n\n" +
            "CHAAL\nMatch the current stake. Example: stake 10, blind chaal costs 10, seen chaal costs 20.\n\n" +
            "RAISE\nIncrease the stake, for example from 10 to 30. Everyone who stays must now pay the new stake.\n\n" +
            "PACK\nFold. You lose what you already put in, and you watch the rest of the round.\n\n" +
            "SHOW\nWhen only two players remain and it is your turn, pay the chaal to compare hands. The stronger hand wins the pot.\n\n" +
            "HAND RANKINGS, best first\n" +
            "1. Trail: three of a kind (e.g. 7 7 7)\n" +
            "2. Pure sequence: three in a row, one suit (e.g. 4 5 6 of hearts)\n" +
            "3. Sequence: three in a row (e.g. 9 10 J)\n" +
            "4. Colour: three cards of one suit\n" +
            "5. Pair: two of the same rank (e.g. Q Q 3)\n" +
            "6. High card: the highest card wins\n\n" +
            "Ace is high (Q K A) or low (A 2 3), but K A 2 is not a sequence.\n\n" +
            "TIES\nIf two hands are exactly equal, the pot is split. Any odd chip goes to the first winner by seat.";

    }

    /// <summary>Settings: sound, music, vibration, and resetting practice chips.</summary>
    public static class SettingsPanel
    {
        public static void Open(TeenPattiApp app)
        {
            var panel = app.OpenOverlay<InfoPanel>("Settings");
            Build(panel);
        }

        private static void Build(InfoPanel panel)
        {
            panel.ShowFrame("Settings");
            panel.AddToggle("Sound", () => AppSettings.Sound, v => { AppSettings.Sound = v; AppSettings.Save(); });
            panel.AddToggle("Music", () => AppSettings.Music, v => { AppSettings.Music = v; AppSettings.Save(); MusicPlayer.Refresh(); });
            panel.AddToggle("Vibration", () => AppSettings.Vibration, v => { AppSettings.Vibration = v; AppSettings.Save(); });
            panel.AddButton("Reset practice chips", Ui.Danger, () =>
            {
                new PracticeChips(new PlayerPrefsStore()).Reset();
                panel.SetNote("Practice chips reset to " + PracticeChips.StartingBalance + ".");
            });
        }
    }
}
