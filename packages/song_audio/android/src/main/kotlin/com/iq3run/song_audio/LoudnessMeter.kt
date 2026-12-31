package com.iq3run.song_audio

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.tan

/** Integrated loudness after ITU-R BS.1770-4 / EBU R 128, and the sample peak. */
class LoudnessMeter(sampleRate: Int, private val channels: Int) {
    private class Biquad(
        private val b0: Double,
        private val b1: Double,
        private val b2: Double,
        private val a1: Double,
        private val a2: Double,
    ) {
        private var z1 = 0.0
        private var z2 = 0.0

        fun next(x: Double): Double {
            val y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    private val shelf = Array(channels) { headShelf(sampleRate) }
    private val highPass = Array(channels) { lowCut(sampleRate) }
    private val weights = DoubleArray(channels) { channelWeight(it) }

    // Blocks of 400 ms overlap by 75 %, so energy is collected per 100 ms.
    private val stepFrames = sampleRate / 10
    private val stepEnergies = ArrayList<Double>()
    private var energy = 0.0
    private var framesInStep = 0
    private var channel = 0

    var peak = 0.0
        private set

    val peakDb: Double get() = if (peak > 0) 20 * log10(peak) else SILENCE

    /** Takes interleaved samples; full scale is 1. */
    fun add(sample: Float) {
        val x = sample.toDouble()
        peak = max(peak, abs(x))
        val y = highPass[channel].next(shelf[channel].next(x))
        energy += weights[channel] * y * y
        if (++channel < channels) return
        channel = 0
        if (++framesInStep < stepFrames) return
        stepEnergies.add(energy / stepFrames)
        energy = 0.0
        framesInStep = 0
    }

    /** Null if everything was silent or shorter than one block. */
    fun integratedLufs(): Double? {
        val blocks = (0..stepEnergies.size - BLOCK_STEPS).map { start ->
            (start until start + BLOCK_STEPS).sumOf { stepEnergies[it] } / BLOCK_STEPS
        }
        val audible = blocks.filter { loudness(it) > SILENCE }
        if (audible.isEmpty()) return null
        val gate = loudness(audible.average()) - 10
        return loudness(audible.filter { loudness(it) > gate }.average())
    }

    private fun channelWeight(channel: Int) = when {
        // Order in 5.1: left, right, center, LFE, surrounds.
        channels != 6 -> 1.0
        channel == 3 -> 0.0
        channel > 3 -> 1.41
        else -> 1.0
    }

    private companion object {
        const val SILENCE = -70.0
        const val BLOCK_STEPS = 4

        fun loudness(energy: Double) =
            if (energy > 0) -0.691 + 10 * log10(energy) else Double.NEGATIVE_INFINITY

        fun headShelf(rate: Int): Biquad {
            val k = tan(PI * 1681.974450955533 / rate)
            val q = 0.7071752369554196
            val vh = 10.0.pow(3.999843853973347 / 20)
            val vb = vh.pow(0.4996667741545416)
            val a0 = 1 + k / q + k * k
            return Biquad(
                (vh + vb * k / q + k * k) / a0,
                2 * (k * k - vh) / a0,
                (vh - vb * k / q + k * k) / a0,
                2 * (k * k - 1) / a0,
                (1 - k / q + k * k) / a0,
            )
        }

        fun lowCut(rate: Int): Biquad {
            val k = tan(PI * 38.13547087602444 / rate)
            val q = 0.5003270373238773
            val a0 = 1 + k / q + k * k
            return Biquad(1.0, -2.0, 1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
        }
    }
}
