# Keep Play Billing so Play Console can read the library version from the APK.
-keep class com.android.billingclient.** { *; }
-keep class com.google.android.play.core.** { *; }
-dontwarn com.android.billingclient.**
