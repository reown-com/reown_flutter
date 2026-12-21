# R8 rules for apps that use walletconnect_pay.
#
# Copy of yttrium-wcpay's own consumer rules (reown-com/yttrium#528), which
# no yttrium-wcpay release ships yet: the 0.10.60 AAR has no proguard.txt.
# Without them R8 strips the JNA Structure fields of the uniffi bindings and
# WalletConnectPayJson(...) throws "Structure class
# uniffi.yttrium_wcpay.UniffiRustCallStatus has unknown or zero size".
# Remove this file's rules once yttrium-wcpay is bumped to a release that
# includes #528.
#
# JNA binds native functions, Structure fields (by @FieldOrder name) and
# Callback methods by reflection, so JNA and every class that extends it
# (the bindings' Library interface, RustBuffer and the other Structures,
# the Callbacks) must keep their names and members. The rest of the uniffi
# bindings can be shrunk to what the app calls.
-dontwarn java.awt.**
-keepattributes RuntimeVisibleAnnotations
-keep class com.sun.jna.** { *; }
-keep class * extends com.sun.jna.** { *; }
