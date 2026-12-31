package com.iq3run.music_widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.res.Configuration
import android.os.Bundle
import android.widget.RemoteViews

/** The current song with its controls. */
class PlaybackWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        show(context, manager, ids, current(context))

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) = show(context, manager, intArrayOf(id), current(context))

    internal companion object {
        /** Below this height, everything goes in one row. */
        private const val FULL_HEIGHT_DP = 128

        private fun current(context: Context): Playback {
            val saved = WidgetStore(context).playback
            // The process may have ended without a chance to say so.
            return saved.copy(playing = saved.playing && MusicWidgetsPlugin.isAppRunning())
        }

        fun update(context: Context, before: Playback, now: Playback) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PlaybackWidget::class.java))
            if (ids.isEmpty()) return
            if (now != before.copy(permille = now.permille)) {
                show(context, manager, ids, now)
                return
            }
            // Without copying the picture again.
            for (id in ids) {
                val views = RemoteViews(context.packageName, layout(context, manager, id))
                views.setProgressBar(R.id.progress, 1000, now.permille, false)
                manager.partiallyUpdateAppWidget(id, views)
            }
        }

        private fun show(
            context: Context,
            manager: AppWidgetManager,
            ids: IntArray,
            playback: Playback,
        ) {
            for (id in ids) {
                manager.updateAppWidget(
                    id,
                    render(context, playback, layout(context, manager, id)),
                )
            }
        }

        private fun layout(context: Context, manager: AppWidgetManager, id: Int) =
            if (isCompact(context, manager.getAppWidgetOptions(id))) {
                R.layout.music_widgets_playback_compact
            } else {
                R.layout.music_widgets_playback
            }

        fun isCompact(context: Context, options: Bundle): Boolean {
            // The range covers both orientations: upright, a widget is at its
            // highest.
            val upright =
                context.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
            val height = options.getInt(
                if (upright) {
                    AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
                } else {
                    AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
                },
            )
            return height in 1 until FULL_HEIGHT_DP
        }

        fun render(context: Context, playback: Playback, layout: Int): RemoteViews {
            val views = RemoteViews(context.packageName, layout)
            val openApp = openAppIntent(context)
            views.setOnClickPendingIntent(android.R.id.background, openApp)
            views.setProgressBar(R.id.progress, 1000, playback.permille, false)
            val playText =
                if (playback.playing) R.string.music_widgets_pause else R.string.music_widgets_play
            views.setContentDescription(R.id.play, context.getString(playText))
            views.setImageViewResource(
                R.id.play_icon,
                if (playback.playing) R.drawable.music_widgets_pause else R.drawable.music_widgets_play,
            )
            if (playback.title == null) {
                views.setTextViewText(R.id.title, context.getString(R.string.music_widgets_no_song))
                views.setTextViewText(R.id.artist, context.getString(R.string.music_widgets_choose))
                for (button in listOf(R.id.previous, R.id.play, R.id.next)) {
                    views.setOnClickPendingIntent(button, openApp)
                }
            } else {
                views.setTextViewText(R.id.title, playback.title)
                views.setTextViewText(R.id.artist, playback.artist.orEmpty())
                views.setOnClickPendingIntent(R.id.previous, Command.PREVIOUS.intent(context))
                views.setOnClickPendingIntent(R.id.play, Command.TOGGLE.intent(context))
                views.setOnClickPendingIntent(R.id.next, Command.NEXT.intent(context))
            }
            views.showCover(context, playback.cover, 56)
            return views
        }
    }
}

internal fun RemoteViews.showCover(context: Context, path: String?, sideDp: Int) {
    val cover = loadCover(context, path, sideDp)
    if (cover == null) {
        setImageViewResource(R.id.cover, R.drawable.music_widgets_cover)
    } else {
        setImageViewBitmap(R.id.cover, cover)
    }
}
