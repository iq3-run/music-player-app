package com.iq3run.song_audio

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Decodes a whole song, faster than real time, to measure how loud it is. */
internal class LoudnessAnalyzer(private val context: Context) {
    /** Throws if the song can't be decoded. */
    fun measure(uri: Uri): Map<String, Double?> {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(context, uri, null)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            } ?: throw IOException("No audio track")
            extractor.selectTrack(track)
            val meter = decode(extractor, extractor.getTrackFormat(track))
            return mapOf("lufs" to meter?.integratedLufs(), "peakDb" to meter?.peakDb)
        } finally {
            extractor.release()
        }
    }

    private fun decode(extractor: MediaExtractor, format: MediaFormat): LoudnessMeter? {
        val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        try {
            codec.configure(format, null, null, 0)
            codec.start()
            return drain(extractor, codec)
        } finally {
            codec.release()
        }
    }

    private fun drain(extractor: MediaExtractor, codec: MediaCodec): LoudnessMeter? {
        val info = MediaCodec.BufferInfo()
        var meter: LoudnessMeter? = null
        var encoding = AudioFormat.ENCODING_PCM_16BIT
        var inputDone = false
        var idleRounds = 0
        while (true) {
            if (!inputDone) {
                val index = codec.dequeueInputBuffer(TIMEOUT_US)
                if (index >= 0) {
                    val size = extractor.readSampleData(codec.getInputBuffer(index)!!, 0)
                    inputDone = size < 0
                    codec.queueInputBuffer(
                        index,
                        0,
                        if (inputDone) 0 else size,
                        if (inputDone) 0 else extractor.sampleTime,
                        if (inputDone) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0,
                    )
                    extractor.advance()
                }
            }
            val index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
            // A broken file can leave a decoder waiting forever.
            idleRounds = if (index == MediaCodec.INFO_TRY_AGAIN_LATER) idleRounds + 1 else 0
            if (idleRounds > MAX_IDLE_ROUNDS) throw IOException("The decoder stalled")
            if (index < 0) continue
            if (info.size > 0) {
                val current = meter ?: codec.outputFormat.let {
                    if (it.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                        encoding = it.getInteger(MediaFormat.KEY_PCM_ENCODING)
                    }
                    LoudnessMeter(
                        it.getInteger(MediaFormat.KEY_SAMPLE_RATE),
                        it.getInteger(MediaFormat.KEY_CHANNEL_COUNT),
                    )
                }
                meter = current
                val buffer = codec.getOutputBuffer(index)!!
                buffer.position(info.offset)
                buffer.limit(info.offset + info.size)
                feed(current, buffer.order(ByteOrder.nativeOrder()), encoding)
            }
            codec.releaseOutputBuffer(index, false)
            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return meter
        }
    }

    private fun feed(meter: LoudnessMeter, buffer: ByteBuffer, encoding: Int) {
        when (encoding) {
            AudioFormat.ENCODING_PCM_FLOAT -> {
                val samples = buffer.asFloatBuffer()
                while (samples.hasRemaining()) meter.add(samples.get())
            }
            AudioFormat.ENCODING_PCM_16BIT -> {
                val samples = buffer.asShortBuffer()
                while (samples.hasRemaining()) meter.add(samples.get() / 32768f)
            }
            else -> throw IOException("Unknown sample format $encoding")
        }
    }

    private companion object {
        const val TIMEOUT_US = 10_000L
        const val MAX_IDLE_ROUNDS = 500
    }
}
