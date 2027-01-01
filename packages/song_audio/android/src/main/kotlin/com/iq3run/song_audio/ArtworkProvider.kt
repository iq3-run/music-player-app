package com.iq3run.song_audio

import android.content.ContentProvider
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException

/**
 * Hands cover pictures, and nothing else, to apps that can't read this app's files, such as
 * Android Auto. They are extracted when first asked for.
 */
class ArtworkProvider : ContentProvider() {
    override fun onCreate() = true

    override fun getType(uri: Uri) = "image/jpeg"

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        val key = uri.lastPathSegment?.let(ArtworkKey::parse)
        if (mode != "r" || key == null) throw FileNotFoundException("$uri")
        val context = requireNotNull(context)
        val path = try {
            song(context, key)?.let { ArtworkCache(context).file(it, "$key") }
        } catch (e: IOException) {
            throw FileNotFoundException("$uri: $e")
        } catch (e: SecurityException) {
            throw FileNotFoundException("$uri: $e")
        }
        return ParcelFileDescriptor.open(
            File(path ?: throw FileNotFoundException("$uri")),
            ParcelFileDescriptor.MODE_READ_ONLY,
        )
    }

    private fun song(context: Context, key: ArtworkKey): Uri? {
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        if (!key.isAlbum) return ContentUris.withAppendedId(collection, key.id)
        return context.contentResolver.query(
            collection,
            arrayOf(MediaStore.Audio.Media._ID),
            "${MediaStore.Audio.Media.ALBUM_ID} = ? AND ${MediaStore.Audio.Media.IS_MUSIC} != 0",
            arrayOf("${key.id}"),
            null,
        )?.use {
            if (it.moveToFirst()) ContentUris.withAppendedId(collection, it.getLong(0)) else null
        }
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ) = 0

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0
}

/** What `Song.artworkKey` says in Dart. Strict, as it becomes a file's name. */
internal data class ArtworkKey(val isAlbum: Boolean, val id: Long) {
    override fun toString() = (if (isAlbum) "album-" else "song-") + id

    companion object {
        fun parse(text: String): ArtworkKey? {
            val (kind, id) = Regex("(album|song)-([0-9]{1,19})").matchEntire(text)?.destructured
                ?: return null
            return id.toLongOrNull()?.let { ArtworkKey(kind == "album", it) }
        }
    }
}
