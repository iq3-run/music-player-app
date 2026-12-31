package com.iq3run.music_widgets

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper

internal const val EXTRA_PLAYLIST = "playlist"

/** What the buttons do. [method] is the name on the Dart side. */
internal enum class Command(val method: String) {
    TOGGLE("toggle"),
    NEXT("next"),
    PREVIOUS("previous"),
    PLAY_PLAYLIST("playPlaylist"),
    ;

    fun intent(context: Context): PendingIntent {
        val intent = Intent(context, CommandReceiver::class.java)
            .setAction(name)
            .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
        val mutability = when {
            // The home screen fills in the playlist that was pressed.
            this != PLAY_PLAYLIST -> PendingIntent.FLAG_IMMUTABLE
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> PendingIntent.FLAG_MUTABLE
            else -> 0
        }
        return PendingIntent.getBroadcast(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or mutability,
        )
    }
}

internal fun openAppIntent(context: Context): PendingIntent? {
    val intent = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
    return PendingIntent.getActivity(
        context,
        0,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}

/** Passes presses on to the app, starting it without a screen if needed. */
class CommandReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val command = Command.entries.find { it.name == intent.action } ?: return
        // Keeps the process alive until playback has its own service.
        val pending = goAsync()
        val main = Handler(Looper.getMainLooper())
        var finished = false
        val finish = Runnable {
            if (!finished) {
                finished = true
                pending.finish()
            }
        }
        // Android complains after 10 seconds.
        main.postDelayed(finish, 9_000)
        MusicWidgetsPlugin.send(context, command, intent.getStringExtra(EXTRA_PLAYLIST)) {
            main.removeCallbacks(finish)
            finish.run()
        }
    }
}
