package com.smartcloset.app.smart_closet

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenter
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val channelName = "com.smartcloset.app/on_device_vision"
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var segmenter: SubjectSegmenter? = null

    private fun getOrCreateSegmenter(): SubjectSegmenter {
        return segmenter ?: SubjectSegmentation.getClient(
            SubjectSegmenterOptions.Builder()
                .enableForegroundBitmap()
                .build()
        ).also { segmenter = it }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "segmentForeground") {
                    val path = call.argument<String>("path")
                    val maxDimension = (call.argument<Int>("maxDimension") ?: 1080).coerceIn(64, 2048)
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing image path", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        processSegmentation(path, maxDimension, result)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun processSegmentation(
        path: String,
        maxDimension: Int,
        result: MethodChannel.Result
    ) {
        try {
            val decoded = decodeOrientedBitmap(path, maxDimension)
            if (decoded == null) {
                mainHandler.post {
                    result.error("DECODE_FAILED", "Failed to decode image", null)
                }
                return
            }

            // Preserve existing cutout stickers / transparent PNGs without re-segmenting.
            if (hasMeaningfulTransparency(decoded)) {
                val pngBytes = bitmapToPngBytes(decoded)
                decoded.recycle()
                mainHandler.post { result.success(pngBytes) }
                return
            }

            val inputImage = InputImage.fromBitmap(decoded, 0)
            getOrCreateSegmenter()
                .process(inputImage)
                .addOnSuccessListener { segResult ->
                    val fgBitmap = segResult.foregroundBitmap
                    if (fgBitmap == null || !hasForegroundPixels(fgBitmap)) {
                        decoded.recycle()
                        mainHandler.post {
                            result.error("MLKIT_EMPTY", "No foreground pixels produced", null)
                        }
                        return@addOnSuccessListener
                    }
                    executor.execute {
                        try {
                            val pngBytes = bitmapToPngBytes(fgBitmap)
                            decoded.recycle()
                            mainHandler.post { result.success(pngBytes) }
                        } catch (e: Exception) {
                            decoded.recycle()
                            mainHandler.post {
                                result.error("ENCODE_FAILED", e.message, null)
                            }
                        }
                    }
                }
                .addOnFailureListener { e ->
                    decoded.recycle()
                    mainHandler.post {
                        result.error("MLKIT_UNAVAILABLE", e.message, null)
                    }
                }
        } catch (e: Exception) {
            mainHandler.post {
                result.error("MLKIT_ERROR", e.message, null)
            }
        }
    }

    private fun decodeOrientedBitmap(path: String, maxDimension: Int): Bitmap? {
        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, boundsOpts)
        val rawW = boundsOpts.outWidth
        val rawH = boundsOpts.outHeight
        if (rawW <= 0 || rawH <= 0) return null

        var sampleSize = 1
        while ((rawW / sampleSize) > maxDimension * 2 || (rawH / sampleSize) > maxDimension * 2) {
            sampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        var bitmap = BitmapFactory.decodeFile(path, decodeOpts) ?: return null

        val matrix = exifMatrix(path)
        if (!matrix.isIdentity) {
            val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
            if (rotated != bitmap) {
                bitmap.recycle()
                bitmap = rotated
            }
        }

        val longest = max(bitmap.width, bitmap.height)
        if (longest > maxDimension) {
            val scale = maxDimension.toFloat() / longest.toFloat()
            val targetW = max(1, (bitmap.width * scale).roundToInt())
            val targetH = max(1, (bitmap.height * scale).roundToInt())
            val scaled = Bitmap.createScaledBitmap(bitmap, targetW, targetH, true)
            if (scaled != bitmap) {
                bitmap.recycle()
                bitmap = scaled
            }
        }
        return bitmap
    }

    private fun exifMatrix(path: String): Matrix {
        val matrix = Matrix()
        try {
            val exif = ExifInterface(path)
            when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> {
                    matrix.postRotate(90f)
                    matrix.postScale(-1f, 1f)
                }
                ExifInterface.ORIENTATION_TRANSVERSE -> {
                    matrix.postRotate(270f)
                    matrix.postScale(-1f, 1f)
                }
            }
        } catch (_: Exception) {
            // Non-JPEG files (e.g. PNG/WebP) may not have EXIF tags.
        }
        return matrix
    }

    private fun hasForegroundPixels(bitmap: Bitmap, minOpaque: Int = 32): Boolean {
        val w = bitmap.width
        val h = bitmap.height
        if (w <= 0 || h <= 0) return false
        val stepX = max(1, w / 120)
        val stepY = max(1, h / 120)
        var opaqueCount = 0
        var y = 0
        while (y < h) {
            var x = 0
            while (x < w) {
                if (((bitmap.getPixel(x, y) ushr 24) and 0xFF) >= 128) {
                    opaqueCount++
                    if (opaqueCount >= minOpaque) return true
                }
                x += stepX
            }
            y += stepY
        }
        return false
    }

    private fun hasMeaningfulTransparency(bitmap: Bitmap): Boolean {
        if (!bitmap.hasAlpha()) return false
        val w = bitmap.width
        val h = bitmap.height
        val stepX = max(1, w / 50)
        val stepY = max(1, h / 50)
        var sampled = 0
        var transparent = 0
        var y = 0
        while (y < h) {
            var x = 0
            while (x < w) {
                sampled++
                if (((bitmap.getPixel(x, y) ushr 24) and 0xFF) < 128) {
                    transparent++
                }
                x += stepX
            }
            y += stepY
        }
        return sampled > 0 && (transparent.toFloat() / sampled.toFloat()) >= 0.05f
    }

    private fun bitmapToPngBytes(bitmap: Bitmap): ByteArray {
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        return out.toByteArray()
    }

    override fun onDestroy() {
        segmenter?.close()
        segmenter = null
        executor.shutdown()
        super.onDestroy()
    }
}
