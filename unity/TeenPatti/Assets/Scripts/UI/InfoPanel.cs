using System;
using UnityEngine;
using UnityEngine.UI;

namespace TeenPatti.UI
{
    /// <summary>A full-screen panel for text (How to Play, About) or simple controls (Settings).</summary>
    public sealed class InfoPanel : MonoBehaviour
    {
        private Text _body;
        private Text _note;
        private Transform _content;
        private float _rowTop;
        private const float RowHeight = 0.085f;
        private const float RowGap = 0.012f;

        public void Show(string title, string body)
        {
            ShowFrame(title);
            _body = Ui.Label(transform, "Body", body, 26, new Vector2(0.07f, 0.16f), new Vector2(0.93f, 0.84f), Color.white, TextAnchor.UpperLeft);
            _body.verticalOverflow = VerticalWrapMode.Overflow;
        }

        /// <summary>Frame with title and Back button. Rows can be added with AddToggle / AddButton.</summary>
        public void ShowFrame(string title)
        {
            Ui.Box(transform, "Backdrop", Ui.Background, Vector2.zero, Vector2.one);
            Ui.Box(transform, "Panel", Ui.Panel, new Vector2(0.04f, 0.06f), new Vector2(0.96f, 0.94f));
            Ui.Label(transform, "Title", title, 44, new Vector2(0.06f, 0.86f), new Vector2(0.94f, 0.93f), Ui.Gold, TextAnchor.MiddleCenter, FontStyle.Bold);
            Ui.Button(transform, "Back", "Back", Ui.Grey, new Vector2(0.08f, 0.08f), new Vector2(0.92f, 0.15f), () => TeenPattiApp.Instance.CloseOverlay(), 32);
            _content = transform;
            _rowTop = 0.80f;
            _note = Ui.Label(transform, "Note", "", 24, new Vector2(0.08f, 0.16f), new Vector2(0.92f, 0.20f), Ui.FeltEdge, TextAnchor.MiddleCenter);
        }

        public void AddToggle(string label, Func<bool> getter, Action<bool> setter)
        {
            var box = Ui.Box(_content, "Row_" + label, Color.white, new Vector2(0.08f, _rowTop - RowHeight), new Vector2(0.92f, _rowTop), ProceduralArt.RoundedRect(Color.white));
            var button = box.gameObject.AddComponent<Button>();
            button.targetGraphic = box;
            box.raycastTarget = true;
            var text = Ui.Label(box.transform, "Caption", "", 32, new Vector2(0.04f, 0f), new Vector2(0.96f, 1f), Color.black, TextAnchor.MiddleLeft, FontStyle.Bold);
            void Refresh()
            {
                bool on = getter();
                text.text = label + ":  " + (on ? "ON" : "OFF");
                box.color = on ? Ui.Green : Ui.Grey;
            }
            Refresh();
            button.onClick.AddListener(() => { setter(!getter()); Refresh(); });
            _rowTop -= RowHeight + RowGap;
        }

        public void AddButton(string label, Color color, Action onClick)
        {
            Ui.Button(_content, "Row_" + label, label, color, new Vector2(0.08f, _rowTop - RowHeight), new Vector2(0.92f, _rowTop), () => onClick(), 30);
            _rowTop -= RowHeight + RowGap;
        }

        public void SetNote(string text)
        {
            if (_note != null) _note.text = text;
        }
    }
}
