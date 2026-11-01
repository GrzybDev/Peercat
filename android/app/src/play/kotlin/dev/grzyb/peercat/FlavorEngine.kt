package dev.grzyb.peercat

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin
import io.flutter.plugins.webviewflutter.WebViewFlutterPlugin

/** What a build adds to Flutter's engine; the Google Play build adds the ad card. */
object FlavorEngine {
    private const val AD_CARD = "peercatCard"

    /**
     * Prepares the engine of Peercat's screen.
     *
     * @param engine the engine.
     * @param context the screen.
     */
    fun configure(engine: FlutterEngine, context: Context) {
        // google_mobile_ads brings webview_flutter only for registerWebView,
        // which Peercat never calls, and its instance manager wakes the main
        // thread every 3 s for as long as the engine lives.
        engine.plugins.remove(WebViewFlutterPlugin::class.java)
        GoogleMobileAdsPlugin.registerNativeAdFactory(engine, AD_CARD, AdCardFactory(context))
    }

    /**
     * Undoes [configure] when the screen lets go of the engine.
     *
     * @param engine the engine.
     */
    fun cleanUp(engine: FlutterEngine) {
        GoogleMobileAdsPlugin.unregisterNativeAdFactory(engine, AD_CARD)
    }
}
