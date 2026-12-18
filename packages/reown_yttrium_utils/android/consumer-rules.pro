# Please add these rules to your existing keep rules in order to suppress warnings.
# This is generated automatically by the Android Gradle plugin.
-dontwarn com.sun.jna.Callback
-dontwarn com.sun.jna.Library
-dontwarn com.sun.jna.Native
-dontwarn com.sun.jna.Pointer
-dontwarn com.sun.jna.Structure$ByValue
-dontwarn com.sun.jna.Structure$FieldOrder
-dontwarn com.sun.jna.Structure
-dontwarn com.sun.jna.internal.Cleaner$Cleanable
-dontwarn com.sun.jna.internal.Cleaner

# Preserve JNA classes and native methods
-keep class com.sun.jna.** { *; }
-keepclassmembers class com.sun.jna.** { *; }

# Preserve JNI-related classes (if your plugin uses them directly)
-keepclasseswithmembernames,includedescriptorclasses class * { native <methods>; }

# Please add these rules to your existing keep rules in order to suppress warnings.
# This is generated automatically by the Android Gradle plugin.
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication
-dontwarn com.google.android.play.core.splitinstall.SplitInstallManager
-dontwarn com.google.android.play.core.splitinstall.SplitInstallManagerFactory
-dontwarn com.google.android.play.core.splitinstall.SplitInstallRequest$Builder
-dontwarn com.google.android.play.core.splitinstall.SplitInstallRequest
-dontwarn com.google.android.play.core.splitinstall.SplitInstallStateUpdatedListener
-dontwarn com.google.android.play.core.splitinstall.SplitInstallSessionState
-dontwarn com.google.android.play.core.tasks.OnFailureListener
-dontwarn com.google.android.play.core.tasks.OnSuccessListener
-dontwarn com.google.android.play.core.tasks.Task

-dontwarn java.awt.Component
-dontwarn java.awt.GraphicsEnvironment
-dontwarn java.awt.HeadlessException
-dontwarn java.awt.Window

-dontwarn javax.lang.model.element.Modifier

# Keep all plugin-related classes
-keep class com.reown.reown_yttrium_utils.** { *; }
#-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }
-keep class io.flutter.embedding.engine.plugins.** { *; }

# Ensure FlutterPlugin classes are not stripped
-keep class io.flutter.plugin.common.MethodChannel { *; }
-keep class io.flutter.embedding.engine.FlutterEngine { *; }

# Avoid stripping Pigeon-generated bindings (if used)
-keep class dev.flutter.pigeon.** { *; }

#### From Kotlin SDK

# Preserve all annotations (JNA and other libraries)
-keepattributes *Annotation*

# Preserve this plugin's uniffi generated classes. Scoped to yttrium_utils
# so other uniffi bindings in the app (e.g. yttrium_wcpay, which ships its
# own consumer rules) can still be shrunk.
-keep class uniffi.yttrium_utils.** { *; }
-keep class uniffi.uniffi_yttrium_utils.** { *; }

# The native library calls the vendored rustls-platform-verifier classes
# (org/rustls/platformverifier/CertificateVerifier, VerificationResult) by
# name over JNI. No Kotlin code references them, so without this R8 removes
# them.
-keep class org.rustls.platformverifier.** { *; }
