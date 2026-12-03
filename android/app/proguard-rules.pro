# Hecwa Release R8 / ProGuard Keep Rules
# Preserves Gson TypeToken reflection used by flutter_local_notifications scheduled alarms.
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken

# Preserve SoLoud, Camera, Speech & Record native bridge classes
-keep class com.alnitak.flutter_soloud.** { *; }
-keep class com.llfbandit.record.** { *; }
-keep class com.csdcorp.speech_to_text.** { *; }
-dontwarn javax.annotation.**
-dontwarn org.slf4j.**
