package com.dou.deck.ui

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.util.Base64
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.core.graphics.scale
import com.dou.deck.connection.SavedReceivers
import java.io.ByteArrayOutputStream

/** A photo as a receiver's icon, small enough to keep (and back up) in the settings. */
object ReceiverPhoto {
    private const val SIDE = 264

    /** The middle square of a picture as an icon, or null if it can't be read. Call off the main thread. */
    fun encode(resolver: ContentResolver, uri: Uri): String? = try {
        read(resolver, uri)?.let { source ->
            val side = minOf(source.width, source.height)
            val square = Bitmap.createBitmap(source, (source.width - side) / 2, (source.height - side) / 2, side, side).scale(SIDE, SIDE)
            val bytes = ByteArrayOutputStream().also { square.compress(Bitmap.CompressFormat.JPEG, 80, it) }.toByteArray()
            SavedReceivers.PHOTO + Base64.encodeToString(bytes, Base64.NO_WRAP)
        }
    } catch (_: Exception) {
        null
    }

    fun decode(icon: String): ImageBitmap? {
        if (!icon.startsWith(SavedReceivers.PHOTO)) return null
        return try {
            val bytes = Base64.decode(icon.removePrefix(SavedReceivers.PHOTO), Base64.NO_WRAP)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    private fun read(resolver: ContentResolver, uri: Uri): Bitmap? {
        if (Build.VERSION.SDK_INT >= 28) {
            // Turns the picture the right way up too
            return ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.setTargetSampleSize(sampleSize(info.size.width, info.size.height))
            }
        }
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
        options.inSampleSize = sampleSize(options.outWidth, options.outHeight)
        options.inJustDecodeBounds = false
        return resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
    }

    private fun sampleSize(width: Int, height: Int) = (minOf(width, height) / SIDE).coerceAtLeast(1)
}
