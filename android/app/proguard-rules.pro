# Hecwa Release R8 / ProGuard Keep Rules
# Preserves Gson TypeToken reflection used by flutter_local_notifications scheduled alarms.
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken

# Preserve LiteRT-LM / dart:ffi native bindings
-keep class com.google.ai.edge.** { *; }
-keep class org.tensorflow.** { *; }
