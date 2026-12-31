package com.iq3run.music_player

import com.ryanheise.audioservice.AudioServiceActivity

/** Shares its engine with the playback service, which outlives it. */
class MainActivity : AudioServiceActivity()
