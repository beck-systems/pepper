package com.runyourluck.pepper

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import java.text.DateFormat
import java.util.Date

class MainActivity : AppCompatActivity() {
    private lateinit var prefs: PepperPrefs
    private lateinit var root: LinearLayout
    private lateinit var status: TextView
    private lateinit var transcript: TextView
    private lateinit var recordButton: Button
    private lateinit var progress: ProgressBar
    private lateinit var historyBox: LinearLayout
    private lateinit var modelsBox: LinearLayout
    private val recorder = PcmRecorder()
    private val handler = Handler(Looper.getMainLooper())
    private var tab = 0
    private var panels = listOf<View>()

    private val watch = object : Runnable {
        override fun run() {
            if (!recorder.recording) return
            if (prefs.autoStop && recorder.heardSpeech && recorder.silenceMs >= 1100) {
                stopAndTranscribe()
                return
            }
            handler.postDelayed(this, 120)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = PepperPrefs(this)
        root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        setContentView(root)
        render()
        maybeLoadModel()
    }

    override fun onResume() {
        super.onResume()
        render()
    }

    private fun render() {
        val palette = Catppuccin.palette(prefs.flavor)
        window.statusBarColor = palette.base
        window.navigationBarColor = palette.crust
        root.setBackgroundColor(palette.base)
        root.removeAllViews()

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(18), dp(20), dp(8))
        }
        header.addView(label("Pepper", 28f, palette.text, bold = true))
        header.addView(label("On-device Whisper dictation. The model download is the only network step.", 14f, palette.subtext))
        val flavors = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        Flavor.entries.forEach { flavor ->
            flavors.addView(chip(flavor.label, flavor == prefs.flavor, palette) {
                prefs.flavor = flavor
                render()
            })
        }
        header.addView(flavors)
        root.addView(header)

        val dictate = dictatePanel(palette)
        val keyboard = keyboardPanel(palette)
        val history = historyPanel(palette)
        val models = modelsPanel(palette)
        panels = listOf(dictate, keyboard, history, models)
        panels.forEachIndexed { index, panel ->
            panel.visibility = if (index == tab) View.VISIBLE else View.GONE
            root.addView(panel, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        }

        val nav = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(palette.mantle)
            setPadding(dp(8), dp(8), dp(8), dp(10))
        }
        listOf("Dictate", "Keyboard", "History", "Models").forEachIndexed { index, name ->
            val button = chip(name, index == tab, palette) {
                tab = index
                render()
            }
            nav.addView(button, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        }
        root.addView(nav)
    }

