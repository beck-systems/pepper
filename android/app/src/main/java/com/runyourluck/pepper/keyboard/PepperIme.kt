package com.runyourluck.pepper.keyboard

import android.Manifest
import android.content.pm.PackageManager
import android.inputmethodservice.InputMethodService
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import androidx.core.content.ContextCompat
import com.runyourluck.pepper.Catppuccin
import com.runyourluck.pepper.PcmRecorder
import com.runyourluck.pepper.PepperApp
import com.runyourluck.pepper.PepperPrefs

class PepperIme : InputMethodService(), PepperKeyboardView.Host {
    private lateinit var prefs: PepperPrefs
    private lateinit var swipe: SwipeTypingEngine
    private var keyboard: PepperKeyboardView? = null
    private val recorder = PcmRecorder()
    private val handler = Handler(Looper.getMainLooper())
    private var listening = false
    private var transcribing = false
    private var committedPartial = ""
    private var lastPartialAt = 0L

    private val watch = object : Runnable {
        override fun run() {
            if (!listening) return
            val prefsNow = prefs
            if (prefsNow.autoStop && recorder.heardSpeech && recorder.silenceMs >= 1100) {
                finishDictation()
                return
            }
            val now = System.currentTimeMillis()
            if (!transcribing && recorder.heardSpeech && now - lastPartialAt > 2800) {
                lastPartialAt = now
                val snap = recorder.snapshot()
                if (snap.size > 16000) {
                    transcribing = true
                    keyboard?.refresh()
                    app().engine.runOnWorker {
                        val text = app().engine.transcribe(snap, save = false)
                        handler.post {
                            transcribing = false
                            if (listening && !text.isNullOrBlank()) {
                                replacePartial(text)
                            }
                            keyboard?.refresh()
                        }
                    }
                }
            }
            handler.postDelayed(this, 120)
        }
    }

    override fun onCreate() {
        super.onCreate()
        prefs = PepperPrefs(this)
        val words = assets.open("swipe_words.txt").bufferedReader().readLines().filter { it.isNotBlank() }
        swipe = SwipeTypingEngine(words)
    }

    override fun onCreateInputView(): View {
        val view = PepperKeyboardView(this, swipe, this)
        keyboard = view
        view.minimumHeight = (resources.displayMetrics.density * 292).toInt()
        return view
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        keyboard?.refresh()
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        if (listening) finishDictation()
        super.onFinishInputView(finishingInput)
    }

    override fun palette() = Catppuccin.palette(prefs.flavor)

    override fun speakLabel(): String = when {
        transcribing -> "…"
        listening -> "Stop"
        else -> "Speak"
    }

    override fun suggestions(): List<String> {
        val word = currentWord()
        return if (word.isBlank()) emptyList() else swipe.suggestions(word, 3)
    }

    override fun currentWord(): String {
        val before = currentInputConnection?.getTextBeforeCursor(32, 0)?.toString() ?: return ""
        return before.takeLastWhile { it.isLetter() || it == '\'' }
    }

    override fun onText(text: String) {
        currentInputConnection?.commitText(text, 1)
        keyboard?.refresh()
    }

    override fun onSuggestion(word: String) {
        val ic = currentInputConnection ?: return
        val current = currentWord()
        if (current.isNotEmpty()) ic.deleteSurroundingText(current.length, 0)
        ic.commitText("$word ", 1)
        keyboard?.refresh()
    }

    override fun onBackspace() {
        val ic = currentInputConnection ?: return
        val selected = ic.getSelectedText(0)
        if (!selected.isNullOrEmpty()) {
            ic.commitText("", 1)
        } else {
            ic.deleteSurroundingText(1, 0)
        }
        keyboard?.refresh()
    }

    override fun onEnter() {
        val ic = currentInputConnection ?: return
        val action = currentInputEditorInfo?.imeOptions?.and(EditorInfo.IME_MASK_ACTION)
        if (action != null && action != EditorInfo.IME_ACTION_NONE && action != EditorInfo.IME_ACTION_UNSPECIFIED) {
            ic.performEditorAction(action)
        } else {
            ic.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_ENTER))
            ic.sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_ENTER))
        }
    }

    override fun onSpeak() {
        if (listening) {
            finishDictation()
            return
        }
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            currentInputConnection?.commitText("", 1)
            // The keyboard cannot show the permission dialog. Tell the user where to grant it.
            keyboard?.contentDescription = "Open Pepper and allow the microphone"
            android.widget.Toast.makeText(this, "Open Pepper and allow the microphone, then try Speak again.", android.widget.Toast.LENGTH_LONG).show()
            return
        }
        try {
            recorder.start()
        } catch (err: Exception) {
            android.widget.Toast.makeText(this, err.message ?: "Microphone failed", android.widget.Toast.LENGTH_SHORT).show()
            return
        }
        listening = true
        committedPartial = ""
        lastPartialAt = System.currentTimeMillis()
        keyboard?.refresh()
        app().engine.runOnWorker { app().engine.ensureLoaded() }
        handler.post(watch)
    }

    private fun finishDictation() {
        if (!listening) return
        listening = false
        handler.removeCallbacks(watch)
        val samples = recorder.stop()
        transcribing = true
        keyboard?.refresh()
        app().engine.runOnWorker {
            val text = app().engine.transcribe(samples, save = true)
            handler.post {
                transcribing = false
                if (!text.isNullOrBlank()) replacePartial(text, trailingSpace = true)
                else if (committedPartial.isNotEmpty()) {
                    // Leave whatever partial text already landed.
                }
                committedPartial = ""
                keyboard?.refresh()
            }
        }
    }

    private fun replacePartial(text: String, trailingSpace: Boolean = false) {
        val ic = currentInputConnection ?: return
        if (committedPartial.isNotEmpty()) {
            ic.deleteSurroundingText(committedPartial.length, 0)
        }
        val out = if (trailingSpace) "$text " else text
        ic.commitText(out, 1)
        committedPartial = out
    }

    private fun app(): PepperApp = application as PepperApp
}
