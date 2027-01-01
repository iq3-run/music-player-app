package com.iq3run.song_audio

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

internal class ArtworkKeyTest {
    @Test
    fun readsWhatDartWrites() {
        assertEquals(ArtworkKey(isAlbum = true, id = 7), ArtworkKey.parse("album-7"))
        assertEquals("song-42", "${ArtworkKey.parse("song-42")}")
    }

    @Test
    fun refusesEverythingElse() {
        for (text in listOf("", "album-", "album--7", "../song-1", "song-1/..", "song-1\n")) {
            assertNull(ArtworkKey.parse(text), text)
        }
    }
}
