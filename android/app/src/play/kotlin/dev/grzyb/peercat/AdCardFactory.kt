package dev.grzyb.peercat

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.view.LayoutInflater
import android.view.View
import android.widget.Button
import android.widget.ImageView
import android.widget.TextView
import com.google.android.libraries.ads.mobile.sdk.nativead.MediaView
import com.google.android.libraries.ads.mobile.sdk.nativead.NativeAd
import com.google.android.libraries.ads.mobile.sdk.nativead.NativeAdView
import io.flutter.FlutterInjector
import io.flutter.plugins.googlemobileads.NativeAdFactory
import kotlin.math.roundToInt

/**
 * Draws AdMob's native ads as one of Peercat's cards, in the colours and the
 * label text that Dart hands over, so a theme change needs a new ad.
 *
 * @param context the screen the cards appear on.
 */
class AdCardFactory(private val context: Context) : NativeAdFactory {
    private val density = context.resources.displayMetrics.density

    // Peercat's font comes from the Flutter assets, so the card reads like the
    // rest of the app.
    private val font: Typeface? = runCatching {
        val asset = FlutterInjector.instance().flutterLoader()
            .getLookupKeyForAsset("assets/fonts/archivo/Archivo-Variable.ttf")
        Typeface.createFromAsset(context.assets, asset)
    }.getOrNull()

    override fun createNativeAd(
        nativeAd: NativeAd,
        customOptions: MutableMap<String, Any>?,
    ): NativeAdView {
        val options = customOptions.orEmpty()
        fun color(key: String) = (options[key] as? Number)?.toInt() ?: Color.GRAY
        fun rounded(radius: Int, fill: Int) = GradientDrawable().apply {
            cornerRadius = radius * density
            setColor(fill)
        }
        fun TextView.style(colour: String, weight: Int) {
            setTextColor(color(colour))
            font?.let { typeface = it }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                fontVariationSettings = "'wght' $weight"
            }
        }

        val view = LayoutInflater.from(context).inflate(R.layout.ad_card, null) as NativeAdView
        view.findViewById<View>(R.id.ad_card).background = rounded(18, color("surface")).apply {
            setStroke(density.roundToInt().coerceAtLeast(1), color("line"))
        }
        view.findViewById<TextView>(R.id.ad_badge).apply {
            text = options["badge"] as? String
            style("ink2", 700)
            background = rounded(6, color("sunk"))
        }
        val advertiser = view.findViewById<TextView>(R.id.ad_advertiser).apply {
            text = nativeAd.advertiser
            style("ink2", 400)
            visibility = if (nativeAd.advertiser.isNullOrEmpty()) View.GONE else View.VISIBLE
        }
        val headline = view.findViewById<TextView>(R.id.ad_headline).apply {
            text = nativeAd.headline
            style("ink", 700)
        }
        val body = view.findViewById<TextView>(R.id.ad_body).apply {
            text = nativeAd.body
            style("ink2", 400)
        }
        val icon = view.findViewById<ImageView>(R.id.ad_icon).apply {
            setImageDrawable(nativeAd.icon?.drawable)
            background = rounded(7, color("sunk"))
            clipToOutline = true
            visibility = if (nativeAd.icon == null) View.GONE else View.VISIBLE
        }
        val media = view.findViewById<MediaView>(R.id.ad_media).apply {
            background = rounded(12, color("sunk"))
            clipToOutline = true
        }
        val action = view.findViewById<Button>(R.id.ad_call_to_action).apply {
            text = nativeAd.callToAction
            style("ink", 650)
            background = rounded(12, color("sunk"))
            visibility = if (nativeAd.callToAction.isNullOrEmpty()) View.INVISIBLE else View.VISIBLE
        }
        view.headlineView = headline
        view.bodyView = body
        view.advertiserView = advertiser
        view.iconView = icon
        view.callToActionView = action
        view.registerNativeAd(nativeAd, media)
        return view
    }
}
