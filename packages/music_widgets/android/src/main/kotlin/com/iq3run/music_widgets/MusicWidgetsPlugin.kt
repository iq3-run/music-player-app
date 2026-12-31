package com.iq3run.music_widgets

import android.content.Context
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Shows on the widgets what the app says, and passes on what is pressed. */
class MusicWidgetsPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler {
    private class Press(val command: Command, val argument: String?, val done: () -> Unit)

    private lateinit var context: Context
    private lateinit var channel: MethodChannel

    /** Pressed before the app was ready; null once it is. */
    private var waiting: MutableList<Press>? = mutableListOf()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "music_widgets")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        waiting?.forEach { it.done() }
        waiting = null
        // Nothing plays without the engine.
        show(WidgetStore(context).playback.copy(playing = false))
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "showPlayback" -> show(
                Playback(
                    title = call.argument("title"),
                    artist = call.argument("artist"),
                    cover = call.argument("cover"),
                    playing = call.argument<Boolean>("playing")!!,
                    permille = call.argument<Int>("permille")!!,
                ),
            )
            "showPlaylists" -> {
                WidgetStore(context).playlists = call.arguments<List<Map<String, Any?>>>()!!.map {
                    Playlist(
                        id = it["id"] as String,
                        name = it["name"] as String,
                        songCount = it["songCount"] as Int,
                        cover = it["cover"] as String?,
                    )
                }
                PlaylistsWidget.update(context)
            }
            "ready" -> {
                val presses = waiting.orEmpty()
                waiting = null
                presses.forEach(::deliver)
            }
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun show(playback: Playback) {
        val store = WidgetStore(context)
        val before = store.playback
        if (playback == before) return
        store.playback = playback
        PlaybackWidget.update(context, before, playback)
    }

    private fun deliver(press: Press) = channel.invokeMethod(
        press.command.method,
        press.argument,
        object : MethodChannel.Result {
            override fun success(result: Any?) = press.done()

            override fun error(code: String, message: String?, details: Any?) = press.done()

            override fun notImplemented() = press.done()
        },
    )

    internal companion object {
        fun isAppRunning() =
            FlutterEngineCache.getInstance().contains(AudioServicePlugin.getFlutterEngineId())

        /** Calls [done] when the app has done it, but not if it never starts. */
        fun send(context: Context, command: Command, argument: String?, done: () -> Unit) {
            // Runs the app's main function if it isn't running yet.
            val engine = AudioServicePlugin.getFlutterEngine(context.applicationContext)
            val plugin = engine.plugins.get(MusicWidgetsPlugin::class.java) as MusicWidgetsPlugin
            val press = Press(command, argument, done)
            plugin.waiting?.add(press) ?: plugin.deliver(press)
        }
    }
}
