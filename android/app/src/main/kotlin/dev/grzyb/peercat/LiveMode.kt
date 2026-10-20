package dev.grzyb.peercat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Live mode: [LiveService] keeps the app's engine, cached under [ENGINE],
 * running while the app is not in front, with a lasting notification.
 */
object LiveMode {
    const val CHANNEL = "dev.grzyb.peercat/live"
    const val ENGINE = "live"

    /** Whether the service holds the engine. */
    val isRunning: Boolean
        get() = FlutterEngineCache.getInstance().contains(ENGINE)

    /** The notification's latest texts. */
    internal var texts = Texts("", "", "", "")

    /** The notification's texts, which Dart chooses. */
    data class Texts(val channel: String, val title: String, val body: String, val stop: String)

    /**
     * Answers Dart's calls on [CHANNEL] from the engine of the app's screen.
     *
     * @param context the app's context.
     * @param engine the engine the service keeps running.
     * @param call the call.
     * @param result receives the answer.
     */
    fun handle(context: Context, engine: FlutterEngine, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "show" -> {
                texts = Texts(
                    call.argument<String>("channel").orEmpty(),
                    call.argument<String>("title").orEmpty(),
                    call.argument<String>("body").orEmpty(),
                    call.argument<String>("stop").orEmpty(),
                )
                if (isRunning) {
                    LiveService.notify(context)
                    result.success(null)
                    return
                }
                FlutterEngineCache.getInstance().put(ENGINE, engine)
                val start = Intent(context, LiveService::class.java)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(start)
                    } else {
                        context.startService(start)
                    }
                    result.success(null)
                } catch (e: IllegalStateException) {
                    // Android refuses a start from the background.
                    FlutterEngineCache.getInstance().remove(ENGINE)
                    result.error("refused", e.message, null)
                }
            }
            "stop" -> {
                context.stopService(Intent(context, LiveService::class.java))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}

/**
 * The foreground service of live mode. It takes no wake lock, so the engine
 * runs while the screen is on; Android ends a data sync after six hours a
 * day.
 */
class LiveService : Service() {
    private var network: ConnectivityManager.NetworkCallback? = null
    private var metered = false

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == stopAction(this)) {
            send("stopped", null)
            stopSelf()
            return START_NOT_STICKY
        }
        if (!LiveMode.isRunning) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(ID, notification(this), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(ID, notification(this))
        }
        if (network == null) follow()
        sendState(running = true)
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        network?.let { getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it) }
        network = null
        sendState(running = false)
        val engine = FlutterEngineCache.getInstance().get(LiveMode.ENGINE)
        FlutterEngineCache.getInstance().remove(LiveMode.ENGINE)
        // Without a screen nothing else holds the engine.
        if (engine != null && MainActivity.attached !== engine) engine.destroy()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun follow() {
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                val now = !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                if (now == metered) return
                metered = now
                main.post { sendState(running = true) }
            }
        }
        getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(callback)
        network = callback
    }

    private fun sendState(running: Boolean) =
        send("state", mapOf("running" to running, "metered" to metered))

    private fun send(method: String, argument: Any?) {
        val engine = FlutterEngineCache.getInstance().get(LiveMode.ENGINE) ?: return
        MethodChannel(engine.dartExecutor.binaryMessenger, LiveMode.CHANNEL)
            .invokeMethod(method, argument)
    }

    companion object {
        private const val ID = 0x5045
        private const val NOTIFICATIONS = "live"
        private val main = Handler(Looper.getMainLooper())

        private fun stopAction(context: Context) = "${context.packageName}.STOP_LIVE"

        /**
         * Shows the notification with the texts Dart chose last.
         *
         * @param context the app's context.
         */
        fun notify(context: Context) {
            context.getSystemService(NotificationManager::class.java).notify(ID, notification(context))
        }

        private fun notification(context: Context): Notification {
            val texts = LiveMode.texts
            val open = PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val stop = PendingIntent.getService(
                context,
                0,
                Intent(context, LiveService::class.java).setAction(stopAction(context)),
                PendingIntent.FLAG_IMMUTABLE,
            )
            return builder(context, texts.channel)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(texts.title)
                .setContentText(texts.body)
                .setContentIntent(open)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .addAction(Notification.Action.Builder(null, texts.stop, stop).build())
                .build()
        }

        private fun builder(context: Context, channel: String): Notification.Builder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.getSystemService(NotificationManager::class.java).createNotificationChannel(
                    NotificationChannel(NOTIFICATIONS, channel, NotificationManager.IMPORTANCE_LOW),
                )
                Notification.Builder(context, NOTIFICATIONS)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context).setPriority(Notification.PRIORITY_LOW)
            }
    }
}
