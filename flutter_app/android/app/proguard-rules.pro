# =============================================================================
# Smart Wheelchair 3D — Android R8 / ProGuard Keep Rules
# =============================================================================
# Flutter Gradle Plugin enables R8 full mode (isMinifyEnabled = true) for
# release APKs. In R8 full mode, ML Kit's consumer rules keep ComponentRegistrar
# class names without keeping their public no-arg <init>() constructors, so
# Firebase Components fails to instantiate CommonComponentRegistrar,
# VisionCommonRegistrar, and FaceRegistrar via reflection. That leaves
# MlKitContext / SharedPrefManager uninitialized and makes every camera frame
# fail in InputImage.fromByteArray with:
#   PlatformException(InputImageConverterError, java.lang.NullPointerException:
#   Attempt to invoke virtual method 'java.lang.Class java.lang.Object.getClass()'
#   on a null object reference)
# =============================================================================

# 1. Keep Firebase / ML Kit ComponentRegistrar classes AND their no-arg constructors
-keep class * implements com.google.firebase.components.ComponentRegistrar {
    public <init>();
    *;
}
-keep class com.google.firebase.components.** { *; }

# 2. Keep Google ML Kit Vision Common, Face Detection, and bundled native bindings
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face_bundled.** { *; }
-keep class com.google.android.gms.vision.** { *; }
-keep class com.google.android.datatransport.** { *; }

# 3. Keep Flutter ML Kit plugin MethodChannel bridge classes
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google_mlkit_face_detection.** { *; }

# 4. Keep Flutter Camera (Camera2 & CameraX) and Bluetooth BLE plugin classes
-keep class io.flutter.plugins.camera.** { *; }
-keep class io.flutter.plugins.camerax.** { *; }
-keep class com.lib.flutter_blue_plus.** { *; }

# 5. Keep native JNI methods intact across all classes
-keepclasseswithmembernames class * {
    native <methods>;
}

# 6. Avoid spurious R8 warnings for optional Play Services / ML Kit modules
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**
-dontwarn com.google.firebase.**
