using System;
using System.Threading.Tasks;
using TeenPatti.Online;
using UnityEngine;
using UnityEngine.EventSystems;
using UnityEngine.InputSystem;
using UnityEngine.InputSystem.UI;
using UnityEngine.UI;

namespace TeenPatti.UI
{
    /// <summary>
    /// Entry point. Create one GameObject with this component in the scene; everything else is built at runtime.
    /// Holds the guest session (token only; no password), the REST client and the screen navigation.
    /// </summary>
    public sealed class TeenPattiApp : MonoBehaviour
    {
        private const string TokenKey = "tp.session.token";
        private const string UserKey = "tp.session.userId";

        public static TeenPattiApp Instance { get; private set; }
        public OnlineApi Api { get; private set; }
        public string Token { get; private set; }
        public string UserId { get; private set; }
        public string DisplayName { get; private set; } = "Player";
        public Transform CanvasRoot { get; private set; }
        public string SessionStatus { get; private set; } = "Connecting...";

        private MainMenu _menu;
        private GameObject _overlay;

        private void Awake()
        {
            if (Instance != null) { Destroy(gameObject); return; }
            Instance = this;
            Application.targetFrameRate = 60;
            BuildCanvas();
            gameObject.AddComponent<MainThread>();
            // Version 1.0 is fully offline: no network call happens at launch.
            AppSettings.Load();
            SoundFx.Attach(this);
            MusicPlayer.Attach(this);
            _menu = MainMenu.Create(CanvasRoot, this);
            _menu.Refresh();
        }

        private void Update()
        {
            // Android back button arrives as the Escape key in the Input System.
            if (Keyboard.current != null && Keyboard.current.escapeKey.wasPressedThisFrame)
            {
                if (_overlay != null) CloseOverlay();
            }
        }

        private void OnDestroy()
        {
            Api?.Dispose();
        }

        // ---------- session ----------

        /// <summary>
        /// Guest sign-in with a server-issued token. The token is only a session identifier; the server
        /// never trusts the phone's balance, and the phone never grants itself points.
        /// </summary>
        private async Task EnsureSessionAsync()
        {
            try
            {
                string saved = SafeGet(TokenKey);
                if (!string.IsNullOrEmpty(saved))
                {
                    var me = await Api.GetAsync("/api/me", saved);
                    Token = saved;
                    UserId = (string)me["userId"];
                    DisplayName = (string)me["name"] ?? DisplayName;
                }
            }
            catch (Exception)
            {
                // Saved session expired or server unreachable; fall through to a new guest below.
                Token = null;
            }

            if (Token == null)
            {
                try
                {
                    var guest = await Api.CreateGuestAsync();
                    Token = guest.Token;
                    UserId = guest.UserId;
                    SafeSet(TokenKey, guest.Token);
                    SafeSet(UserKey, guest.UserId);
                }
                catch (Exception ex)
                {
                    MainThread.Post(() => SessionStatus = "Offline: online play needs the server. Hotspot and Practice still work. (" + ex.Message + ")");
                    return;
                }
            }
            MainThread.Post(() => SessionStatus = "Signed in as " + DisplayName);
        }

        public static string SafeGet(string key)
        {
            try { return PlayerPrefs.GetString(key, ""); }
            catch (Exception) { return ""; }
        }

        public static void SafeSet(string key, string value)
        {
            try { PlayerPrefs.SetString(key, value); PlayerPrefs.Save(); }
            catch (Exception) { /* storage may be unavailable; the session simply will not persist */ }
        }

        // ---------- navigation ----------

        public void ShowMenu()
        {
            CloseOverlay();
            _menu.gameObject.SetActive(true);
            _menu.Refresh();
        }

        /// <summary>Shows one full-screen overlay (table, points, history...) above the menu.</summary>
        public T OpenOverlay<T>(string name) where T : Component
        {
            CloseOverlay();
            _menu.gameObject.SetActive(false);
            var go = new GameObject(name, typeof(RectTransform));
            go.transform.SetParent(CanvasRoot, false);
            var rt = go.GetComponent<RectTransform>();
            rt.anchorMin = Vector2.zero; rt.anchorMax = Vector2.one; rt.offsetMin = rt.offsetMax = Vector2.zero;
            _overlay = go;
            return go.AddComponent<T>();
        }

        public void CloseOverlay()
        {
            if (_overlay != null) Destroy(_overlay);
            _overlay = null;
            if (_menu != null) _menu.gameObject.SetActive(true);
        }

        public string ServerStatusLine => SessionStatus;

        private void BuildCanvas()
        {
            var canvasGo = new GameObject("Canvas", typeof(Canvas), typeof(CanvasScaler), typeof(GraphicRaycaster));
            var canvas = canvasGo.GetComponent<Canvas>();
            canvas.renderMode = RenderMode.ScreenSpaceOverlay;
            var scaler = canvasGo.GetComponent<CanvasScaler>();
            scaler.uiScaleMode = CanvasScaler.ScaleMode.ScaleWithScreenSize;
            scaler.referenceResolution = new Vector2(1080, 1920);
            scaler.matchWidthOrHeight = 0.5f;
            CanvasRoot = canvasGo.transform;
            Ui.Box(CanvasRoot, "Backdrop", Ui.Background, Vector2.zero, Vector2.one);

            var es = new GameObject("EventSystem", typeof(EventSystem), typeof(InputSystemUIInputModule));
            es.transform.SetParent(transform, false);
        }
    }
}
