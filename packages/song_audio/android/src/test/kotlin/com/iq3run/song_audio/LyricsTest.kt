package com.iq3run.song_audio

import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.Charset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class LyricsTest {
    private val sjis = Charset.forName("windows-31j")
    private val filler = ByteArray(64)

    private fun read(vararg parts: ByteArray): String? {
        val file = File.createTempFile("song", null)
        try {
            file.writeBytes(join(*parts))
            return file.inputStream().use { TagLyrics(it.channel).read() }
        } finally {
            file.delete()
        }
    }

    private fun join(vararg parts: ByteArray) =
        ByteArrayOutputStream().apply { parts.forEach(::write) }.toByteArray()

    private fun bytes(vararg values: Int) = ByteArray(values.size) { values[it].toByte() }
    private fun int(n: Int) = ByteBuffer.allocate(4).putInt(n).array()
    private fun little(n: Int) = int(Integer.reverseBytes(n))
    private fun synchsafe(n: Int) =
        bytes(n shr 21 and 0x7F, n shr 14 and 0x7F, n shr 7 and 0x7F, n and 0x7F)

    private fun id3(version: Int, body: ByteArray, flags: Int = 0) =
        join("ID3".toByteArray(), bytes(version, 0, flags), synchsafe(body.size), body)

    private fun frame(version: Int, id: String, body: ByteArray, format: Int = 0): ByteArray {
        val size = when (version) {
            2 -> int(body.size).copyOfRange(1, 4)
            3 -> int(body.size)
            else -> synchsafe(body.size)
        }
        val flags = if (version == 2) bytes() else bytes(0, format)
        return join(id.toByteArray(), size, flags, body)
    }

    private fun plain(encoding: Int, end: Int, text: ByteArray) =
        join(bytes(encoding), "jpn".toByteArray(), ByteArray(end), text)

    @Test
    fun `MP3のタグから、どの版と文字コードでも読む`() {
        val picture = ByteArray(300) { 1 }
        val utf16 = join(bytes(0xFF, 0xFE), "春の歌".toByteArray(Charsets.UTF_16LE))
        assertEquals(
            "春の歌",
            read(id3(3, join(frame(3, "APIC", picture), frame(3, "USLT", plain(1, 2, utf16)))), filler),
        )
        assertEquals(
            "春の歌",
            read(id3(4, join(frame(4, "APIC", picture), frame(4, "USLT", plain(3, 1, "春の歌".toByteArray())))), filler),
        )
        assertEquals("春の歌", read(id3(2, frame(2, "ULT", plain(0, 1, "春の歌".toByteArray(sjis)))), filler))
        assertNull(read(id3(3, frame(3, "APIC", picture)), filler))
    }

    @Test
    fun `古い再生機のための余分なゼロを取り除く`() {
        val utf16 = join(bytes(0xFF, 0xFE), "歌".toByteArray(Charsets.UTF_16LE))
        val body = plain(1, 2, utf16)
        fun pad(b: ByteArray) = join(*b.map { if (it.toInt() == -1) bytes(0xFF, 0) else byteArrayOf(it) }.toTypedArray())
        assertEquals("歌", read(id3(3, pad(frame(3, "USLT", body)), flags = 0x80), filler))
        val v4 = frame(4, "USLT", join(synchsafe(body.size), pad(body)), format = 0x03)
        assertEquals("歌", read(id3(4, v4, flags = 0x80), filler))
    }

    @Test
    fun `時刻つきのタグはLRCにする`() {
        fun timed(vararg lines: Pair<String, Int>) = join(
            bytes(3), "jpn".toByteArray(), bytes(2, 1, 0),
            *lines.map { join(it.first.toByteArray(), bytes(0), int(it.second)) }.toTypedArray(),
        )
        assertEquals(
            "[00:01.500]あ\n[01:02.030]い",
            read(id3(3, frame(3, "SYLT", timed("あ" to 1500, "い" to 62030))), filler),
        )
        assertEquals(
            "[00:01.000]はる\n[00:03.000]なつ",
            read(id3(3, frame(3, "SYLT", timed("は" to 1000, "る" to 2000, "\nな" to 3000, "つ" to 4000))), filler),
        )
    }

    private fun comments(vararg comments: String) = join(
        little(4), "test".toByteArray(), little(comments.size),
        *comments.map { join(little(it.toByteArray().size), it.toByteArray()) }.toTypedArray(),
    )

    @Test
    fun `FLACとOggとOpusのタグから読む`() {
        val tags = comments("TITLE=朝", "METADATA_BLOCK_PICTURE=${"A".repeat(3000)}", "lyrics=朝の歌\n二行目")
        val expected = "朝の歌\n二行目"
        assertEquals(
            expected,
            read(
                "fLaC".toByteArray(), bytes(0), int(34).copyOfRange(1, 4), ByteArray(34),
                bytes(0x84), int(tags.size).copyOfRange(1, 4), tags,
            ),
        )
        for ((first, start) in listOf("vorbis-id" to "\u0003vorbis", "OpusHead" to "OpusTags")) {
            val packet = join(start.toByteArray(), tags)
            // Over two pages, the first one ending in the middle.
            val cut = 255 * 4
            val rest = packet.size - cut
            fun page(lengths: List<Int>, body: ByteArray) =
                join("OggS".toByteArray(), ByteArray(22), bytes(lengths.size), bytes(*lengths.toIntArray()), body)
            assertEquals(
                expected,
                read(
                    page(listOf(first.length), first.toByteArray()),
                    page(List(4) { 255 }, packet.copyOfRange(0, cut)),
                    page(List(rest / 255) { 255 } + rest % 255, packet.copyOfRange(cut, packet.size)),
                ),
            )
        }
    }

    @Test
    fun `MP4のタグから読む`() {
        fun box(name: String, body: ByteArray) =
            join(int(8 + body.size), name.toByteArray(Charsets.ISO_8859_1), body)
        val data = box("data", join(int(1), int(0), "夜の歌".toByteArray()))
        val list = box("ilst", join(box("\u00a9nam", data), box("\u00a9lyr", data)))
        val movie = box("moov", join(box("trak", ByteArray(20)), box("udta", box("meta", join(int(0), list)))))
        assertEquals("夜の歌", read(box("ftyp", "M4A ".toByteArray()), box("mdat", ByteArray(500)), movie))
    }

    @Test
    fun `タグのないファイルには歌詞がない`() {
        assertNull(read(bytes()))
        assertNull(read(ByteArray(1000) { 0x55 }))
    }

    @Test
    fun `歌詞ファイルの文字コードを見分ける`() {
        val text = "[00:01.00]さくら"
        for (charset in listOf(Charsets.UTF_8, sjis)) {
            assertEquals(text, LyricsText.decode(text.toByteArray(charset)))
        }
        assertEquals(text, LyricsText.decode("\uFEFF$text".toByteArray(Charsets.UTF_8)))
        assertEquals(text, LyricsText.decode("\uFEFF$text".toByteArray(Charsets.UTF_16LE)))
        assertEquals("l'été", LyricsText.decode("l'été".toByteArray(Charsets.ISO_8859_1)))
    }

    @Test
    fun `歌詞ファイルの場所を、Androidのファイル選択の呼び方にする`() {
        val path = LyricsReader.lyricsPath("/storage/emulated/0/Music/a.b/01. 朝.mp3")
        assertEquals("/storage/emulated/0/Music/a.b/01. 朝.lrc", path)
        assertEquals("primary:Music/a.b/01. 朝.lrc", LyricsReader.documentId(path))
        assertEquals("12AB-34CD:Music/夜.lrc", LyricsReader.documentId("/storage/12AB-34CD/Music/夜.lrc"))
        assertNull(LyricsReader.documentId("/data/a.lrc"))
    }
}
