package com.runyourluck.pepper

import android.content.Context
import android.os.SystemClock
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min

class WhisperEngine(private val context: Context) {
    private val prefs = PepperPrefs(context)
    private val worker = Executors.newSingleThreadExecutor()
    private val lock = Any()

    @Volatile var status: String = "Choose a model"
        private set
    @Volatile var downloadProgress: Float? = null
        private set
    @Volatile var loadedModelId: String? = null
        private set
    @Volatile var busy: Boolean = false
        private set

    fun modelFile(model: WhisperModel): File = File(File(context.filesDir, "models"), model.fileName)

    fun isDownloaded(model: WhisperModel): Boolean {
        val file = modelFile(model)
        return file.exists() && file.length() > 1_000_000
    }

    fun ensureLoaded(onProgress: (String, Float?) -> Unit = { _, _ -> }): Boolean {
        val model = ModelCatalog.byId(prefs.modelId)
        if (loadedModelId == model.id && isDownloaded(model)) return true
        busy = true
        return try {
            if (!isDownloaded(model)) {
                download(model, onProgress)
            }
            status = "Loading ${model.label}…"
            onProgress(status, null)
            val ok = synchronized(lock) { WhisperNative.init(modelFile(model).absolutePath) }
            if (!ok) {
                status = "Could not load ${model.label}"
                onProgress(status, null)
                false
            } else {
                loadedModelId = model.id
                status = "${model.label} ready on this phone"
                onProgress(status, null)
                true
            }
        } catch (err: Exception) {
            status = err.message ?: "Model setup failed"
            onProgress(status, null)
            false
        } finally {
            busy = false
            downloadProgress = null
        }
    }

    fun transcribe(samples: FloatArray, save: Boolean): String? {
        if (samples.size < 1600) {
            status = "Audio too short"
            return null
        }
        if (!ensureLoaded()) return null
        busy = true
        status = "Transcribing on this phone…"
        return try {
            val threads = min(4, max(2, Runtime.getRuntime().availableProcessors() - 1))
            val raw = synchronized(lock) {
                WhisperNative.transcribe(samples, prefs.language, threads)
            }
            val cleaned = clean(raw)
            if (cleaned.isEmpty()) {
                status = "No speech detected"
                null
            } else {
                if (save) {
                    val history = prefs.loadHistory()
                    history.add(
                        0,
                        SavedTranscript(
                            text = cleaned,
                            model = ModelCatalog.byId(prefs.modelId).label,
                            language = prefs.language.uppercase(),
                            durationSec = samples.size / 16000.0,
                            createdAt = System.currentTimeMillis(),
                        ),
                    )
                    prefs.saveHistory(history)
                }
                status = "${ModelCatalog.byId(prefs.modelId).label} ready on this phone"
                cleaned
            }
        } catch (err: Exception) {
            status = err.message ?: "Transcription failed"
            null
        } finally {
            busy = false
        }
    }

    fun runOnWorker(block: () -> Unit) {
        worker.execute(block)
    }

    private fun download(model: WhisperModel, onProgress: (String, Float?) -> Unit) {
        val dest = modelFile(model)
        dest.parentFile?.mkdirs()
        val partial = File(dest.parentFile, dest.name + ".part")
        status = "Downloading ${model.label}…"
        onProgress(status, 0f)
        val started = SystemClock.elapsedRealtime()
        val conn = (URL(model.url).openConnection() as HttpURLConnection).apply {
            instanceFollowRedirects = true
            connectTimeout = 20_000
            readTimeout = 30_000
        }
        conn.connect()
        if (conn.responseCode !in 200..299) {
            throw IllegalStateException("Download failed (${conn.responseCode}). Check Wi‑Fi and try again.")
        }
        val total = conn.contentLengthLong
        conn.inputStream.use { input ->
            FileOutputStream(partial).use { output ->
                val buf = ByteArray(64 * 1024)
                var readTotal = 0L
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    output.write(buf, 0, n)
                    readTotal += n
                    if (total > 0) {
                        val frac = (readTotal.toFloat() / total.toFloat()).coerceIn(0f, 1f)
                        downloadProgress = frac
                        val pct = (frac * 100).toInt()
                        status = "Downloading ${model.label}… $pct%"
                        onProgress(status, frac)
                    }
                }
            }
        }
        conn.disconnect()
        if (partial.length() < 1_000_000) {
            partial.delete()
            throw IllegalStateException("Download was incomplete. Try again on Wi‑Fi.")
        }
        if (dest.exists()) dest.delete()
        if (!partial.renameTo(dest)) {
            throw IllegalStateException("Could not save the model file.")
        }
        val seconds = (SystemClock.elapsedRealtime() - started) / 1000
        status = "${model.label} downloaded in ${seconds}s"
        onProgress(status, 1f)
    }

    companion object {
        fun clean(raw: String): String {
            val artifacts = listOf(
                "[BLANK_AUDIO]", "[SILENCE]", "(silence)", "[Music]", "(music)",
                "[inaudible]", "(inaudible)", "[laughter]", "(laughter)", "[applause]",
                "(speaking in foreign language)",
            )
            var s = raw
            for (token in artifacts) {
                s = s.replace(token, "", ignoreCase = true)
            }
            return s.trim()
        }
    }
}
