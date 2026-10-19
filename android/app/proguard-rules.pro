# shared_preferences_android reaches its Kotlin API through JNI by name, and jni
# the Kotlin types of a suspend call; neither ships rules that keep them, so a
# shrunk release could not read the preferences.
-keep class io.flutter.plugins.sharedpreferences.** { *; }
-keep class kotlin.Result** { *; }
-keep class kotlin.Unit { *; }
-keep interface kotlin.coroutines.Continuation { *; }
-keep class kotlin.coroutines.intrinsics.** { *; }