    private fun dictatePanel(palette: com.runyourluck.pepper.Palette): View {
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(8), dp(20), dp(12))
        }
        status = label(appEngine().status, 14f, palette.subtext)
        col.addView(status)
        progress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            visibility = View.GONE
        }
        col.addView(progress, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(8)))
        recordButton = Button(this).apply {
            text = if (recorder.recording) "Stop" else "Record"
            setBackgroundColor(if (recorder.recording) palette.red else palette.mauve)
            setTextColor(if (palette.dark) palette.crust else 0xFFEFF1F5.toInt())
            setOnClickListener { toggleRecord() }
        }
        col.addView(recordButton, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(52)).apply { topMargin = dp(12) })
        val auto = chip(if (prefs.autoStop) "Auto-stop on pause: on" else "Auto-stop on pause: off", prefs.autoStop, palette) {
            prefs.autoStop = !prefs.autoStop
            render()
        }
        col.addView(auto)
        transcript = label(prefs.loadHistory().firstOrNull()?.text ?: "Tap Record and speak. Transcription stays on this phone.", 18f, palette.text)
        transcript.setPadding(0, dp(16), 0, dp(8))
        val scroll = ScrollView(this)
        scroll.addView(transcript)
        col.addView(scroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        val copy = Button(this).apply {
            text = "Copy transcript"
            setOnClickListener {
                val text = transcript.text?.toString().orEmpty()
                val clip = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
                clip.setPrimaryClip(ClipData.newPlainText("Pepper", text))
                Toast.makeText(this@MainActivity, "Copied", Toast.LENGTH_SHORT).show()
            }
        }
        col.addView(copy)
        return col
    }

    private fun keyboardPanel(palette: com.runyourluck.pepper.Palette): View {
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(8), dp(20), dp(12))
        }
        col.addView(label("Pepper keyboard", 22f, palette.text, bold = true))
        col.addView(label("1. Allow the microphone.\n2. Enable Pepper in keyboard settings.\n3. Switch to Pepper with the keyboard button, then tap Speak.", 15f, palette.subtext))
        col.addView(Button(this).apply {
            text = "Allow microphone"
            setOnClickListener { requestMic() }
        })
        col.addView(Button(this).apply {
            text = "Open keyboard settings"
            setOnClickListener { startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)) }
        })
        col.addView(Button(this).apply {
            text = "Switch keyboard"
            setOnClickListener {
                (getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager).showInputMethodPicker()
            }
        })
        col.addView(label("Try it here", 16f, palette.text, bold = true).also { it.setPadding(0, dp(12), 0, dp(6)) })
        col.addView(EditText(this).apply {
            hint = "Tap here, switch to Pepper, and dictate"
            setTextColor(palette.text)
            setHintTextColor(palette.overlay0)
            setBackgroundColor(palette.surface0)
            setPadding(dp(12), dp(12), dp(12), dp(12))
            minLines = 4
            gravity = Gravity.TOP
        })
        return ScrollView(this).apply { addView(col) }
    }

    private fun historyPanel(palette: com.runyourluck.pepper.Palette): View {
        val scroll = ScrollView(this)
        historyBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(8), dp(20), dp(12))
        }
        val items = prefs.loadHistory()
        if (items.isEmpty()) {
            historyBox.addView(label("No transcripts yet.", 16f, palette.subtext))
        }
        val fmt = DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT)
        items.forEach { item ->
            val card = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setBackgroundColor(palette.surface0)
                setPadding(dp(12), dp(10), dp(12), dp(10))
            }
            card.addView(label("${item.model} · ${item.language} · ${"%.1f".format(item.durationSec)}s", 12f, palette.subtext))
            card.addView(label(item.text, 16f, palette.text))
            card.addView(label(fmt.format(Date(item.createdAt)), 12f, palette.overlay0))
            historyBox.addView(card, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { bottomMargin = dp(8) })
        }
        scroll.addView(historyBox)
        return scroll
    }

    private fun modelsPanel(palette: com.runyourluck.pepper.Palette): View {
        val scroll = ScrollView(this)
        modelsBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(8), dp(20), dp(12))
        }
        modelsBox.addView(label("Models", 22f, palette.text, bold = true))
        modelsBox.addView(label("Quantized Whisper models run on the phone CPU. Tiny is the safe choice on an older device.", 14f, palette.subtext))
        ModelCatalog.all.forEach { model ->
            val selected = prefs.modelId == model.id
            val card = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setBackgroundColor(if (selected) palette.surface1 else palette.surface0)
                setPadding(dp(12), dp(10), dp(12), dp(10))
            }
            val state = if (appEngine().isDownloaded(model)) "Downloaded" else "Not downloaded"
            card.addView(label("${model.label}  ${model.params}  ${model.size}", 18f, palette.text, bold = true))
            card.addView(label("${model.memory} RAM · $state", 13f, palette.subtext))
            card.addView(label(model.note, 13f, palette.subtext))
            card.addView(Button(this).apply {
                text = if (selected) "Selected" else "Use ${model.label}"
                setOnClickListener {
                    prefs.modelId = model.id
                    maybeLoadModel()
                    render()
                }
            })
            modelsBox.addView(card, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(10) })
        }
        val languages = listOf("en" to "English", "auto" to "Auto", "es" to "Spanish", "fr" to "French", "de" to "German")
        modelsBox.addView(label("Language", 16f, palette.text, bold = true).also { it.setPadding(0, dp(16), 0, 0) })
        val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        languages.forEach { (id, name) ->
            row.addView(chip(name, prefs.language == id, palette) {
                prefs.language = id
                render()
            })
        }
        modelsBox.addView(row)
        scroll.addView(modelsBox)
        return scroll
    }

    private fun toggleRecord() {
        if (recorder.recording) {
            stopAndTranscribe()
            return
        }
        if (!hasMic()) {
            requestMic()
            return
        }
        try {
            recorder.start()
        } catch (err: Exception) {
            Toast.makeText(this, err.message ?: "Microphone failed", Toast.LENGTH_LONG).show()
            return
        }
        recordButton.text = "Stop"
        status.text = "Listening…"
        handler.post(watch)
    }

    private fun stopAndTranscribe() {
        handler.removeCallbacks(watch)
        val samples = recorder.stop()
        recordButton.text = "Record"
        status.text = "Transcribing…"
        appEngine().runOnWorker {
            val ok = appEngine().ensureLoaded { message, frac ->
                handler.post { showProgress(message, frac) }
            }
            val text = if (ok) appEngine().transcribe(samples, save = true) else null
            handler.post {
                progress.visibility = View.GONE
                status.text = appEngine().status
                if (!text.isNullOrBlank()) transcript.text = text
            }
        }
    }

    private fun maybeLoadModel() {
        val model = ModelCatalog.byId(prefs.modelId)
        if (!appEngine().isDownloaded(model)) {
            statusOrNull()?.text = "Download ${model.label} from Models, or tap Record to download it first."
            return
        }
        appEngine().runOnWorker {
            appEngine().ensureLoaded { message, _ -> handler.post { statusOrNull()?.text = message } }
        }
    }

    private fun showProgress(message: String, frac: Float?) {
        statusOrNull()?.text = message
        if (frac == null) {
            progress.visibility = View.GONE
        } else {
            progress.visibility = View.VISIBLE
            progress.progress = (frac * 100).toInt()
        }
    }

    private fun statusOrNull(): TextView? = if (this::status.isInitialized) status else null

    private fun hasMic(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun requestMic() {
        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECORD_AUDIO), 7)
    }

    private fun appEngine(): WhisperEngine = (application as PepperApp).engine

    private fun label(text: String, size: Float, color: Int, bold: Boolean = false): TextView =
        TextView(this).apply {
            this.text = text
            textSize = size
            setTextColor(color)
            if (bold) typeface = Typeface.DEFAULT_BOLD
        }

    private fun chip(text: String, selected: Boolean, palette: Palette, onClick: () -> Unit): Button =
        Button(this).apply {
            this.text = text
            isAllCaps = false
            textSize = 12f
            setBackgroundColor(if (selected) palette.mauve else palette.surface0)
            setTextColor(if (selected && palette.dark) palette.crust else palette.text)
            setOnClickListener { onClick() }
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.marginEnd = dp(6)
            lp.topMargin = dp(8)
            layoutParams = lp
        }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
