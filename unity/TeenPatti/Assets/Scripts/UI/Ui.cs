using System;
using UnityEngine;
using UnityEngine.Events;
using UnityEngine.UI;

namespace TeenPatti.UI
{
    /// <summary>Builds the UI at runtime so the scene needs only one bootstrap object. Anchors keep it responsive.</summary>
    public static class Ui
    {
        public static readonly Color Felt = new Color(0.55f, 0.07f, 0.09f, 1f);       // deep red table
        public static readonly Color FeltEdge = new Color(0.95f, 0.75f, 0.25f, 1f);   // gold rim
        public static readonly Color Background = new Color(0.07f, 0.04f, 0.10f, 1f);
        public static readonly Color Panel = new Color(0.12f, 0.08f, 0.16f, 0.96f);
        public static readonly Color Gold = new Color(1f, 0.84f, 0.3f, 1f);
        public static readonly Color Green = new Color(0.16f, 0.62f, 0.33f, 1f);
        public static readonly Color Blue = new Color(0.18f, 0.42f, 0.85f, 1f);
        public static readonly Color Orange = new Color(0.95f, 0.5f, 0.12f, 1f);
        public static readonly Color Grey = new Color(0.35f, 0.35f, 0.4f, 1f);
        public static readonly Color Danger = new Color(0.75f, 0.15f, 0.18f, 1f);

        private static Font _font;
        public static Font DefaultFont => _font ??= Resources.GetBuiltinResource<Font>("LegacyRuntime.ttf");

        public static RectTransform Rect(Transform parent, string name, Vector2 min, Vector2 max, Vector2? offsetMin = null, Vector2? offsetMax = null)
        {
            var go = new GameObject(name, typeof(RectTransform));
            var rt = go.GetComponent<RectTransform>();
            rt.SetParent(parent, false);
            rt.anchorMin = min;
            rt.anchorMax = max;
            rt.offsetMin = offsetMin ?? Vector2.zero;
            rt.offsetMax = offsetMax ?? Vector2.zero;
            return rt;
        }

        public static Image Box(Transform parent, string name, Color color, Vector2 min, Vector2 max, Sprite sprite = null)
        {
            var rt = Rect(parent, name, min, max);
            var img = rt.gameObject.AddComponent<Image>();
            img.color = color;
            img.sprite = sprite;
            img.raycastTarget = false;
            return img;
        }

        public static Text Label(Transform parent, string name, string text, int size, Vector2 min, Vector2 max,
            Color? color = null, TextAnchor align = TextAnchor.MiddleCenter, FontStyle style = FontStyle.Normal)
        {
            var rt = Rect(parent, name, min, max);
            var t = rt.gameObject.AddComponent<Text>();
            t.font = DefaultFont;
            t.text = text ?? "";
            t.fontSize = size;
            t.alignment = align;
            t.fontStyle = style;
            t.color = color ?? Color.white;
            t.horizontalOverflow = HorizontalWrapMode.Wrap;
            t.verticalOverflow = VerticalWrapMode.Truncate;
            t.raycastTarget = false;
            return t;
        }

        public static Button Button(Transform parent, string name, string caption, Color color, Vector2 min, Vector2 max,
            UnityAction onClick, int fontSize = 40)
        {
            var box = Box(parent, name, color, min, max, ProceduralArt.RoundedRect(new Color(1, 1, 1, 1)));
            box.raycastTarget = true;
            var button = box.gameObject.AddComponent<Button>();
            button.targetGraphic = box;
            button.onClick.AddListener(onClick);
            Label(box.transform, "Caption", caption, fontSize, Vector2.zero, Vector2.one, Color.white, TextAnchor.MiddleCenter, FontStyle.Bold);
            return button;
        }

        public static void SetInteractable(Button button, bool value)
        {
            if (button == null) return;
            button.interactable = value;
            var g = button.targetGraphic as Image;
            if (g != null) g.color = value ? g.color : new Color(0.3f, 0.3f, 0.32f, 0.8f);
        }

        public static void Clear(Transform t)
        {
            for (int i = t.childCount - 1; i >= 0; i--) UnityEngine.Object.Destroy(t.GetChild(i).gameObject);
        }
    }
}
