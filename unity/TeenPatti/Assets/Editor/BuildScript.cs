using System;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using UnityEditor;
using UnityEditor.Build;
using UnityEditor.Build.Reporting;
using UnityEngine;

namespace TeenPatti.Editor
{
    [Serializable]
    public sealed class BuildInfo
    {
        public string packageName;
        public string version;
        public int versionCode;
        public string file;
        public string format;
        public long sizeBytes;
        public string sha256;
        public string builtAtUtc;
    }

    /// <summary>
    /// Command-line build entry points used by GitHub Actions:
    ///   Unity -batchmode -executeMethod TeenPatti.Editor.BuildScript.BuildApk
    ///   Unity -batchmode -executeMethod TeenPatti.Editor.BuildScript.BuildAab
    /// Release signing uses a keystore supplied through environment variables (GitHub Secrets). Nothing is
    /// committed, and an unsigned or debug-signed release is never produced: the build fails instead.
    /// </summary>
    public static class BuildScript
    {
        public const string PackageName = "com.ishor22.teenpatti";
        public const string ProductVersion = "1.0.0";
        private const string Scene = "Assets/Scenes/Bootstrap.unity";

        /// <summary>
        /// Installable TEST APK: Development build, Unity's automatic debug signing, no custom keystore.
        /// Output: Builds/TeenPatti-v1.0.0-test.apk. Not for store publishing.
        /// </summary>
        public static void BuildTestApk()
        {
            ConfigureCommon(versionCode: 1);
            PlayerSettings.Android.useCustomKeystore = false;
            EditorUserBuildSettings.buildAppBundle = false;
            EditorUserBuildSettings.SwitchActiveBuildTarget(BuildTargetGroup.Android, BuildTarget.Android);
            string outDir = Path.Combine(Path.GetDirectoryName(Application.dataPath), "Builds");
            Directory.CreateDirectory(outDir);
            string output = Path.Combine(outDir, $"TeenPatti-v{ProductVersion}-test.apk");
            var options = new BuildPlayerOptions
            {
                scenes = new[] { Scene },
                locationPathName = output,
                target = BuildTarget.Android,
                options = BuildOptions.Development,
            };
            BuildReport report = BuildPipeline.BuildPlayer(options);
            if (report.summary.result != BuildResult.Succeeded)
                Fail($"Test build failed: {report.summary.result}, errors: {report.summary.totalErrors}");
            WriteBuildInfo(output, 1, "apk");
            Debug.Log("Built " + output);
            EditorApplication.Exit(0);
        }

        /// <summary>Shared player settings for every Android build.</summary>
        private static void ConfigureCommon(int versionCode)
        {
            PlayerSettings.productName = "Teen Patti";
            PlayerSettings.companyName = "Ishor22";
            PlayerSettings.SetApplicationIdentifier(BuildTargetGroup.Android, PackageName);
            PlayerSettings.bundleVersion = ProductVersion;
            PlayerSettings.Android.bundleVersionCode = versionCode;
            PlayerSettings.defaultInterfaceOrientation = UIOrientation.Portrait;
            PlayerSettings.allowedAutorotateToPortrait = true;
            PlayerSettings.allowedAutorotateToLandscapeLeft = false;
            PlayerSettings.allowedAutorotateToLandscapeRight = false;
            PlayerSettings.allowedAutorotateToPortraitUpsideDown = false;
            PlayerSettings.SetScriptingBackend(BuildTargetGroup.Android, ScriptingImplementation.IL2CPP);
            PlayerSettings.Android.targetArchitectures = AndroidArchitecture.ARM64;
            PlayerSettings.Android.minSdkVersion = AndroidSdkVersions.AndroidApiLevel24;
            PlayerSettings.Android.targetSdkVersion = AndroidSdkVersions.AndroidApiLevel35;
            PlayerSettings.Android.forceInternetPermission = false;
            PlayerSettings.Android.forceSDCardPermission = false;
            ApplyIcon();
        }

        [MenuItem("Teen Patti/Build/Android APK")]
        public static void BuildApk() => Build(appBundle: false);

        [MenuItem("Teen Patti/Build/Android AAB")]
        public static void BuildAab() => Build(appBundle: true);

