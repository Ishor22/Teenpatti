# R8 rules for the Teen Patti release build.
# Flutter's Gradle plugin adds the rules the engine and plugins need; these keep the app's own entry point.
-keep class com.ishor22.teenpatti.MainActivity { *; }
# Flutter references Play Core classes for deferred components, which this app does not use.
-dontwarn com.google.android.play.core.**
