package com.iq3run.song_audio

import kotlin.math.PI
import kotlin.math.pow
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** Signals and tolerance from EBU Tech 3341. */
class LoudnessMeterTest {
    private fun LoudnessMeter.addTone(rate: Int, seconds: Int, db: Double) {
        val amplitude = 10.0.pow(db / 20)
        for (i in 0 until rate * seconds) {
            val sample = (amplitude * sin(2 * PI * 1000 * i / rate)).toFloat()
            add(sample)
            add(sample)
        }
    }

    @Test
    fun steadyTone() {
        for (rate in listOf(44100, 48000)) {
            val meter = LoudnessMeter(rate, 2)
            meter.addTone(rate, 20, -23.0)
            assertEquals(-23.0, meter.integratedLufs()!!, 0.1)
            assertEquals(-23.0, meter.peakDb, 0.1)
        }
    }

    @Test
    fun quietPassagesDoNotCount() {
        val meter = LoudnessMeter(48000, 2)
        meter.addTone(48000, 10, -36.0)
        meter.addTone(48000, 60, -23.0)
        meter.addTone(48000, 10, -36.0)
        assertEquals(-23.0, meter.integratedLufs()!!, 0.1)
    }

    @Test
    fun silence() {
        val meter = LoudnessMeter(48000, 2)
        meter.addTone(48000, 2, -120.0)
        assertNull(meter.integratedLufs())
    }
}
