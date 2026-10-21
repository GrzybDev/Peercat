package dev.grzyb.peercat

import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class QrFramesTest {
    // A grey 1280x720 frame whose rows carry padding, as camera planes often
    // do, with a code drawn small and off centre.
    private fun frame(text: String?): Triple<ByteArray, Int, Int> {
        val width = 1280
        val height = 720
        val stride = 1344
        val bytes = ByteArray(stride * (height - 1) + width) { 0x70 }
        if (text != null) {
            val matrix = QRCodeWriter().encode(
                text,
                BarcodeFormat.QR_CODE,
                360,
                360,
                mapOf(EncodeHintType.MARGIN to 4),
            )
            for (y in 0 until matrix.height) {
                for (x in 0 until matrix.width) {
                    bytes[(y + 200) * stride + x + 500] =
                        if (matrix[x, y]) 0x10.toByte() else 0xF0.toByte()
                }
            }
        }
        return Triple(bytes, stride, width)
    }

    @Test
    fun readsACodeInAPaddedFrame() {
        val text = "magnet:?xt=urn:btih:9b3e71c0a1d2e3f405162738495a6b7c8d9e0f1a&dn=Moonlit+Alley"
        val (bytes, stride, width) = frame(text)
        assertEquals(text, QrFrames.read(bytes, stride, width, 720))
    }

    @Test
    fun readsTheDenseCodeOfAServerTransfer() {
        val text = "PEERCAT1:" + "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".repeat(30)
        val (bytes, stride, width) = frame(text)
        assertEquals(text, QrFrames.read(bytes, stride, width, 720))
    }

    @Test
    fun findsNothingInAFrameWithoutACode() {
        val (bytes, stride, width) = frame(null)
        assertNull(QrFrames.read(bytes, stride, width, 720))
    }
}
