package com.iq3run.song_audio

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset

/** Decodes text that does not tell its encoding. */
internal object LyricsText {
    private val shiftJis = Charset.forName("windows-31j")
    private val western = Charset.forName("windows-1252")

    fun decode(bytes: ByteArray): String {
        val (charset, skip) = when {
            bytes.startsWith(0xEF, 0xBB, 0xBF) -> Charsets.UTF_8 to 3
            bytes.startsWith(0xFF, 0xFE) -> Charsets.UTF_16LE to 2
            bytes.startsWith(0xFE, 0xFF) -> Charsets.UTF_16BE to 2
            else -> null to 0
        }
        if (charset != null) return String(bytes, skip, bytes.size - skip, charset)
        strict(bytes, Charsets.UTF_8)?.let { return it }
        // Western text can pass as Shift_JIS by chance, but not with kana in it.
        strict(bytes, shiftJis)
            ?.takeIf { text -> text.any { it in '\u3041'..'\u30ff' } }
            ?.let { return it }
        return String(bytes, western)
    }

    private fun strict(bytes: ByteArray, charset: Charset): String? = try {
        charset.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
    } catch (_: CharacterCodingException) {
        null
    }

    private fun ByteArray.startsWith(vararg start: Int) =
        size >= start.size && start.indices.all { this[it].toInt() and 0xFF == start[it] }
}
