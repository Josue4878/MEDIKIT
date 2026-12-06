package com.example.medikit

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Build
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException
import java.util.concurrent.ExecutionException

internal object MlKitOcrChannel {
    private const val maxImageSide = 2600

    fun register(messenger: BinaryMessenger) {
        var recognizer: TextRecognizer? = null
        val channel = MethodChannel(
            messenger,
            "medikit/mlkit_ocr",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        )
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "read" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("OCR_IMAGE", "Missing image path", null)
                            return@setMethodCallHandler
                        }
                        val bitmap = decode(File(path))
                        try {
                            val client = recognizer ?: TextRecognition
                                .getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                                .also { recognizer = it }
                            val recognized = Tasks.await(client.process(InputImage.fromBitmap(bitmap, 0)))
                            result.success(recognized.text)
                        } finally {
                            bitmap.recycle()
                        }
                    }
                    "close" -> {
                        val client = recognizer
                        recognizer = null
                        client?.close()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                val cause = if (error is ExecutionException) error.cause ?: error else error
                val code = when (cause) {
                    is MlKitException -> "MLKIT_${cause.errorCode}"
                    is IOException, is SecurityException -> "OCR_IMAGE"
                    else -> "OCR_ENGINE"
                }
                Log.w("MEDIKIT_OCR", "OCR failed: $code", cause)
                result.error(code, cause.message, null)
            } catch (error: LinkageError) {
                Log.e("MEDIKIT_OCR", "Could not load ML Kit", error)
                result.error("OCR_NATIVE", error.message, null)
            }
        }
    }

    private fun decode(file: File): Bitmap {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                return ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
                    val size = info.size
                    val longSide = maxOf(size.width, size.height)
                    if (longSide > maxImageSide) {
                        decoder.setTargetSize(
                            maxOf(1, (size.width.toLong() * maxImageSide / longSide).toInt()),
                            maxOf(1, (size.height.toLong() * maxImageSide / longSide).toInt()),
                        )
                    }
                }
            } catch (_: IOException) {
                // BitmapFactory can decode some files rejected by ImageDecoder.
            }
        }

        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, options)
        if (options.outWidth <= 0 || options.outHeight <= 0) throw IOException("Unsupported or unreadable image")
        val sample = Integer.highestOneBit(maxOf(1, maxOf(options.outWidth, options.outHeight) / maxImageSide))
        options.inJustDecodeBounds = false
        options.inSampleSize = sample
        options.inPreferredConfig = Bitmap.Config.ARGB_8888
        val bitmap = BitmapFactory.decodeFile(file.path, options) ?: throw IOException("Could not decode image")
        val orientation = try {
            ExifInterface(file.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        } catch (_: IOException) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val transform = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> transform.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> transform.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> transform.setScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { transform.setRotate(90f); transform.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_90 -> transform.setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> { transform.setRotate(-90f); transform.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_270 -> transform.setRotate(-90f)
        }
        if (transform.isIdentity) return bitmap
        return try {
            Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, transform, true)
        } finally {
            bitmap.recycle()
        }
    }
}
