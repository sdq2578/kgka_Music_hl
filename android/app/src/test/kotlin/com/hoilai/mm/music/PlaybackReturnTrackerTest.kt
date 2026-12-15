package com.hoilai.mm.music

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PlaybackReturnTrackerTest {
    private val tracker = PlaybackReturnTracker()

    private fun leave() {
        tracker.onResume()
        tracker.onUserLeaveHint()
        tracker.onPause()
        tracker.onStop(screenAvailable = true)
    }

    private fun consume(screen: Boolean = true, focus: Boolean = true, audio: Boolean = true) =
        tracker.consumeReturn(screenAvailable = screen, hasWindowFocus = focus, normalAudioMode = audio)

    @Test fun returningFromAnotherAppIsConsumedOnlyOnce() {
        leave()
        tracker.onResume()
        assertTrue(consume())
        assertFalse(consume())
    }

    @Test fun coldStartDoesNotResume() {
        tracker.onResume()
        assertFalse(consume())
    }

    @Test fun notificationShadeAndPermissionDialogDoNotResume() {
        tracker.onResume()
        tracker.onPause()
        tracker.onResume()
        assertFalse(consume())
    }

    @Test fun lockingAndUnlockingTheAppDoesNotResume() {
        tracker.onResume()
        tracker.onPause()
        tracker.onStop(screenAvailable = false)
        tracker.onResume()
        assertFalse(consume())
    }

    @Test fun screenOffClearsAnUnfinishedUserLeaveHint() {
        tracker.onUserLeaveHint()
        tracker.onStop(screenAvailable = false)
        tracker.onResume()
        assertFalse(consume())
    }

    @Test fun userLeaveHintWithoutActualBackgroundDoesNotResume() {
        tracker.onResume()
        tracker.onUserLeaveHint()
        tracker.onPause()
        tracker.onResume()
        assertFalse(consume())
    }

    @Test fun noForegroundWindowDoesNotResume() {
        leave()
        assertFalse(consume())
        tracker.onResume()
        assertFalse(consume())
    }

    @Test fun lockedOrNonInteractiveReturnDoesNotResumeLater() {
        leave()
        tracker.onResume()
        assertFalse(consume(screen = false))
        assertFalse(consume())
    }

    @Test fun unfocusedWindowDoesNotResumeLater() {
        leave()
        tracker.onResume()
        assertFalse(consume(focus = false))
        assertFalse(consume())
    }

    @Test fun activeCallDoesNotResumeAfterItEndsWithoutNewUserReturn() {
        leave()
        tracker.onResume()
        assertFalse(consume(audio = false))
        assertFalse(consume())
        leave()
        tracker.onResume()
        assertTrue(consume())
    }
}
