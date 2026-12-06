# Keep the bundled Latin OCR implementation used by native code and reflection.
-keep class com.google.android.libraries.vision.visionkit.pipeline.** { *; }
-keep class com.google.mlkit.vision.text.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_bundled_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
-keep class com.google.android.gms.dynamite.descriptors.com.google.mlkit.dynamite.** { *; }
