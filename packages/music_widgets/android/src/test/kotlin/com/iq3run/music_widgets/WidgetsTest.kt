package com.iq3run.music_widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import android.os.Bundle
import android.view.View
import android.view.View.MeasureSpec
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.RemoteViews
import android.widget.TextView
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class WidgetsTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val song = Playback("朝", "花子", null, playing = true, permille = 250)

    /** As the home screen shows it, in a widget of this size. */
    private fun RemoteViews.show(widthDp: Int, heightDp: Int): View {
        val density = context.resources.displayMetrics.density
        val parent = FrameLayout(context)
        val view = apply(context, parent)
        parent.addView(view)
        val width = (widthDp * density).toInt()
        val height = (heightDp * density).toInt()
        parent.measure(
            MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY),
        )
        parent.layout(0, 0, width, height)
        return view
    }

    /** Views that are not, or only partly, visible. */
    private fun cutOff(view: View): List<String> {
        if (view !is ViewGroup) return emptyList()
        return (0 until view.childCount).map(view::getChildAt).flatMap {
            val fits = it.width > 0 && it.height > 0 &&
                it.left >= 0 && it.right <= view.width &&
                it.top >= 0 && it.bottom <= view.height
            (if (fits) emptyList() else listOf("$it in $view")) + cutOff(it)
        }
    }

    /** Every view in [view] with its place, to see what takes the room. */
    private fun sizes(view: View, indent: String = "\n"): String = "$indent$view" +
        if (view is ViewGroup) {
            (0 until view.childCount).joinToString("") { sizes(view.getChildAt(it), "$indent  ") }
        } else {
            ""
        }

    private fun assertFits(view: View) =
        assertEquals(emptyList(), cutOff(view), sizes(view))

    @Test
    fun playbackFitsAtItsSmallestSizes() {
        // The tests run without a Japanese font, and what is shown instead is
        // much higher.
        val song = song.copy(title = "Morning", artist = "Hanako")
        assertFits(
            PlaybackWidget.render(context, song, R.layout.music_widgets_playback).show(180, 128),
        )
        assertFits(
            PlaybackWidget.render(context, song, R.layout.music_widgets_playback_compact)
                .show(250, 56),
        )
    }

    @Test
    fun showsTheSong() {
        val view = PlaybackWidget.render(context, song, R.layout.music_widgets_playback)
            .show(300, 130)
        assertEquals("朝", view.findViewById<TextView>(R.id.title).text)
        assertEquals("花子", view.findViewById<TextView>(R.id.artist).text)
        assertEquals(250, view.findViewById<ProgressBar>(R.id.progress).progress)
        assertEquals("一時停止", view.findViewById<View>(R.id.play).contentDescription)
    }

    @Test
    fun buttonsSendTheirCommands() {
        val view = PlaybackWidget.render(context, song, R.layout.music_widgets_playback)
            .show(300, 130)
        for (button in listOf(R.id.previous, R.id.play, R.id.next)) {
            view.findViewById<View>(button).performClick()
        }
        // They stay in the queue: receiving them would start the app.
        assertEquals(
            listOf("PREVIOUS", "TOGGLE", "NEXT"),
            shadowOf(RuntimeEnvironment.getApplication()).broadcastIntents.map { it.action },
        )
    }

    @Test
    fun lowWidgetsUseOneRow() {
        fun compact(height: Int) = PlaybackWidget.isCompact(
            context,
            Bundle().apply { putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height) },
        )
        assertTrue(compact(70))
        assertFalse(compact(140))
        assertFalse(PlaybackWidget.isCompact(context, Bundle()), "height not known yet")
    }

    @Test
    fun remembersWhatToShow() {
        val store = WidgetStore(context)
        assertEquals(Playback(), store.playback)
        assertEquals(emptyList(), store.playlists)
        store.playback = song
        assertEquals(song, WidgetStore(context).playback)
        store.playback = Playback()
        assertEquals(Playback(), store.playback)
    }

    @Test
    fun listsPlaylists() {
        WidgetStore(context).playlists = listOf(
            Playlist("favorites", "お気に入り", 3, null),
            Playlist("1", "通勤", 12, "/gone.jpg"),
        )
        val rows = PlaylistRows(context).apply { onDataSetChanged() }
        assertEquals(2, rows.count)
        val row = rows.getViewAt(1).show(250, 56)
        assertFits(row)
        assertEquals("通勤", row.findViewById<TextView>(R.id.title).text)
        assertEquals("12曲", row.findViewById<TextView>(R.id.artist).text)
        // The list may have become shorter.
        rows.getViewAt(5)
        PlaylistsWidget.render(context).show(250, 180)
    }
}
