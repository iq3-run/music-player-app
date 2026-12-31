package com.iq3run.song_audio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.util.Size
import java.io.File
import java.io.IOException
import kotlin.math.max

/** Cover pictures, extracted once and kept as files for the app and Android. */
internal class ArtworkCache(private val context: Context) {
    /** [key] must be safe as a file name. Null if the song has no picture. */
    fun file(uri: Uri, key: String): String? {
        val folder = File(context.cacheDir, "artwork").apply { mkdirs() }
        val file = File(folder, "$key.jpg")
        if (file.exists()) return file.path
        val picture = embedded(uri) ?: thumbnail(uri) ?: return null
        val temporary = File.createTempFile(key, ".tmp", folder)
        temporary.outputStream().use { picture.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        if (!temporary.renameTo(file)) throw IOException("Could not store the picture")
        return file.path
    }

    private fun embedded(uri: Uri): Bitmap? {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, uri)
            return retriever.embeddedPicture?.let(::decode)
        } catch (_: RuntimeException) {
            return null
        } finally {
            retriever.release()
        }
    }

    private fun thumbnail(uri: Uri): Bitmap? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        return try {
            context.contentResolver.loadThumbnail(uri, Size(MAX_SIDE, MAX_SIDE), null)
        } catch (_: IOException) {
            null
        }
    }

    private fun decode(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val options = BitmapFactory.Options().apply {
            inSampleSize = max(1, max(bounds.outWidth, bounds.outHeight) / MAX_SIDE)
        }
        val picture = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        val scale = MAX_SIDE.toFloat() / max(picture.width, picture.height)
        if (scale >= 1) return picture
        return Bitmap.createScaledBitmap(
            picture,
            max(1, (picture.width * scale).toInt()),
            max(1, (picture.height * scale).toInt()),
            true,
        )
    }

    private companion object {
        const val MAX_SIDE = 720
    }
}
