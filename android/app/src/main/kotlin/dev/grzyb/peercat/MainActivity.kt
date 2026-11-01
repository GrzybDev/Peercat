package dev.grzyb.peercat

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/**
 * Peercat's screen. It hands Dart the magnet links, files and text that other
 * apps open or share with Peercat, offers Peercat to them only for the kinds
 * switched on, and shares its engine with live mode and background checks.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var dartReady = false
    private val pending = mutableListOf<Pair<String, Any>>()
    private val copier = Executors.newSingleThreadExecutor()
    private var scanning: MethodChannel.Result? = null

    // While live mode runs, its engine outlives the screen and comes back to
    // the next one.
    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        FlutterEngineCache.getInstance().get(LiveMode.ENGINE)

    override fun shouldDestroyEngineWithHost(): Boolean = !LiveMode.isRunning

    // Opened links and files are what to add, never a page of the app.
    override fun shouldHandleDeeplinking(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        FlavorEngine.configure(flutterEngine, this)
        attached = flutterEngine
        dartReady = readyEngine === flutterEngine
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val context = applicationContext
        channel = MethodChannel(messenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "ready" -> {
                        readyEngine = flutterEngine
                        dartReady = true
                        deliver()
                        result.success(null)
                    }
                    "offerKinds" -> {
                        offerKinds(context, call.arguments<List<String>>().orEmpty().toSet())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(messenger, BackgroundChecks.CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "plan") {
                BackgroundChecks.plan(context, (call.arguments as? Number)?.toLong() ?: 0)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(messenger, LiveMode.CHANNEL).setMethodCallHandler { call, result ->
            LiveMode.handle(context, flutterEngine, call, result)
        }
        MethodChannel(messenger, SCAN_CHANNEL).setMethodCallHandler { call, result ->
            when {
                call.method != "scan" -> result.notImplemented()
                scanning != null -> result.error("busy", "A scan is open", null)
                else -> {
                    scanning = result
                    val texts = call.arguments<Map<String, String>>().orEmpty()
                    startActivityForResult(
                        Intent(this, QrScanActivity::class.java).apply {
                            for ((key, value) in texts) putExtra(key, value)
                        },
                        SCAN_REQUEST,
                    )
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != SCAN_REQUEST) return super.onActivityResult(requestCode, resultCode, data)
        scanning?.success(
            if (resultCode == RESULT_OK) data?.getStringExtra(QrScanActivity.EXTRA_TEXT) else null,
        )
        scanning = null
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (attached === flutterEngine) attached = null
        FlavorEngine.cleanUp(flutterEngine)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A task restored from history or recreated brings its old intent again.
        if (savedInstanceState == null &&
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0
        ) {
            receive(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    override fun onDestroy() {
        copier.shutdown()
        super.onDestroy()
    }

    private fun receive(intent: Intent) {
        val text = if (intent.action == Intent.ACTION_SEND) {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        } else {
            null
        }
        val uris = when (intent.action) {
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            Intent.ACTION_SEND -> listOfNotNull(intent.stream())
            Intent.ACTION_SEND_MULTIPLE -> intent.streams()
            else -> emptyList()
        }
        if (text == null && uris.isEmpty()) return
        // The grant to read another app's content ends with this activity, so
        // the files are copied at once, away from the main thread.
        copier.execute {
            val arguments = uris.mapNotNull { uri ->
                if (uri.scheme == "magnet") uri.toString() else copy(uri)?.path
            }
            runOnUiThread {
                if (arguments.isNotEmpty()) send("launch", arguments)
                if (!text.isNullOrBlank()) send("share", text)
            }
        }
    }

    private fun send(method: String, argument: Any) {
        pending += method to argument
        deliver()
    }

    private fun deliver() {
        val channel = channel ?: return
        if (!dartReady) return
        for ((method, argument) in pending) channel.invokeMethod(method, argument)
        pending.clear()
    }

    // Copies shared content into the cache under a name whose extension tells
    // its kind, as the add flow reads it from there.
    private fun copy(uri: Uri): File? {
        val folder = File(cacheDir, "intake").apply { mkdirs() }
        val stale = System.currentTimeMillis() - STALE_MS
        folder.listFiles()?.filter { it.lastModified() < stale }?.forEach { it.delete() }
        val target = File(folder, safeName(uri))
        return try {
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { source ->
                target.outputStream().use { sink ->
                    val buffer = ByteArray(BUFFER)
                    var total = 0L
                    while (true) {
                        val read = source.read(buffer)
                        if (read < 0) break
                        total += read
                        if (total > MAX_BYTES) throw IOException("Too large for a link file")
                        sink.write(buffer, 0, read)
                    }
                }
            }
            withExtension(target, contentResolver.getType(uri))
        } catch (e: IOException) {
            target.delete()
            null
        } catch (e: SecurityException) {
            target.delete()
            null
        }
    }

    private fun safeName(uri: Uri): String {
        val shown = try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        } catch (e: RuntimeException) {
            null
        } ?: uri.lastPathSegment
        return shown?.substringAfterLast('/')?.takeIf { it.isNotBlank() && it != ".." }
            ?: "shared"
    }

    // File managers often call a torrent or a container a stream of bytes and
    // give it no extension; the type or the first bytes tell it then.
    private fun withExtension(file: File, type: String?): File {
        if (file.extension.lowercase() in EXTENSIONS) return file
        val extension = TYPES[type] ?: sniff(file) ?: return file
        val named = File(file.parentFile, "${file.name}.$extension")
        return if (file.renameTo(named)) named else file
    }

    private fun sniff(file: File): String? {
        val buffer = ByteArray(SNIFF_BYTES)
        val count = file.inputStream().use { it.read(buffer) }
        if (count <= 0) return null
        val head = String(buffer, 0, count, Charsets.ISO_8859_1)
        return when {
            BENCODED.containsMatchIn(head) -> "torrent"
            "<metalink" in head ->
                if ("urn:ietf:params:xml:ns:metalink" in head) "meta4" else "metalink"
            "<nzb" in head -> "nzb"
            else -> null
        }
    }

    // Activity aliases list Peercat in "Open with" and the share menu; one
    // whose kinds are all switched off in the app is taken away.
    private fun offerKinds(context: Context, kinds: Set<String>) {
        val packageManager = context.packageManager
        // The manifest names the aliases after the code's package, which stays
        // when a variant changes the application id.
        val namespace = MainActivity::class.java.`package`!!.name
        for ((alias, served) in ALIASES) {
            val component = ComponentName(context, "$namespace.$alias")
            val state = if (served.any { it in kinds }) {
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            }
            if (packageManager.getComponentEnabledSetting(component) != state) {
                packageManager.setComponentEnabledSetting(
                    component,
                    state,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun Intent.stream(): Uri? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            getParcelableExtra(Intent.EXTRA_STREAM)
        }

    @Suppress("DEPRECATION")
    private fun Intent.streams(): List<Uri> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            getParcelableArrayListExtra(Intent.EXTRA_STREAM)
        }.orEmpty()

    companion object {
        /** The engine of the screen, while one shows. */
        @Volatile
        var attached: FlutterEngine? = null

        // The engine whose Dart listens for links and files.
        private var readyEngine: FlutterEngine? = null

        private const val CHANNEL = "dev.grzyb.peercat/system"
        private const val SCAN_CHANNEL = "dev.grzyb.peercat/qr"
        private const val SCAN_REQUEST = 7301
        private const val STALE_MS = 24 * 60 * 60 * 1000L
        private const val BUFFER = 64 * 1024
        // Torrents and link containers are small; a larger stream is no such file.
        private const val MAX_BYTES = 32L * 1024 * 1024
        private const val SNIFF_BYTES = 512
        private val BENCODED = Regex("^d\\d+:")
        private val EXTENSIONS = setOf(
            "torrent", "dlc", "ccf", "rsdf", "sfdl", "sft", "crawljob", "nzb", "metalink",
            "meta4", "txt",
        )
        private val TYPES = mapOf(
            "application/x-bittorrent" to "torrent",
            "application/x-nzb" to "nzb",
            "application/metalink+xml" to "metalink",
            "application/metalink4+xml" to "meta4",
            "text/plain" to "txt",
        )
        // Link containers have no MIME type of their own; they come as a
        // stream of bytes, like many a torrent.
        private val ALIASES = mapOf(
            "OpenMagnet" to setOf("magnet"),
            "OpenTorrent" to setOf("torrent"),
            "OpenNzb" to setOf("nzb"),
            "OpenMetalink" to setOf("metalink"),
            "OpenFile" to setOf("torrent", "container", "nzb", "metalink"),
        )
    }
}
