#!/usr/bin/env bash
# Runs inside the Android emulator job. 1) installs the exact universal APK built from the release AAB and
# drives it through every bot count (release_ui_test.py); 2) runs the Dart on-device tests in profile mode (AOT;
# Flutter's test driver cannot attach to release builds), twice, across an app restart.
set -euo pipefail
pkg=com.ishor22.teenpatti
out="$GITHUB_WORKSPACE/device-results"
mkdir -p "$out"
adb wait-for-device
adb shell getprop ro.build.version.sdk | sed 's/^/emulator API level: /'
adb shell wm size

apk=$(ls "$GITHUB_WORKSPACE"/dist/*universal*.apk | head -1)
echo "== Smoke test of $apk"
adb uninstall "$pkg" >/dev/null 2>&1 || true
adb install "$apk"
adb shell dumpsys package "$pkg" | grep -E "versionCode|versionName|targetSdk" | head -3
adb logcat -c
trap 'rc=$?; adb logcat -d > "$out/logcat-release-apk.txt" 2>/dev/null || true; if [ $rc -ne 0 ]; then echo "--- logcat (filtered) after failure"; grep -E "AndroidRuntime|FATAL|ANR|flutter|Choreographer|Skipped|lowmemory|lmkd|am_kill|am_proc_died|DEBUG|libc.*Fatal" "$out/logcat-release-apk.txt" | tail -60 | cut -c1-220; adb shell dumpsys meminfo "$pkg" 2>/dev/null | head -12; fi' EXIT
python3 -I "$GITHUB_WORKSPACE/tool/ci/release_ui_test.py" "$out"
adb logcat -d > "$out/logcat-release-apk.txt"
if grep -E "FATAL EXCEPTION|ANR in $pkg" "$out/logcat-release-apk.txt"; then echo "Crash or ANR in the release APK"; exit 1; fi
adb shell am force-stop "$pkg"
adb uninstall "$pkg"

echo "== Profile-mode (AOT) on-device Dart tests"
cd "$GITHUB_WORKSPACE/app"
flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/device_flow_test.dart -d emulator-5554
adb shell am force-stop "$pkg"
flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/device_restart_test.dart -d emulator-5554
cp -r build/device_screenshots "$out/" || true
adb logcat -d > "$out/logcat-tests.txt"
echo "Device tests passed"
