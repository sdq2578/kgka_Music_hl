package com.hoilai.mm.music

/** No persisted intent: cold starts, dialogs and screen unlocks aren't app returns. */
internal class PlaybackReturnTracker {
    private var userLeaving = false
    private var stopped = false
    private var resumed = false

    fun onUserLeaveHint() { userLeaving = true }
    fun onPause() { resumed = false }
    fun onResume() { resumed = true }

    fun onStop(screenAvailable: Boolean) {
        stopped = true
        resumed = false
        if (!screenAvailable) userLeaving = false
    }

    fun consumeReturn(
        screenAvailable: Boolean,
        hasWindowFocus: Boolean,
        normalAudioMode: Boolean,
    ): Boolean {
        val intentionalReturn = userLeaving && stopped && resumed
        userLeaving = false
        stopped = false
        return intentionalReturn && screenAvailable && hasWindowFocus && normalAudioMode
    }
}
