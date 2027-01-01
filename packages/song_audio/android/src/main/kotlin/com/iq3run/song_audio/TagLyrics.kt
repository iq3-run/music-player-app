package com.iq3run.song_audio

import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.util.Locale

/**
 * Finds the lyrics in a song's tags, which Android has no function for. Reads
 * ID3v2 (MP3), Vorbis comments (FLAC, Ogg, Opus) and MP4. Lyrics with times
 * come back in the LRC format.
 */
internal class TagLyrics(private val file: FileChannel) {
    /** Null if there are none. Throws if the file is damaged. */
    fun read(): String? {
        var start = 0L
        if (file.size() < 12) return null
        if (ascii(0, 3) == "ID3") {
            val header = bytes(0, 10)
            id3(header)?.let { return it }
            start = 10L + synchsafe(header, 6)
            if (start + 12 > file.size()) return null
        }
        return when {
            ascii(start, 4) == "fLaC" -> flac(start + 4)
            ascii(start, 4) == "OggS" -> ogg(start)
            ascii(start + 4, 4) == "ftyp" -> mp4(start, file.size(), MP4_PATH)
            else -> null
        }?.takeIf { it.isNotBlank() }
    }

    // ID3v2

    private fun id3(header: ByteArray): String? {
        val version = header[3].toInt()
        if (version !in 2..4) return null
        val flags = header[5].toInt()
        val size = synchsafe(header, 6)
        // Before 2.4, the zero bytes put in for old players are spread over
        // the whole tag, and sizes don't count them.
        val source: (Long, Int) -> ByteArray
        val end: Long
        if (version < 4 && flags and 0x80 != 0) {
            val tag = withoutPadding(bytes(10, size))
            source = { at, length -> tag.slice(at, length) }
            end = tag.size.toLong()
        } else {
            source = { at, length -> bytes(10 + at, length) }
            end = size.toLong()
        }
        var at = 0L
        if (version > 2 && flags and 0x40 != 0) {
            val extended = source(0, 4)
            at = if (version == 4) synchsafe(extended, 0).toLong() else 4L + int(extended, 0)
        }
        val headerSize = if (version == 2) 6 else 10
        var plain: String? = null
        while (at + headerSize < end) {
            val frame = source(at, headerSize)
            if (frame[0].toInt() == 0) break
            val id = String(frame, 0, if (version == 2) 3 else 4, Charsets.ISO_8859_1)
            val length = when (version) {
                2 -> int(byteArrayOf(0) + frame.copyOfRange(3, 6), 0)
                3 -> int(frame, 4)
                else -> synchsafe(frame, 4)
            }
            if (length < 0 || at + headerSize + length > end) break
            if (id in TIMED || id in PLAIN) {
                val format = if (version == 2) 0 else frame[9].toInt()
                val body = frameBody(version, format, source(at + headerSize, length))
                if (body != null && id in TIMED) timed(body)?.let { return it }
                if (body != null && id in PLAIN && plain == null) {
                    plain = plain(body)?.takeIf { it.isNotBlank() }
                }
            }
            at += headerSize + length
        }
        return plain
    }

    /** Null if the frame is compressed or encrypted, which hardly exists. */
    private fun frameBody(version: Int, format: Int, body: ByteArray): ByteArray? {
        if (version == 3) {
            if (format and 0xC0 != 0) return null
            return if (format and 0x20 != 0) body.slice(1, body.size - 1) else body
        }
        if (version == 4) {
            if (format and 0x0C != 0) return null
            var skip = 0
            if (format and 0x40 != 0) skip += 1
            if (format and 0x01 != 0) skip += 4
            val rest = body.slice(skip.toLong(), body.size - skip)
            return if (format and 0x02 != 0) withoutPadding(rest) else rest
        }
        return body
    }

    private fun plain(body: ByteArray): String? {
        if (body.size < 5) return null
        val encoding = body[0].toInt()
        val (_, text) = string(body, 4, encoding)
        return decode(body.copyOfRange(text, body.size), encoding).trimEnd('\u0000')
    }

