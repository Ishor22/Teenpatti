using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using Newtonsoft.Json.Linq;
using UnityEngine;
using UnityEngine.UI;

namespace TeenPatti.UI
{
    /// <summary>The main menu: Play Online, Play Hotspot, Practice with Bots, Main Account Points, Game History, Profile, Settings.</summary>
    public sealed class MainMenu : MonoBehaviour
    {
        private TeenPattiApp _app;
        private Text _balance;
        private Text _sessionLine;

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
            Ui.Box(transform, "Felt", Ui.Felt, new Vector2(0f, 0.62f), new Vector2(1f, 1f), ProceduralArt.Ellipse(Ui.Felt));
            Ui.Label(transform, "Logo", "TEEN PATTI", 80, new Vector2(0.05f, 0.80f), new Vector2(0.95f, 0.93f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            Ui.Label(transform, "Tagline", "Three cards. One table. Friends or bots.", 28, new Vector2(0.05f, 0.74f), new Vector2(0.95f, 0.80f), Color.white);
            _sessionLine = Ui.Label(transform, "Session", "", 24, new Vector2(0.05f, 0.64f), new Vector2(0.95f, 0.70f), Ui.FeltEdge);

            float top = 0.58f;
            float step = 0.072f;
            Button(0, "Play Online", "Play online (server matchmaking)", Ui.Green, () => OnlineMode.Open(_app), top);
            Button(1, "Play Hotspot", "Play on local Wi-Fi / hotspot", Ui.Blue, () => HotspotMode.Open(_app), top);
            Button(2, "Practice", "Practice with bots (offline)", Ui.Orange, () => PracticeMode.Open(_app), top);
            Button(3, "Points", "Main account points", Ui.Gold, ShowPoints, top);
            Button(4, "History", "Game history", Ui.Blue, ShowHistory, top);
            Button(5, "Profile", "Profile", Ui.Grey, ShowProfile, top);
            Button(6, "Settings", "Settings", Ui.Grey, ShowSettings, top);

            _balance = Ui.Label(transform, "Balance", "", 30, new Vector2(0.05f, 0.02f), new Vector2(0.95f, 0.06f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            Ui.Label(transform, "Version", $"Version {GameConfig.AppVersion}", 22, new Vector2(0.05f, 0.005f), new Vector2(0.95f, 0.02f), new Color(1, 1, 1, 0.5f));
        }

        private void Button(int index, string name, string caption, Color color, Action onClick, float top)
        {
            float y = top - index * 0.072f;
            Ui.Button(transform, name, caption, color, new Vector2(0.08f, y - 0.058f), new Vector2(0.92f, y), () => onClick(), 30);
        }

        public void Refresh()
        {
            _sessionLine.text = _app.ServerStatusLine;
            _ = RefreshBalanceAsync();
        }

        private void OnEnable()
        {
            if (_sessionLine != null) Refresh();
        }

        private async Task RefreshBalanceAsync()
        {
            if (string.IsNullOrEmpty(_app.Token)) { _balance.text = "Main points: offline"; return; }
            try
            {
                long balance = await _app.Api.GetBalanceAsync(_app.Token);
                MainThread.Post(() => _balance.text = $"Main account points: {balance}");
            }
            catch (Exception)
            {
                MainThread.Post(() => _balance.text = "Main account points: unavailable offline");
            }
        }

        private void ShowPoints() => ShowInfo("Main account points", "Points are virtual game points. They are not money and cannot be cashed out.", true);

        private void ShowHistory() => ShowInfo("Game history", "Loading...", false, loadHistory: true);

        private void ShowProfile()
        {
            string id = _app.UserId ?? "not signed in";
            ShowInfo("Profile", $"Name: {_app.DisplayName}\nGuest account\nID: {id.Substring(0, Math.Min(8, id.Length))}...\n\nYour name and points belong to this device's guest account.", false);
        }

        private void ShowSettings()
        {
            ShowInfo("Settings",
                $"Sound: {(SoundFx.Enabled ? "on" : "off")}  (tap to toggle)\n" +
                $"Version {GameConfig.AppVersion}  ({GameConfig.PackageName})\n" +
                "Privacy policy: " + GameConfig.PrivacyPolicyUrl, false, toggleSound: true);
        }

        private void ShowInfo(string title, string body, bool refreshBalance, bool loadHistory = false, bool toggleSound = false)
        {
            var overlay = _app.OpenOverlay<InfoPanel>("Info_" + title);
            overlay.Show(title, body, loadHistory ? _app : null, toggleSound);
        }
    }

    /// <summary>A simple full-screen info panel used for points, history, profile and settings.</summary>
    public sealed class InfoPanel : MonoBehaviour
    {
        private Text _body;

        public void Show(string title, string body, TeenPattiApp app, bool toggleSound)
        {
            var rt = GetComponent<RectTransform>();
            Ui.Box(transform, "Backdrop", Ui.Background, Vector2.zero, Vector2.one);
            Ui.Box(transform, "Panel", Ui.Panel, new Vector2(0.04f, 0.10f), new Vector2(0.96f, 0.94f));
            Ui.Label(transform, "Title", title, 44, new Vector2(0.06f, 0.86f), new Vector2(0.94f, 0.93f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            _body = Ui.Label(transform, "Body", body, 28, new Vector2(0.07f, 0.20f), new Vector2(0.93f, 0.84f), Color.white, TextAnchor.UpperLeft);
            Ui.Button(transform, "Close", "Back", Ui.Grey, new Vector2(0.08f, 0.12f), new Vector2(0.92f, 0.19f), () => TeenPattiApp.Instance.CloseOverlay(), 30);
            if (toggleSound) Ui.Button(transform, "Sound", "Toggle sound", Ui.Blue, new Vector2(0.08f, 0.24f), new Vector2(0.92f, 0.31f), () =>
            {
                SoundFx.Enabled = !SoundFx.Enabled;
                _body.text = _body.text.Replace("Sound: on", "Sound: " + (SoundFx.Enabled ? "on" : "off")).Replace("Sound: off", "Sound: " + (SoundFx.Enabled ? "on" : "off"));
            }, 28);
            if (app != null) _ = LoadHistory(app);
        }

        private async Task LoadHistory(TeenPattiApp app)
        {
            try
            {
                var body = await app.Api.GetAsync("/api/history", app.Token);
                var lines = new List<string>();
                foreach (var e in (JArray)body["entries"])
                {
                    long amount = (long)e["amount"];
                    lines.Add($"{((string)e["reason"]).Replace('_', ' ')}: {(amount >= 0 ? "+" : "")}{amount}  (balance {(long)e["balanceAfter"]})");
                }
                string text = lines.Count == 0 ? "No main-account activity yet." : string.Join("\n", lines);
                MainThread.Post(() => { if (_body != null) _body.text = text; });
            }
            catch (Exception ex)
            {
                MainThread.Post(() => { if (_body != null) _body.text = "Could not load history: " + ex.Message; });
            }
        }
    }
}
