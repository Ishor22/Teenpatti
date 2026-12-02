// Compile-only stand-ins for the subset of the Unity API used by Assets/Scripts/UI.
// They let the UI code be type-checked outside the Unity editor. They do NOT model engine behaviour.
using System;
using System.Collections;
using System.Collections.Generic;

namespace UnityEngine
{
    public struct Vector2 { public float x, y; public Vector2(float x, float y) { this.x = x; this.y = y; }
        public static Vector2 zero => new Vector2(0, 0); public static Vector2 one => new Vector2(1, 1);
        public static Vector2 operator +(Vector2 a, Vector2 b) => new Vector2(a.x + b.x, a.y + b.y);
        public static Vector2 operator -(Vector2 a, Vector2 b) => new Vector2(a.x - b.x, a.y - b.y);
        public static Vector2 operator *(Vector2 a, float s) => new Vector2(a.x * s, a.y * s);
        public static Vector2 Lerp(Vector2 a, Vector2 b, float t) => new Vector2(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t); }
    public struct Vector3 { public float x, y, z; public Vector3(float x) { this.x = x; y = x; z = x; } public Vector3(float x, float y, float z) { this.x = x; this.y = y; this.z = z; }
        public static Vector3 one => new Vector3(1, 1, 1); public static Vector3 zero => new Vector3(0, 0, 0); }
    public struct Quaternion { public static Quaternion Euler(float x, float y, float z) => new Quaternion(); }
    public struct Vector4 { public float x, y, z, w; public Vector4(float x, float y, float z, float w) { this.x = x; this.y = y; this.z = z; this.w = w; } }
    public struct Rect { public float x, y, width, height; public Rect(float x, float y, float w, float h) { this.x = x; this.y = y; width = w; height = h; } }
    public struct Color { public float r, g, b, a; public Color(float r, float g, float b, float a = 1f) { this.r = r; this.g = g; this.b = b; this.a = a; }
        public static Color white => new Color(1, 1, 1, 1); public static Color black => new Color(0, 0, 0, 1); public static Color gray => new Color(0.5f, 0.5f, 0.5f, 1);
        public static Color HSVToRGB(float h, float s, float v) => new Color(v, v, v, 1); }
    public struct Color32 { public Color32(byte r, byte g, byte b, byte a) { } }
    public static class Mathf
    {
        public const float PI = 3.14159265f;
        public static float Clamp(float v, float min, float max) => v < min ? min : v > max ? max : v;
        public static int Clamp(int v, int min, int max) => v < min ? min : v > max ? max : v;
        public static float Abs(float v) => Math.Abs(v); public static int Abs(int v) => Math.Abs(v);
        public static float Min(float a, float b) => Math.Min(a, b); public static int Min(int a, int b) => Math.Min(a, b);
        public static float Max(float a, float b) => Math.Max(a, b);
        public static float Sin(float v) => (float)Math.Sin(v); public static float Exp(float v) => (float)Math.Exp(v);
        public static float SmoothStep(float a, float b, float t) => a + (b - a) * t * t * (3 - 2 * t);
    }
    public static class Time { public static float unscaledTime => 0f; public static float unscaledDeltaTime => 0f; public static int frameCount => 0; }
    public static class Vector2Ext { }
    public static class Debug { public static void LogException(Exception e) { } public static void Log(object o) { } }
    public static class Application { public static int targetFrameRate { get; set; } public static void OpenURL(string u) { } }
    public static class Input { public static bool multiTouchEnabled { get; set; } }
    public static class PlayerPrefs
    {
        public static string GetString(string k, string d) => d; public static void SetString(string k, string v) { }
        public static bool HasKey(string k) => false; public static int GetInt(string k, int d) => d; public static void SetInt(string k, int v) { }
        public static void Save() { }
    }
    public enum TextureFormat { RGBA32 }
    public enum TextureWrapMode { Clamp }
    public enum FilterMode { Bilinear }
    public enum SpriteMeshType { FullRect }
    public enum RenderMode { ScreenSpaceOverlay }
    public enum TextAnchor { UpperLeft, MiddleLeft, MiddleCenter }
    public enum FontStyle { Normal, Bold }
    public enum HorizontalWrapMode { Wrap }
    public enum VerticalWrapMode { Truncate, Overflow }
    public class Object
    {
        public static void Destroy(Object o) { }
        public string name { get; set; }
    }
    public class Texture2D : Object
    {
        public Texture2D(int w, int h, TextureFormat f, bool mips) { }
        public TextureWrapMode wrapMode { get; set; } public FilterMode filterMode { get; set; }
        public void SetPixels32(Color32[] p) { } public void Apply() { }
    }
    public class Sprite : Object
    {
        public static Sprite Create(Texture2D t, Rect r, Vector2 pivot, float ppu, uint extrude, SpriteMeshType m, Vector4 border) => new Sprite();
    }
    public class Font : Object { }
    public static class Resources { public static T GetBuiltinResource<T>(string path) where T : Object => null; }
    public class AudioClip : Object
    {
        public static AudioClip Create(string n, int len, int ch, int freq, bool stream) => new AudioClip();
        public void SetData(float[] data, int offset) { }
    }
    public class AudioSource : Behaviour
    {
        public bool playOnAwake { get; set; } public bool loop { get; set; } public float volume { get; set; }
        public AudioClip clip { get; set; } public bool isPlaying => false;
        public void PlayOneShot(AudioClip c, float v) { } public void Play() { } public void Stop() { }
    }
    public static class Handheld { public static void Vibrate() { } }
    public class WaitForSeconds { public WaitForSeconds(float s) { } }
    public class Behaviour : Component { }
    public class Component : Object
    {
        public GameObject gameObject => null;
        public Transform transform => null;
        public T GetComponent<T>() where T : Component => null;
        public T GetComponentInChildren<T>() where T : Component => null;
    }
    public class MonoBehaviour : Behaviour
    {
        protected virtual void Awake() { }
        protected virtual void Update() { }
        protected virtual void OnEnable() { }
        protected virtual void OnDestroy() { }
        public Coroutine StartCoroutine(IEnumerator routine) => null;
        public void Destroy(Object o) { }
        public new T GetComponent<T>() where T : Component => null;
    }
    public class Coroutine { }
    public class GameObject : Object
    {
        public GameObject(string name) { }
        public GameObject(string name, params Type[] components) { }
        public Transform transform => null;
        public bool activeSelf => true;
        public void SetActive(bool v) { }
        public T AddComponent<T>() where T : Component => null;
        public T GetComponent<T>() where T : Component => null;
    }
    public class Transform : Component
    {
        public int childCount => 0;
        public Transform GetChild(int i) => null;
        public void SetParent(Transform p, bool worldPositionStays) { }
        public Vector3 localScale { get; set; }
    }
    public class RectTransform : Transform
    {
        public Vector2 anchorMin { get; set; } public Vector2 anchorMax { get; set; }
        public Vector2 offsetMin { get; set; } public Vector2 offsetMax { get; set; }
        public Vector2 anchoredPosition { get; set; }
        public Quaternion localRotation { get; set; }
    }
    public class Graphic : Component
    {
        public Color color { get; set; }
        public bool raycastTarget { get; set; }
        public RectTransform rectTransform => null;
    }
    public static class ComponentExt { }
}