        private static void Build(bool appBundle)
        {
            string keystore = Env("ANDROID_KEYSTORE_PATH");
            string storePass = Env("ANDROID_KEYSTORE_PASS");
            string alias = Env("ANDROID_KEY_ALIAS");
            string aliasPass = Env("ANDROID_KEY_ALIAS_PASS");
            if (keystore == null || storePass == null || alias == null || aliasPass == null)
                Fail("Release signing secrets are missing. Set ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASS, ANDROID_KEY_ALIAS and ANDROID_KEY_ALIAS_PASS.");
            if (!File.Exists(keystore)) Fail("Keystore file not found at " + keystore);

            // v1.0.0 ships as versionCode 1. Later releases must raise it; the build number is passed in explicitly.
            int versionCode = int.TryParse(Env("BUILD_NUMBER") ?? "1", out int n) ? n : 1;

            PlayerSettings.productName = "Teen Patti";
            PlayerSettings.companyName = "Ishor22";
            PlayerSettings.SetApplicationIdentifier(BuildTargetGroup.Android, PackageName);
            PlayerSettings.bundleVersion = ProductVersion;
            PlayerSettings.Android.bundleVersionCode = versionCode;
            PlayerSettings.defaultInterfaceOrientation = UIOrientation.Portrait;
            PlayerSettings.allowedAutorotateToPortrait = true;
            PlayerSettings.allowedAutorotateToLandscapeLeft = false;
            PlayerSettings.allowedAutorotateToLandscapeRight = false;
            PlayerSettings.allowedAutorotateToPortraitUpsideDown = false;
            PlayerSettings.SetScriptingBackend(BuildTargetGroup.Android, ScriptingImplementation.IL2CPP);
            PlayerSettings.Android.targetArchitectures = AndroidArchitecture.ARM64;
            PlayerSettings.Android.minSdkVersion = AndroidSdkVersions.AndroidApiLevel24;
            PlayerSettings.Android.targetSdkVersion = AndroidSdkVersions.AndroidApiLevel35;
            // Only the permissions the game needs: vibration (declared by Unity when Handheld.Vibrate is used).
            PlayerSettings.Android.forceInternetPermission = false;
            PlayerSettings.Android.forceSDCardPermission = false;
            ApplyIcon();
            PlayerSettings.Android.useCustomKeystore = true;
            PlayerSettings.Android.keystoreName = keystore;
            PlayerSettings.Android.keystorePass = storePass;
            PlayerSettings.Android.keyaliasName = alias;
            PlayerSettings.Android.keyaliasPass = aliasPass;
            EditorUserBuildSettings.buildAppBundle = appBundle;
            EditorUserBuildSettings.SwitchActiveBuildTarget(BuildTargetGroup.Android, BuildTarget.Android);

            string ext = appBundle ? "aab" : "apk";
            // Project root is the parent of Assets, whatever the working directory of the Unity process is.
            string outDir = Path.Combine(Path.GetDirectoryName(Application.dataPath), "Builds");
            Directory.CreateDirectory(outDir);
            string output = Path.Combine(outDir, $"TeenPatti-v{ProductVersion}.{ext}");

            var options = new BuildPlayerOptions
            {
                scenes = new[] { Scene },
                locationPathName = output,
                target = BuildTarget.Android,
                options = BuildOptions.None,
            };
            BuildReport report = BuildPipeline.BuildPlayer(options);
            if (report.summary.result != BuildResult.Succeeded)
                Fail($"Build failed: {report.summary.result}, errors: {report.summary.totalErrors}");

            WriteBuildInfo(output, versionCode, ext);
            Debug.Log("Built " + output);
            EditorApplication.Exit(0);
        }

        /// <summary>Sets the launcher icon from Assets/Art/AppIcon.png (original artwork in the repository).</summary>
        private static void ApplyIcon()
        {
            var icon = AssetDatabase.LoadAssetAtPath<Texture2D>("Assets/Art/AppIcon.png");
            if (icon == null) Fail("Assets/Art/AppIcon.png is missing or not imported as a texture.");
            PlayerSettings.SetIcons(NamedBuildTarget.Android, new[] { icon }, IconKind.Any);
        }

        /// <summary>Writes size and SHA-256 next to the artefact. The website and release notes read this file.</summary>
        private static void WriteBuildInfo(string file, int versionCode, string ext)
        {
            string hash;
            using (var sha = SHA256.Create())
            using (var stream = File.OpenRead(file))
                hash = BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();
            var info = new BuildInfo
            {
                packageName = PackageName,
                version = ProductVersion,
                versionCode = versionCode,
                file = Path.GetFileName(file),
                format = ext,
                sizeBytes = new FileInfo(file).Length,
                sha256 = hash,
                builtAtUtc = DateTime.UtcNow.ToString("o"),
            };
            File.WriteAllText(Path.Combine(Path.GetDirectoryName(file), $"build-info-{ext}.json"), JsonUtility.ToJson(info, true));
        }

        private static string Env(string name)
        {
            var v = Environment.GetEnvironmentVariable(name);
            return string.IsNullOrWhiteSpace(v) ? null : v;
        }

        private static void Fail(string message)
        {
            Debug.LogError(message);
            EditorApplication.Exit(1);
            throw new InvalidOperationException(message);
        }
    }
}
