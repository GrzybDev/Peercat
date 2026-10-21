package dev.grzyb.peercat

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.os.Build
import android.os.Bundle
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.util.Size
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import java.util.concurrent.Executors
import kotlin.math.min

/**
 * A full-screen camera that reads one QR code and returns its text. CameraX
 * shows the picture and zxing-core reads it, both free software, and neither
 * loads before the user asks to scan. The texts come from the app, in its
 * language.
 */
class QrScanActivity : ComponentActivity() {
    private lateinit var root: FrameLayout
    private lateinit var preview: PreviewView
    private lateinit var torch: ImageButton
    private val analysis = Executors.newSingleThreadExecutor()
    private var camera: Camera? = null
    private var torchOn = false
    private var denied = false

    @Volatile
    private var found = false

    private val askCamera =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) start() else deny()
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        root = FrameLayout(this).apply { setBackgroundColor(BACKGROUND) }
        preview = PreviewView(this).apply { scaleType = PreviewView.ScaleType.FILL_CENTER }
        root.addView(preview, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
        root.addView(FinderView(this, text(EXTRA_HINT)), FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
        root.addView(topBar(), FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        setContentView(root)
        when {
            checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED -> start()
            // Asked only once: turned while the system asks, the new activity
            // still gets the answer, and asking again would get an empty one
            // at once.
            savedInstanceState == null -> askCamera.launch(Manifest.permission.CAMERA)
            savedInstanceState.getBoolean(STATE_DENIED) -> deny()
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean(STATE_DENIED, denied)
    }

    override fun onDestroy() {
        analysis.shutdown()
        super.onDestroy()
    }

    private fun topBar(): View {
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(4), dp(4), dp(4), dp(4))
        }
        bar.addView(iconButton(R.drawable.ic_scan_close, text(EXTRA_CLOSE)) { finish() })
        bar.addView(
            TextView(this).apply {
                text = text(EXTRA_TITLE)
                setTextColor(Color.WHITE)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
                setPadding(dp(8), 0, dp(8), 0)
            },
            LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f),
        )
        torch = iconButton(R.drawable.ic_scan_flashlight_off, text(EXTRA_TORCH)) {
            torchOn = !torchOn
            camera?.cameraControl?.enableTorch(torchOn)
            torch.setImageResource(
                if (torchOn) R.drawable.ic_scan_flashlight_on else R.drawable.ic_scan_flashlight_off,
            )
        }.apply { visibility = View.INVISIBLE }
        bar.addView(torch)
        // The picture runs under the status bar; the buttons stay below it.
        ViewCompat.setOnApplyWindowInsetsListener(bar) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.setPadding(bars.left + dp(4), bars.top + dp(4), bars.right + dp(4), dp(4))
            insets
        }
        return bar
    }

    private fun iconButton(icon: Int, label: String, onClick: () -> Unit) =
        ImageButton(this).apply {
            setImageResource(icon)
            contentDescription = label
            background = null
            setPadding(dp(12), dp(12), dp(12), dp(12))
            setOnClickListener { onClick() }
        }

    private fun start() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            val provider = future.get()
            val selector = listOf(CameraSelector.DEFAULT_BACK_CAMERA, CameraSelector.DEFAULT_FRONT_CAMERA)
                .firstOrNull { provider.hasCamera(it) }
            if (selector == null) {
                showMessage(text(EXTRA_NO_CAMERA))
                return@addListener
            }
            val shown = Preview.Builder().build().also {
                it.setSurfaceProvider(preview.surfaceProvider)
            }
            // A dense code on a monitor needs about three pixels per module;
            // 720p gives that and keeps each frame cheap to read.
            val frames = ImageAnalysis.Builder()
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .setResolutionSelector(
                    ResolutionSelector.Builder().setResolutionStrategy(
                        ResolutionStrategy(
                            Size(1280, 720),
                            ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                        ),
                    ).build(),
                )
                .build()
                .also { it.setAnalyzer(analysis, ::read) }
            provider.unbindAll()
            camera = provider.bindToLifecycle(this, selector, shown, frames).also {
                if (it.cameraInfo.hasFlashUnit()) torch.visibility = View.VISIBLE
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun deny() {
        denied = true
        showMessage(text(EXTRA_DENIED))
    }

    private fun read(image: ImageProxy) {
        image.use {
            if (found) return
            val plane = it.planes[0]
            val bytes = ByteArray(plane.buffer.remaining()).also { data -> plane.buffer.get(data) }
            val text = QrFrames.read(bytes, plane.rowStride, it.width, it.height) ?: return
            found = true
            runOnUiThread { finishWith(text) }
        }
    }

    private fun finishWith(text: String) {
        root.performHapticFeedback(
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                HapticFeedbackConstants.CONFIRM
            } else {
                HapticFeedbackConstants.VIRTUAL_KEY
            },
        )
        setResult(RESULT_OK, Intent().putExtra(EXTRA_TEXT, text))
        finish()
    }

    private fun showMessage(message: String) {
        root.addView(
            TextView(this).apply {
                text = message
                setTextColor(Color.WHITE)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
                gravity = Gravity.CENTER
                setPadding(dp(32), 0, dp(32), 0)
            },
            FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT, Gravity.CENTER),
        )
    }

    private fun text(extra: String) = intent.getStringExtra(extra).orEmpty()

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    /** The dimmed picture around a clear square, its corners and the hint below it. */
    private class FinderView(context: Context, private val hint: String) : View(context) {
        private val density = resources.displayMetrics.density
        private val scrim = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = SCRIM }
        private val corners = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = 4 * density
            strokeCap = Paint.Cap.ROUND
        }
        private val hintPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = HINT
            textSize = TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_SP,
                14f,
                resources.displayMetrics,
            )
        }
        private val hole = RectF()
        private val arc = RectF()
        private val path = Path()

        override fun onDraw(canvas: Canvas) {
            val side = min(min(width, height) * 0.68f, 280 * density)
            val left = (width - side) / 2
            val top = height * 0.42f - side / 2
            hole.set(left, top, left + side, top + side)
            val radius = 20 * density
            path.reset()
            path.fillType = Path.FillType.EVEN_ODD
            path.addRect(0f, 0f, width.toFloat(), height.toFloat(), Path.Direction.CW)
            path.addRoundRect(hole, radius, radius, Path.Direction.CW)
            canvas.drawPath(path, scrim)
            val arm = 28 * density
            for ((x, y, dx, dy) in listOf(
                listOf(hole.left, hole.top, 1f, 1f),
                listOf(hole.right, hole.top, -1f, 1f),
                listOf(hole.left, hole.bottom, 1f, -1f),
                listOf(hole.right, hole.bottom, -1f, -1f),
            )) {
                canvas.drawLine(x, y + dy * radius, x, y + dy * arm, corners)
                canvas.drawLine(x + dx * radius, y, x + dx * arm, y, corners)
                arc.set(
                    min(x, x + dx * 2 * radius),
                    min(y, y + dy * 2 * radius),
                    maxOf(x, x + dx * 2 * radius),
                    maxOf(y, y + dy * 2 * radius),
                )
                val start = when {
                    dx > 0 && dy > 0 -> 180f
                    dx < 0 && dy > 0 -> 270f
                    dx > 0 -> 90f
                    else -> 0f
                }
                canvas.drawArc(arc, start, 90f, false, corners)
            }
            val textWidth = (width - 64 * density).toInt().coerceAtLeast(1)
            val layout = StaticLayout.Builder.obtain(hint, 0, hint.length, hintPaint, textWidth)
                .setAlignment(Layout.Alignment.ALIGN_CENTER)
                .build()
            canvas.save()
            canvas.translate(32 * density, hole.bottom + 28 * density)
            layout.draw(canvas)
            canvas.restore()
        }
    }

    companion object {
        const val EXTRA_TEXT = "text"
        const val EXTRA_TITLE = "title"
        const val EXTRA_HINT = "hint"
        const val EXTRA_CLOSE = "close"
        const val EXTRA_TORCH = "torch"
        const val EXTRA_DENIED = "denied"
        const val EXTRA_NO_CAMERA = "noCamera"

        private const val STATE_DENIED = "cameraDenied"

        // The app's darkest surface, under and around the picture.
        private const val BACKGROUND = 0xFF0B0F14.toInt()
        private const val SCRIM = 0x8C0B0F14.toInt()
        private const val HINT = 0xD9FFFFFF.toInt()
    }
}
