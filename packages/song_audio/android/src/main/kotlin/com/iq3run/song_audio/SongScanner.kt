package com.iq3run.song_audio

import android.content.ContentUris
import android.content.Context
import android.os.Build
import android.provider.MediaStore

/** Lists the songs that Android's media library knows about. */
internal class SongScanner(private val context: Context) {
    // The path identifies a song in playlists; it is only read, never opened.
    @Suppress("DEPRECATION")
    fun scan(): List<Map<String, Any?>> {
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val columns = buildMap {
            put("id", MediaStore.Audio.Media._ID)
            put("path", MediaStore.Audio.Media.DATA)
            put("title", MediaStore.Audio.Media.TITLE)
            put("artist", MediaStore.Audio.Media.ARTIST)
            put("album", MediaStore.Audio.Media.ALBUM)
            put("albumId", MediaStore.Audio.Media.ALBUM_ID)
            put("track", MediaStore.Audio.Media.TRACK)
            put("year", MediaStore.Audio.Media.YEAR)
            put("durationMs", MediaStore.Audio.Media.DURATION)
            put("addedAt", MediaStore.Audio.Media.DATE_ADDED)
            put("modifiedAt", MediaStore.Audio.Media.DATE_MODIFIED)
            put("size", MediaStore.Audio.Media.SIZE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                put("genre", MediaStore.Audio.Media.GENRE)
            }
        }
        val texts = setOf("path", "title", "artist", "album", "genre")
        val songs = ArrayList<Map<String, Any?>>()
        context.contentResolver.query(
            collection,
            columns.values.toTypedArray(),
            "${MediaStore.Audio.Media.IS_MUSIC} != 0",
            null,
            null,
        )?.use { cursor ->
            val indices = columns.mapValues { cursor.getColumnIndexOrThrow(it.value) }
            while (cursor.moveToNext()) {
                val song = indices.mapValuesTo(HashMap<String, Any?>()) { (name, index) ->
                    when {
                        cursor.isNull(index) -> null
                        name in texts -> cursor.getString(index)
                        else -> cursor.getLong(index)
                    }
                }
                val id = song.remove("id") as Long
                song["uri"] = ContentUris.withAppendedId(collection, id).toString()
                if (song["path"] != null) songs.add(song)
            }
        } ?: error("The media library did not answer")
        return songs
    }
}
