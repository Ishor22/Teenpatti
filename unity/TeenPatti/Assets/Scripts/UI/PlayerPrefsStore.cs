using TeenPatti.Core;
using UnityEngine;

namespace TeenPatti.UI
{
    /// <summary>Stores practice chips and settings on the device. Nothing is sent over the network.</summary>
    public sealed class PlayerPrefsStore : IKeyValueStore
    {
        public bool TryGetLong(string key, out long value)
        {
            try
            {
                if (!PlayerPrefs.HasKey(key)) { value = 0; return false; }
                value = long.Parse(PlayerPrefs.GetString(key, "0"), System.Globalization.CultureInfo.InvariantCulture);
                return true;
            }
            catch (System.Exception)
            {
                value = 0;
                return false;
            }
        }

        public void SetLong(string key, long value)
        {
            try
            {
                PlayerPrefs.SetString(key, value.ToString(System.Globalization.CultureInfo.InvariantCulture));
                PlayerPrefs.Save();
            }
            catch (System.Exception)
            {
                // Storage can be unavailable; the balance then lasts for this session only.
            }
        }
    }

    /// <summary>Sound, music and vibration switches. Defaults are on.</summary>
    public static class AppSettings
    {
        private const string SoundKey = "tp.settings.sound";
        private const string MusicKey = "tp.settings.music";
        private const string VibrationKey = "tp.settings.vibration";

        public static bool Sound { get; set; } = true;
        public static bool Music { get; set; } = true;
        public static bool Vibration { get; set; } = true;

        public static void Load()
        {
            Sound = GetBool(SoundKey, true);
            Music = GetBool(MusicKey, true);
            Vibration = GetBool(VibrationKey, true);
        }

        public static void Save()
        {
            SetBool(SoundKey, Sound);
            SetBool(MusicKey, Music);
            SetBool(VibrationKey, Vibration);
        }

        private static bool GetBool(string key, bool fallback)
        {
            try { return PlayerPrefs.GetInt(key, fallback ? 1 : 0) == 1; }
            catch (System.Exception) { return fallback; }
        }

        private static void SetBool(string key, bool value)
        {
            try { PlayerPrefs.SetInt(key, value ? 1 : 0); PlayerPrefs.Save(); }
            catch (System.Exception) { }
        }

        /// <summary>Short haptic tap for a won pot or a pack. Only if the player allows vibration.</summary>
        public static void Vibrate()
        {
            if (Vibration) Handheld.Vibrate();
        }
    }

    /// <summary>A quiet looping background track, generated at runtime (no licensed music).</summary>
    public static class MusicPlayer
    {
        private static AudioSource _source;

        public static void Attach(MonoBehaviour host)
        {
            if (_source == null)
            {
                _source = host.gameObject.AddComponent<AudioSource>();
                _source.loop = true;
                _source.playOnAwake = false;
                _source.volume = 0.12f;
                _source.clip = Synthesize();
            }
            Refresh();
        }

        /// <summary>Applies the Music setting: plays when on, stops when off.</summary>
        public static void Refresh()
        {
            if (_source == null) return;
            if (AppSettings.Music && !_source.isPlaying) _source.Play();
            if (!AppSettings.Music && _source.isPlaying) _source.Stop();
        }

        private static AudioClip Synthesize()
        {
            const int rate = 22050;
            const float seconds = 16f;
            // A slow four-chord loop (C, Am, F, G) so the clip repeats without an audible seam.
            float[][] chords = { new[] { 261.6f, 329.6f, 392.0f }, new[] { 220f, 261.6f, 329.6f }, new[] { 174.6f, 220f, 261.6f }, new[] { 196f, 246.9f, 293.7f } };
            var samples = new float[(int)(rate * seconds)];
            for (int i = 0; i < samples.Length; i++)
            {
                float t = i / (float)rate;
                int chord = Mathf.Min(chords.Length - 1, (int)(t / 4f));
                float local = t - chord * 4f;
                float env = Mathf.Min(1f, local / 0.8f) * Mathf.Min(1f, (4f - local) / 0.8f);
                float v = 0f;
                foreach (var f in chords[chord]) v += Mathf.Sin(2f * Mathf.PI * f * t);
                samples[i] = v / chords[chord].Length * env * 0.5f;
            }
            var clip = AudioClip.Create("TableMusic", samples.Length, 1, rate, false);
            clip.SetData(samples, 0);
            return clip;
        }
    }
}
