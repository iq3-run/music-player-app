package com.iq3run.music_widgets

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

internal data class Playback(
    val title: String? = null,
    val artist: String? = null,
    val cover: String? = null,
    val playing: Boolean = false,
    val permille: Int = 0,
)

internal data class Playlist(
    val id: String,
    val name: String,
    val songCount: Int,
    val cover: String?,
)

/** What the widgets show, kept for when the app is not running. */
internal class WidgetStore(context: Context) {
    private val preferences = context.getSharedPreferences("music_widgets", Context.MODE_PRIVATE)

    var playback: Playback
        get() {
            val json = JSONObject(preferences.getString("playback", null) ?: return Playback())
            return Playback(
                title = json.text("title"),
                artist = json.text("artist"),
                cover = json.text("cover"),
                playing = json.getBoolean("playing"),
                permille = json.getInt("permille"),
            )
        }
        set(value) {
            // Null values are left out.
            val json = JSONObject()
                .put("title", value.title)
                .put("artist", value.artist)
                .put("cover", value.cover)
                .put("playing", value.playing)
                .put("permille", value.permille)
            preferences.edit().putString("playback", json.toString()).apply()
        }

    var playlists: List<Playlist>
        get() {
            val json = JSONArray(preferences.getString("playlists", null) ?: return emptyList())
            return List(json.length()) {
                val item = json.getJSONObject(it)
                Playlist(
                    id = item.getString("id"),
                    name = item.getString("name"),
                    songCount = item.getInt("songCount"),
                    cover = item.text("cover"),
                )
            }
        }
        set(value) {
            val json = JSONArray()
            for (playlist in value) {
                json.put(
                    JSONObject()
                        .put("id", playlist.id)
                        .put("name", playlist.name)
                        .put("songCount", playlist.songCount)
                        .put("cover", playlist.cover),
                )
            }
            preferences.edit().putString("playlists", json.toString()).apply()
        }

    private fun JSONObject.text(key: String): String? = if (has(key)) getString(key) else null
}
