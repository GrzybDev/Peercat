package dev.grzyb.peercat

import com.google.zxing.BinaryBitmap
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader

/** Reads QR codes in camera frames. */
object QrFrames {
    private val reader = QRCodeReader()

    /**
     * Returns the text of a QR code in a frame's brightness plane, or null
     * when it shows none.
     *
     * @param luminance the plane's bytes.
     * @param rowStride the bytes from one row to the next, which padding may
     * make more than [width].
     * @param width the frame's width in pixels.
     * @param height the frame's height in pixels.
     */
    fun read(luminance: ByteArray, rowStride: Int, width: Int, height: Int): String? {
        val source = PlanarYUVLuminanceSource(luminance, rowStride, height, 0, 0, width, height, false)
        return try {
            reader.decode(BinaryBitmap(HybridBinarizer(source))).text
        } catch (e: ReaderException) {
            null
        } finally {
            reader.reset()
        }
    }
}
