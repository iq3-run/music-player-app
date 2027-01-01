package com.iq3run.song_audio

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.util.Log
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream

/** Reads lyrics from the .lrc file next to a song, or else from its tags. */
internal class LyricsReader(private val context: Context) {
    fun read(uri: Uri, path: String): String? =
        besideSong(path)?.takeIf { it.isNotBlank() } ?: inTags(uri)

    private fun inTags(uri: Uri): String? = try {
        context.contentResolver.openFileDescriptor(uri, "r")?.use { file ->
            FileInputStream(file.fileDescriptor).use { TagLyrics(it.channel).read() }
        }
    } catch (e: IOException) {
        // Songs with damaged tags often play all the same.
        Log.w("song_audio", "No lyrics from the tags of $uri", e)
        null
    }

    private fun besideSong(path: String): String? {
        val lyrics = lyricsPath(path)
        // Newer versions of Android hide files that are not music, and need
        // the user to choose their folder.
        val file = File(lyrics)
        if (file.canRead()) return file.inputStream().use { text(it) }
        val id = documentId(lyrics) ?: return null
        for (folder in context.contentResolver.persistedUriPermissions) {
            try {
                val document = DocumentsContract.buildDocumentUriUsingTree(folder.uri, id)
                context.contentResolver.openInputStream(document)?.use { return text(it) }
            } catch (_: FileNotFoundException) {
                // No lyrics there.
            } catch (_: SecurityException) {
                // The song is outside this folder.
            } catch (_: IllegalArgumentException) {
                // The folder's memory card is gone.
            }
        }
        return null
    }

    private fun text(stream: InputStream) = LyricsText.decode(stream.readBytes())

    companion object {
        fun lyricsPath(songPath: String) =
            File(File(songPath).parentFile, "${File(songPath).nameWithoutExtension}.lrc").path

        /** How Android's file picker names the file at [path]. */
        fun documentId(path: String): String? {
            Regex("^/storage/emulated/\\d+/(.+)$").find(path)?.let {
                return "primary:${it.groupValues[1]}"
            }
            return Regex("^/storage/([^/]+)/(.+)$").find(path)?.let {
                "${it.groupValues[1]}:${it.groupValues[2]}"
            }
        }
    }
}