namespace UnityEngine.UI
{
    using UnityEngine.Events;
    public class Image : Graphic { public Sprite sprite { get; set; } }
    public class Text : Graphic
    {
        public Font font { get; set; } public string text { get; set; } public int fontSize { get; set; }
        public TextAnchor alignment { get; set; } public FontStyle fontStyle { get; set; }
        public HorizontalWrapMode horizontalOverflow { get; set; } public VerticalWrapMode verticalOverflow { get; set; }
    }
    public class Outline : Component { }
    public class InputField : Component
    {
        public string text { get; set; } public Text textComponent { get; set; } public Graphic placeholder { get; set; }
    }
    public class Button : Component
    {
        public class ButtonClickedEvent { public void AddListener(UnityAction a) { } }
        public Graphic targetGraphic { get; set; }
        public ButtonClickedEvent onClick { get; } = new ButtonClickedEvent();
        public bool interactable { get; set; }
    }
    public class Canvas : Component { public RenderMode renderMode { get; set; } }
    public class CanvasScaler : Component
    {
        public enum ScaleMode { ConstantPixelSize, ScaleWithScreenSize }
        public ScaleMode uiScaleMode { get; set; } public Vector2 referenceResolution { get; set; } public float matchWidthOrHeight { get; set; }
    }
    public class GraphicRaycaster : Component { }
}

namespace UnityEngine.Events
{
    public delegate void UnityAction();
}

namespace UnityEngine.EventSystems
{
    public class EventSystem : UnityEngine.Component { }
}

namespace UnityEngine.InputSystem
{
    public class KeyControl { public bool wasPressedThisFrame => false; }
    public class Keyboard : UnityEngine.Object
    {
        public static Keyboard current => null;
        public KeyControl escapeKey => null;
    }
}

namespace UnityEngine.InputSystem.UI
{
    public class InputSystemUIInputModule : UnityEngine.Component { }
}
