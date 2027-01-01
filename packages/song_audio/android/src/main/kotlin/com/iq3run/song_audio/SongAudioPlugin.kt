package com.iq3run.song_audio

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry.ActivityResultListener
import io.flutter.plugin.common.PluginRegistry.RequestPermissionsResultListener
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.roundToInt

/** Also works without an activity, when a headset starts the app. */
class SongAudioPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    RequestPermissionsResultListener,
    ActivityResultListener {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private lateinit var reader: ExecutorService
    private lateinit var analyzer: ExecutorService
    private lateinit var artwork: ArtworkCache
    private var activity: ActivityPluginBinding? = null
    private var permissionResult: MethodChannel.Result? = null
    private var folderResult: MethodChannel.Result? = null

    private val permission =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        artwork = ArtworkCache(context)
        reader = Executors.newFixedThreadPool(2)
        analyzer = Executors.newSingleThreadExecutor()
        channel = MethodChannel(binding.binaryMessenger, "song_audio")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        reader.shutdownNow()
        analyzer.shutdownNow()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasPermission" -> result.success(hasPermission())
            "requestPermission" -> requestPermission(result)
            "scan" -> reader.answer(result) { SongScanner(context).scan() }
            "artwork" -> {
                val uri = call.uri()
                val key = call.argument<String>("key")!!
                reader.answer(result) { artwork.file(uri, key) }
            }
            "shareArtwork" -> {
                shareArtwork(call.arguments as Boolean)
                result.success(null)
            }
            "lyrics" -> {
                val uri = call.uri()
                val path = call.argument<String>("path")!!
                reader.answer(result) { LyricsReader(context).read(uri, path) }
            }
            "chooseLyricsFolder" -> chooseLyricsFolder(result)
            "measureLoudness" -> {
                val uri = call.uri()
                analyzer.answer(result) {
                    // Playback and scrolling come first.
                    Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
                    LoudnessAnalyzer(context).measure(uri)
                }
            }
            "volume" -> result.success(volume())
            "setVolume" -> {
                setVolume(call.arguments as Double)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun MethodCall.uri(): Uri = Uri.parse(argument<String>("uri")!!)

    private fun ExecutorService.answer(result: MethodChannel.Result, work: () -> Any?) {
        execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("failed", e.toString(), null) }
            }
        }
    }

    private fun shareArtwork(allowed: Boolean) =
        context.packageManager.setComponentEnabledSetting(
            ComponentName(context, ArtworkProvider::class.java),
            if (allowed) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            },
            PackageManager.DONT_KILL_APP,
        )

    private fun hasPermission() =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun requestPermission(result: MethodChannel.Result) {
        val activity = activity?.activity
        if (hasPermission() || activity == null || permissionResult != null) {
            result.success(hasPermission())
            return
        }
        permissionResult = result
        activity.requestPermissions(arrayOf(permission), REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE) return false
        permissionResult?.success(hasPermission())
        permissionResult = null
        return true
    }

    private fun chooseLyricsFolder(result: MethodChannel.Result) {
        val activity = activity?.activity
        if (activity == null || folderResult != null) {
            result.success(false)
            return
        }
        folderResult = result
        try {
            activity.startActivityForResult(
                Intent(Intent.ACTION_OPEN_DOCUMENT_TREE),
                FOLDER_REQUEST_CODE,
            )
        } catch (e: ActivityNotFoundException) {
            folderResult = null
            result.error("failed", e.toString(), null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != FOLDER_REQUEST_CODE) return false
        val folder = data?.data.takeIf { resultCode == Activity.RESULT_OK }
        val result = folderResult
        folderResult = null
        try {
            if (folder != null) {
                // Lasts until the app is removed.
                context.contentResolver.takePersistableUriPermission(
                    folder,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }
            result?.success(folder != null)
        } catch (e: SecurityException) {
            result?.error("failed", e.toString(), null)
        }
        return true
    }

    private val audio get() = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private fun volume(): Double =
        audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() /
            audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)

    private fun setVolume(volume: Double) {
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        audio.setStreamVolume(
            AudioManager.STREAM_MUSIC,
            (volume.coerceIn(0.0, 1.0) * max).roundToInt(),
            0,
        )
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addRequestPermissionsResultListener(this)
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activity?.removeRequestPermissionsResultListener(this)
        activity?.removeActivityResultListener(this)
        activity = null
        permissionResult?.success(hasPermission())
        permissionResult = null
        folderResult?.success(false)
        folderResult = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    private companion object {
        const val REQUEST_CODE = 0x50A6
        const val FOLDER_REQUEST_CODE = 0x50A7
    }
}