    private fun timed(body: ByteArray): String? {
        // Only times in milliseconds; others need the song's frames counted.
        if (body.size < 7 || body[4].toInt() != 2 || body[5].toInt() !in 1..2) return null
        val encoding = body[0].toInt()
        var at = string(body, 6, encoding).second
        val parts = ArrayList<Pair<Int, String>>()
        while (at < body.size) {
            val (text, next) = string(body, at, encoding)
            if (next + 4 > body.size) break
            parts.add(int(body, next) to text.replace("\r\n", "\n").replace('\r', '\n'))
            at = next + 4
        }
        if (parts.all { it.second.isBlank() }) return null
        // Syllables of one line come apart; a line break starts the next one.
        val syllables = parts.drop(1).any { it.second.startsWith('\n') }
        val out = StringBuilder()
        for ((i, part) in parts.withIndex()) {
            val (time, text) = part
            if (i == 0 || !syllables || text.startsWith('\n')) {
                if (i > 0) out.append('\n')
                out.append(
                    "[%02d:%02d.%03d]".format(
                        Locale.ROOT, time / 60000, time / 1000 % 60, time % 1000,
                    ),
                )
            }
            out.append(text.trim('\n').replace('\n', ' '))
        }
        return out.toString()
    }

    /** The string at [start], and where the next thing begins. */
    private fun string(body: ByteArray, start: Int, encoding: Int): Pair<String, Int> {
        val width = if (encoding == 1 || encoding == 2) 2 else 1
        var end = start
        while (end + width <= body.size && (0 until width).any { body[end + it].toInt() != 0 }) {
            end += width
        }
        end = minOf(end, body.size)
        return decode(body.copyOfRange(start, end), encoding) to minOf(end + width, body.size)
    }

    private fun decode(bytes: ByteArray, encoding: Int): String = when (encoding) {
        // Without a byte order mark, what Windows programs write.
        1 -> if (bytes.size >= 2 && int(byteArrayOf(0, 0, bytes[0], bytes[1]), 0) in BYTE_ORDERS) {
            LyricsText.decode(bytes)
        } else {
            String(bytes, Charsets.UTF_16LE)
        }
        2 -> String(bytes, Charsets.UTF_16BE)
        // Meant to be Latin-1, but often in the encoding of the writer's system.
        else -> LyricsText.decode(bytes)
    }

    // FLAC, Ogg and Opus

    private fun flac(start: Long): String? {
        var at = start
        while (at + 4 <= file.size()) {
            val header = bytes(at, 4)
            val length = int(header, 0) and 0xFFFFFF
            if (header[0].toInt() and 0x7F == 4) return vorbisComment(bytes(at + 4, length), 0)
            if (header[0].toInt() and 0x80 != 0) return null
            at += 4 + length
        }
        return null
    }

    /** The comments are the second packet, which can span many pages. */
    private fun ogg(start: Long): String? {
        val packet = ByteArrayOutputStream()
        var at = start
        var packets = 0
        while (at + 27 <= file.size() && ascii(at, 4) == "OggS") {
            val count = bytes(at + 26, 1)[0].toInt() and 0xFF
            val lengths = bytes(at + 27, count).map { it.toInt() and 0xFF }
            at += 27 + count
            for (length in lengths) {
                if (packets == 1) packet.write(bytes(at, length))
                if (packet.size() > MAX_SIZE) return null
                at += length
                if (length == 255) continue
                packets++
                if (packets < 2) continue
                val comment = packet.toByteArray()
                return when {
                    String(comment, Charsets.ISO_8859_1).startsWith("OpusTags") ->
                        vorbisComment(comment, 8)
                    comment.size > 7 && comment[0].toInt() == 3 -> vorbisComment(comment, 7)
                    else -> null
                }
            }
        }
        return null
    }

