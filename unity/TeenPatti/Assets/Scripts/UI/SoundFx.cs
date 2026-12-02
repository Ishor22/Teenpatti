using System.Collections.Generic;
using UnityEngine;

namespace TeenPatti.UI
{
    public enum Sfx { Deal, Chip, Pack, Win, Turn }

    /// <summary>
    /// Original sound effects synthesised at runtime (no audio files to license). Muted when the
    /// device is in silent mode or the player turns sound off in Settings.
    /// </summary>
    public static class SoundFx
    {
        public static bool Enabled = true;
        private static AudioSource _source;
        private static readonly Dictionary<Sfx, AudioClip> Clips = new Dictionary<Sfx, AudioClip>();

        public static void Attach(MonoBehaviour host)
        {
            if (_source == null) _source = host.gameObject.AddComponent<AudioSource>();
            _source.playOnAwake = false;
        }

        public static void Play(Sfx kind)
        {
            if (!Enabled || _source == null) return;
            if (!Clips.TryGetValue(kind, out var clip))
            {
                clip = Synthesize(kind);
                Clips[kind] = clip;
            }
            _source.PlayOneShot(clip, 0.6f);
        }

        private static AudioClip Synthesize(Sfx kind)
        {
            const int rate = 22050;
            float duration;
            float[] samples;
            switch (kind)
            {
                case Sfx.Deal: duration = 0.10f; samples = Tone(rate, duration, 1400f, 0f, 18f); break;
                case Sfx.Chip: duration = 0.08f; samples = Tone(rate, duration, 2600f, 0.0f, 40f, noise: true); break;
                case Sfx.Pack: duration = 0.18f; samples = Tone(rate, duration, 320f, 0.0f, 12f); break;
                case Sfx.Turn: duration = 0.22f; samples = Tone(rate, duration, 880f, 0f, 9f); break;
                default:
                    // Win: a short rising arpeggio.
                    duration = 0.6f;
                    samples = new float[(int)(rate * duration)];
                    float[] notes = { 523f, 659f, 784f, 1046f };
                    for (int i = 0; i < samples.Length; i++)
                    {
                        float t = i / (float)rate;
                        int n = Mathf.Min(notes.Length - 1, (int)(t / 0.14f));
                        float local = t - n * 0.14f;
                        samples[i] = Mathf.Sin(2f * Mathf.PI * notes[n] * t) * Mathf.Exp(-local * 9f) * 0.5f;
                    }
                    break;
            }
            var clip = AudioClip.Create(kind.ToString(), samples.Length, 1, rate, false);
            clip.SetData(samples, 0);
            return clip;
        }

        private static float[] Tone(int rate, float seconds, float freq, float _, float decay, bool noise = false)
        {
            var s = new float[(int)(rate * seconds)];
            var rnd = new System.Random(7);
            for (int i = 0; i < s.Length; i++)
            {
                float t = i / (float)rate;
                float env = Mathf.Exp(-t * decay);
                float v = noise ? (float)(rnd.NextDouble() * 2 - 1) : Mathf.Sin(2f * Mathf.PI * freq * t);
                s[i] = v * env * 0.5f;
            }
            return s;
        }
    }
}
