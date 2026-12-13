package com.runyourluck.pepper

import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

class PcmRecorder {
    private var recorder: AudioRecord? = null
    private var thread: Thread? = null
    private val samples = ArrayList<Short>(16000 * 8)
    private val lock = Any()

    @Volatile var recording: Boolean = false
        private set
    @Volatile var level: Float = 0.08f
        private set
    @Volatile var heardSpeech: Boolean = false
        private set

    fun start() {
        stopQuietly()
        val minBuf = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        val rec = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            max(minBuf, SAMPLE_RATE / 2),
        )
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            rec.release()
            throw IllegalStateException("Microphone is not available.")
        }
        synchronized(lock) { samples.clear() }
        heardSpeech = false
        level = 0.08f
        recorder = rec
        recording = true
        rec.startRecording()
        thread = Thread({
            val buf = ShortArray(SAMPLE_RATE / 10)
            var silentMs = 0
            while (recording) {
                val n = rec.read(buf, 0, buf.size)
                if (n <= 0) continue
                var sum = 0.0
                synchronized(lock) {
                    for (i in 0 until n) {
                        samples.add(buf[i])
                        val v = buf[i] / 32768.0
                        sum += v * v
                    }
                    // Cap at 60 seconds so an older phone does not fill memory.
                    if (samples.size > SAMPLE_RATE * 60) {
                        samples.subList(0, samples.size - SAMPLE_RATE * 60).clear()
                    }
                }
                val rms = sqrt(sum / n).toFloat()
                level = max(0.08f, min(1f, rms * 8f))
                if (rms > SPEECH_RMS) {
                    heardSpeech = true
                    silentMs = 0
                } else if (heardSpeech) {
                    silentMs += 100
                }
                silenceMs = silentMs
            }
        }, "pepper-mic").also { it.start() }
    }

    @Volatile var silenceMs: Int = 0
        private set

    fun snapshot(): FloatArray = synchronized(lock) { toFloat(samples) }

    fun stop(): FloatArray {
        recording = false
        try {
            thread?.join(400)
        } catch (_: InterruptedException) {
        }
        thread = null
        stopQuietly()
        return snapshot()
    }

    private fun stopQuietly() {
        recording = false
        val rec = recorder
        recorder = null
        if (rec != null) {
            try {
                rec.stop()
            } catch (_: Exception) {
            }
            rec.release()
        }
    }

    companion object {
        const val SAMPLE_RATE = 16000
        private const val SPEECH_RMS = 0.018f

        private fun toFloat(src: List<Short>): FloatArray {
            val out = FloatArray(src.size)
            for (i in src.indices) out[i] = src[i] / 32768f
            return out
        }
    }
}
