using UnityEngine;

namespace TeenPatti.UI
{
    /// <summary>Original graphics generated at runtime (no imported or third-party art).</summary>
    public static class ProceduralArt
    {
        private static Sprite _roundedRect, _ellipse, _circle, _card;

        public static Sprite RoundedRect(Color _) => _roundedRect ??= Make(128, 64, (x, y, w, h) => InsideRoundedRect(x, y, w, h, 14));
        public static Sprite Ellipse(Color _) => _ellipse ??= Make(256, 160, (x, y, w, h) => InsideEllipse(x, y, w, h));
        public static Sprite Circle(Color _) => _circle ??= Make(128, 128, (x, y, w, h) => InsideEllipse(x, y, w, h));
        public static Sprite CardFace(Color _) => _card ??= Make(120, 168, (x, y, w, h) => InsideRoundedRect(x, y, w, h, 12));

        private static Sprite Make(int w, int h, System.Func<int, int, int, int, bool> inside)
        {
            var tex = new Texture2D(w, h, TextureFormat.RGBA32, false) { wrapMode = TextureWrapMode.Clamp, filterMode = FilterMode.Bilinear };
            var pixels = new Color32[w * h];
            for (int y = 0; y < h; y++)
                for (int x = 0; x < w; x++)
                    pixels[y * w + x] = inside(x, y, w, h) ? new Color32(255, 255, 255, 255) : new Color32(255, 255, 255, 0);
            tex.SetPixels32(pixels);
            tex.Apply();
            return Sprite.Create(tex, new Rect(0, 0, w, h), new Vector2(0.5f, 0.5f), 100f, 0, SpriteMeshType.FullRect, new Vector4(20, 20, 20, 20));
        }

        private static bool InsideEllipse(int x, int y, int w, int h)
        {
            float nx = (x + 0.5f) / w * 2f - 1f;
            float ny = (y + 0.5f) / h * 2f - 1f;
            return nx * nx + ny * ny <= 1f;
        }

        private static bool InsideRoundedRect(int x, int y, int w, int h, int r)
        {
            int cx = Mathf.Clamp(x, r, w - 1 - r);
            int cy = Mathf.Clamp(y, r, h - 1 - r);
            int dx = x - cx, dy = y - cy;
            return dx * dx + dy * dy <= r * r;
        }
    }
}
