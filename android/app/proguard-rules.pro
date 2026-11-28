# Flutter wrapper & embedding classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep Google Play Core classes used by in_app_review / split installs (if added)
-dontwarn com.google.android.play.core.**
-keep class com.google.android.play.core.** { *; }

# ML Kit on-device OCR keep rules (smart_ocr_ai_bridge)
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
