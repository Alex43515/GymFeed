# Please add these rules to your existing keep rules in order to suppress warnings.
# This is generated automatically by the Android Gradle plugin.
-dontwarn com.google.errorprone.annotations.CanIgnoreReturnValue
-dontwarn com.google.errorprone.annotations.CheckReturnValue
-dontwarn com.google.errorprone.annotations.Immutable
-dontwarn com.google.errorprone.annotations.RestrictedApi
-dontwarn javax.annotation.Nullable
-dontwarn javax.annotation.concurrent.GuardedBy
-dontwarn org.bouncycastle.jce.provider.BouncyCastleProvider
-dontwarn org.bouncycastle.pqc.jcajce.provider.BouncyCastlePQCProvider
-keep class org.xmlpull.v1.** { *; }
-keep class com.flutterflow.gymfeedofficial.LiveCoachVoiceSelection { *; }
-keep class com.flutterflow.gymfeedofficial.LiveCoachAudio { *; }

# MediaPipe uses JNI, generated protobuf reflection and Flogger's caller lookup.
# R8 can otherwise break Graph's static initializer in a signed release build.
# Keep Flogger too: keeping only MediaPipe does not preserve caller discovery.
-keep class com.google.mediapipe.** { *; }
-keep class com.google.common.flogger.** { *; }
-keepclassmembers class * extends com.google.protobuf.GeneratedMessageLite { *; }
# Optional graph-profiler/template protos are not shipped by tasks-vision.
# These SDK APIs are unused by Live Coach; do not hide other missing classes.
-dontwarn com.google.mediapipe.proto.CalculatorProfileProto$CalculatorProfile
-dontwarn com.google.mediapipe.proto.GraphTemplateProto$CalculatorGraphTemplate





