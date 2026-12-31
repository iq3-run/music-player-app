package com.iq3run.music_widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import android.widget.RemoteViewsService

/** The playlists; pressing one plays it. */
class PlaylistsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        manager.updateAppWidget(ids, render(context))
        manager.refreshRows(ids)
    }

    internal companion object {
        fun update(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            manager.refreshRows(
                manager.getAppWidgetIds(ComponentName(context, PlaylistsWidget::class.java)),
            )
        }

        // The replacement needs Android 12.
        @Suppress("DEPRECATION")
        private fun AppWidgetManager.refreshRows(ids: IntArray) =
            notifyAppWidgetViewDataChanged(ids, R.id.list)

        @Suppress("DEPRECATION")
        fun render(context: Context): RemoteViews =
            RemoteViews(context.packageName, R.layout.music_widgets_playlists).apply {
                setRemoteAdapter(R.id.list, Intent(context, PlaylistRowsService::class.java))
                setEmptyView(R.id.list, R.id.empty)
                setPendingIntentTemplate(R.id.list, Command.PLAY_PLAYLIST.intent(context))
                setOnClickPendingIntent(R.id.header, openAppIntent(context))
                setOnClickPendingIntent(R.id.empty, openAppIntent(context))
            }
    }
}

class PlaylistRowsService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        PlaylistRows(applicationContext)
}

internal class PlaylistRows(private val context: Context) :
    RemoteViewsService.RemoteViewsFactory {
    private var playlists = emptyList<Playlist>()

    override fun onCreate() = Unit

    override fun onDataSetChanged() {
        playlists = WidgetStore(context).playlists
    }

    override fun onDestroy() = Unit

    override fun getCount() = playlists.size

    override fun getViewAt(position: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.music_widgets_playlist_row)
        // The list may have become shorter meanwhile.
        val playlist = playlists.getOrNull(position) ?: return views
        views.setTextViewText(R.id.title, playlist.name)
        views.setTextViewText(
            R.id.artist,
            context.getString(R.string.music_widgets_count, playlist.songCount),
        )
        views.showCover(context, playlist.cover, 40)
        views.setOnClickFillInIntent(R.id.row, Intent().putExtra(EXTRA_PLAYLIST, playlist.id))
        return views
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount() = 1

    override fun getItemId(position: Int) = position.toLong()

    override fun hasStableIds() = false
}