    private fun vorbisComment(body: ByteArray, start: Int): String? {
        var at = start
        fun length(): Int {
            val n = Integer.reverseBytes(int(body.slice(at.toLong(), 4), 0))
            at += 4
            if (n < 0 || n > body.size - at) throw EOFException("Damaged comments")
            return n
        }
        // Not in one step: length() moves on, too.
        val writer = length()
        at += writer
        val found = HashMap<String, String>()
        val count = Integer.reverseBytes(int(body.slice(at.toLong(), 4), 0))
        at += 4
        for (i in 0 until count) {
            val length = length()
            val text = String(body, at, minOf(length, 32), Charsets.ISO_8859_1)
            val name = text.substringBefore('=', "").uppercase(Locale.ROOT)
            if (name in COMMENTS) {
                val from = at + name.length + 1
                val value = String(body, from, at + length - from, Charsets.UTF_8)
                if (value.isNotBlank()) found.putIfAbsent(name, value)
            }
            at += length
        }
        return COMMENTS.firstNotNullOfOrNull { found[it] }
    }

    // MP4

    private fun mp4(start: Long, end: Long, path: List<String>): String? {
        var at = start
        while (at + 8 <= end) {
            val header = bytes(at, 8)
            var headerSize = 8
            var size = int(header, 0).toLong() and 0xFFFFFFFFL
            if (size == 1L) {
                size = ByteBuffer.wrap(bytes(at + 8, 8)).long
                headerSize = 16
            } else if (size == 0L) {
                size = end - at
            }
            if (size < headerSize || size > end - at) return null
            if (String(header, 4, 4, Charsets.ISO_8859_1) == path.first()) {
                val body = at + headerSize
                if (path.size == 1) {
                    // After its type and language.
                    return if (size < headerSize + 8) null
                    else LyricsText.decode(bytes(body + 8, sizeOf(at + size - body - 8)))
                }
                val skip = if (path.first() == "meta") 4 else 0
                mp4(body + skip, at + size, path.drop(1))?.let { return it }
            }
            at += size
        }
        return null
    }

    // Bytes

    private fun sizeOf(length: Long): Int {
        if (length > MAX_SIZE) throw EOFException("Too large: $length")
        return length.toInt()
    }

    private fun bytes(at: Long, length: Int): ByteArray {
        if (length < 0 || at < 0 || at + length > file.size()) throw EOFException("Cut short")
        val buffer = ByteBuffer.allocate(sizeOf(length.toLong()))
        while (buffer.hasRemaining()) {
            if (file.read(buffer, at + buffer.position()) < 0) throw EOFException("Cut short")
        }
        return buffer.array()
    }

    private fun ascii(at: Long, length: Int) = String(bytes(at, length), Charsets.ISO_8859_1)

    private fun ByteArray.slice(at: Long, length: Int): ByteArray {
        if (at < 0 || length < 0 || at + length > size) throw EOFException("Cut short")
        return copyOfRange(at.toInt(), at.toInt() + length)
    }

    private fun int(b: ByteArray, at: Int) = ByteBuffer.wrap(b).getInt(at)

    /** Seven bits a byte. Some programs wrote plain numbers instead. */
    private fun synchsafe(b: ByteArray, at: Int): Int {
        val n = int(b, at)
        if (n and 0x80808080.toInt() != 0) return n
        return (n and 0x7F) or (n shr 1 and 0x3F80) or (n shr 2 and 0x1FC000) or
            (n shr 3 and 0xFE00000)
    }

    /** Removes the zero that was put after every 0xFF. */
    private fun withoutPadding(b: ByteArray): ByteArray {
        val out = ByteArrayOutputStream(b.size)
        for (i in b.indices) {
            if (i > 0 && b[i].toInt() == 0 && b[i - 1].toInt() == -1) continue
            out.write(b[i].toInt())
        }
        return out.toByteArray()
    }

    private companion object {
        /** Comments can hold large pictures. */
        const val MAX_SIZE = 32 * 1024 * 1024
        val TIMED = setOf("SYLT", "SLT")
        val PLAIN = setOf("USLT", "ULT")
        val BYTE_ORDERS = setOf(0xFFFE, 0xFEFF)
        val COMMENTS = listOf("SYNCEDLYRICS", "LYRICS", "UNSYNCEDLYRICS", "UNSYNCED LYRICS")
        val MP4_PATH = listOf("moov", "udta", "meta", "ilst", "\u00a9lyr", "data")
    }
}
