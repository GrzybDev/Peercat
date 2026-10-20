package dev.grzyb.peercat

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import com.dexterous.flutterlocalnotifications.FlutterLocalNotificationsPlugin
import com.github.dart_lang.jni.JniPlugin
import com.github.dart_lang.jni_flutter.JniFlutterPlugin
import com.it_nomads.fluttersecurestorage.FlutterSecureStoragePlugin
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** The schedule of Peercat's checks of the servers in the background. */
object BackgroundChecks {
    const val CHANNEL = "dev.grzyb.peercat/background"
    private const val WORK = "check"
    private const val PREFERENCES = "background_checks"
    private const val PERIOD = "period"
    private const val PLANNED = "planned"

    /**
     * Plans the checks the user's settings ask for; WorkManager hears of a
     * plan only when it changes.
     *
     * @param context the app's context.
     * @param minutes the time between checks, or 0 for none.
     */
    fun plan(context: Context, minutes: Long) {
        val preferences = preferences(context)
        if (preferences.getLong(PLANNED, -1) == minutes) {
            // A force stop of the app drops its jobs, and WorkManager puts them
            // back only as it starts, which on-demand initialisation leaves
            // until it is first used.
            if (minutes > 0) Thread { WorkManager.getInstance(context) }.start()
            return
        }
        preferences.edit().putLong(PLANNED, minutes).apply()
        schedule(context, minutes)
    }

    /**
     * Has WorkManager check every [minutes] from now on, unless it already
     * does.
     *
     * @param context the app's context.
     * @param minutes the time between checks, or 0 for none.
     */
    fun schedule(context: Context, minutes: Long) {
        if (period(context) == minutes) return
        val work = WorkManager.getInstance(context)
        if (minutes == 0L) {
            work.cancelUniqueWork(WORK)
        } else {
            val request = PeriodicWorkRequest.Builder(
                CheckWorker::class.java,
                minutes,
                TimeUnit.MINUTES,
            ).setConstraints(
                Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build(),
            ).build()
            work.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.UPDATE, request)
        }
        preferences(context).edit().putLong(PERIOD, minutes).apply()
    }

    private fun period(context: Context) = preferences(context).getLong(PERIOD, 0)

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
}

/**
 * One check of the servers: in the app's running engine when there is one,
 * otherwise in an engine of its own with only the plugins the check uses.
 */
class CheckWorker(context: Context, parameters: WorkerParameters) :
    Worker(context, parameters) {

    override fun doWork(): Result {
        val done = CountDownLatch(1)
        var next = -1L
        var headless: FlutterEngine? = null
        val main = Handler(Looper.getMainLooper())
        main.post {
            if (LiveMode.isRunning) {
                done.countDown()
                return@post
            }
            val reply = object : MethodChannel.Result {
                override fun success(result: Any?) {
                    next = (result as? Number)?.toLong() ?: -1
                    done.countDown()
                }

                override fun error(code: String, message: String?, details: Any?) {
                    done.countDown()
                }

                override fun notImplemented() {
                    done.countDown()
                }
            }
            val engine = MainActivity.attached
            if (engine != null) {
                MethodChannel(engine.dartExecutor.binaryMessenger, BackgroundChecks.CHANNEL)
                    .invokeMethod("check", null, reply)
            } else {
                headless = start { minutes ->
                    next = minutes
                    done.countDown()
                }
            }
        }
        done.await(LIMIT_MINUTES, TimeUnit.MINUTES)
        main.post { headless?.destroy() }
        if (next >= 0) BackgroundChecks.schedule(applicationContext, next)
        return Result.success()
    }

    private fun start(onChecked: (Long) -> Unit): FlutterEngine {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val engine = FlutterEngine(applicationContext, null, false)
        engine.plugins.add(
            setOf(
                SharedPreferencesPlugin(),
                JniPlugin(),
                JniFlutterPlugin(),
                FlutterSecureStoragePlugin(),
                FlutterLocalNotificationsPlugin(),
            ),
        )
        MethodChannel(engine.dartExecutor.binaryMessenger, BackgroundChecks.CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "checked") {
                    result.success(null)
                    onChecked((call.arguments as? Number)?.toLong() ?: 0)
                } else {
                    result.notImplemented()
                }
            }
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundCheck"),
        )
        return engine
    }

    private companion object {
        // WorkManager stops a worker after ten minutes.
        const val LIMIT_MINUTES = 5L
    }
}
