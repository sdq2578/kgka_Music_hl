package com.hoilai.mm.music

import android.media.audiofx.DynamicsProcessing
import android.os.Build
import kotlin.math.max
import kotlin.math.sqrt

/** A single ordered chain: input headroom -> EQ -> compression -> limiter. */
class AudioSceneProcessor {
    private var processor: DynamicsProcessing? = null
    private var session: Int? = null
    private var bandCount = 0

    fun release() {
        processor?.runCatching { enabled = false; release() }
        processor = null
        session = null
        bandCount = 0
    }

    fun configure(
        audioSessionId: Int?, eqEnabled: Boolean, levels: List<Int>, centers: List<Int>,
        bassEnabled: Boolean, bassStrength: Double, dynamics: String, intensity: Double
    ): Boolean {
        if (!eqEnabled && !bassEnabled && dynamics == "none") { release(); return true }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || audioSessionId == null || audioSessionId <= 0) return false
        if (centers.isEmpty() || centers.size != levels.size || centers.any { it <= 0 } ||
            centers.zipWithNext().any { it.first >= it.second }) return false
        return try {
            val effect = if (session == audioSessionId && bandCount == centers.size && processor != null) {
                processor!!
            } else {
                release()
                val config = DynamicsProcessing.Config.Builder(
                    DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                    2, true, centers.size, true, 1, false, 0, true
                ).build()
                DynamicsProcessing(0, audioSessionId, config).also {
                    processor = it; session = audioSessionId; bandCount = centers.size
                }
            }
            val amount = intensity.coerceIn(0.0, 1.0).toFloat()
            val gains = centers.indices.map { index ->
                val bass = if (!bassEnabled) 0f else when {
                    centers[index] <= 125 -> 6f
                    centers[index] <= 250 -> 3f
                    else -> 0f
                } * bassStrength.coerceIn(0.0, 1.0).toFloat()
                ((if (eqEnabled) levels[index] / 100f else 0f) + bass).coerceIn(-18f, 18f)
            }
            // Attenuate before positive EQ; never rely on the final volume slider.
            val headroom = max(0f, gains.maxOrNull() ?: 0f)
            effect.setInputGainAllChannelsTo(if (headroom > 0) -headroom - 1f else 0f)
            for (i in centers.indices) {
                val cutoff = if (i == centers.lastIndex) 22000f else
                    sqrt(centers[i].toDouble() * centers[i + 1]).toFloat().coerceAtMost(22000f)
                effect.setPreEqBandAllChannelsTo(i, DynamicsProcessing.EqBand(true, cutoff, gains[i]))
            }
            val compress = dynamics != "none" && amount > 0f
            val night = dynamics == "night"
            val car = dynamics == "car"
            val ratio = 1f + (if (night) 2f else if (car) 0.6f else 1f) * amount
            val threshold = if (night) -24f else -18f
            val makeup = (if (night) 3f else if (car) 1.5f else 2f) * amount
            effect.setMbcBandAllChannelsTo(0, DynamicsProcessing.MbcBand(
                compress, 22000f, if (night) 15f else 40f, 250f, ratio,
                threshold, 6f, -90f, 1f, 0f, if (compress) makeup else 0f
            ))
            effect.setLimiterAllChannelsTo(DynamicsProcessing.Limiter(
                true, true, 0, 1f, 100f, 20f, -1f, 0f
            ))
            effect.enabled = true
            true
        } catch (_: Exception) { release(); false }
    }
}
