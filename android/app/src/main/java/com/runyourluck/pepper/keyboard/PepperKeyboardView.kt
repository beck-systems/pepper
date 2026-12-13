package com.runyourluck.pepper.keyboard

import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.os.Handler
import android.os.Looper
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import com.runyourluck.pepper.Palette
import kotlin.math.hypot

class PepperKeyboardView(
    context: Context,
    private val swipe: SwipeTypingEngine,
    private val host: Host,
) : View(context) {
    interface Host {
        fun onText(text: String)
        fun onBackspace()
        fun onEnter()
        fun onSpeak()
        fun onSuggestion(word: String)
        fun currentWord(): String
        fun palette(): Palette
        fun speakLabel(): String
        fun suggestions(): List<String>
    }

    private enum class Layer { LETTERS, NUMBERS, SYMBOLS }

    private data class Key(
        val label: String,
        val code: String,
        val rect: RectF,
        val special: Boolean = false,
    )

    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = 42f
    }
    private val trailPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 10f
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val handler = Handler(Looper.getMainLooper())
    private var layer = Layer.LETTERS
    private var shifted = false
    private var caps = false
    private var keys = emptyList<Key>()
    private var letterArea = RectF()
    private val trail = mutableListOf<Pair<Float, Float>>()
    private var downKey: Key? = null
    private var downX = 0f
    private var downY = 0f
    private var swiping = false
    private var lastShiftTap = 0L
    private var lastSpaceTap = 0L
    private val backspaceRepeat = object : Runnable {
        override fun run() {
            host.onBackspace()
            handler.postDelayed(this, 70)
        }
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        layoutKeys(w, h)
    }

    override fun onDraw(canvas: Canvas) {
        val p = host.palette()
        canvas.drawColor(p.mantle)
        drawBar(canvas, p)
        for (key in keys) {
            paint.color = if (key.special) p.surface1 else p.surface0
            canvas.drawRoundRect(key.rect, 16f, 16f, paint)
            textPaint.color = p.text
            textPaint.textSize = if (key.label.length > 2) 28f else 40f
            val label = displayLabel(key)
            val y = key.rect.centerY() - (textPaint.descent() + textPaint.ascent()) / 2f
            canvas.drawText(label, key.rect.centerX(), y, textPaint)
        }
        if (trail.size > 1) {
            val path = Path()
            path.moveTo(trail.first().first, trail.first().second)
            for (i in 1 until trail.size) path.lineTo(trail[i].first, trail[i].second)
            trailPaint.shader = LinearGradient(
                trail.first().first, trail.first().second,
                trail.last().first, trail.last().second,
                p.mauve, p.sapphire, Shader.TileMode.CLAMP,
            )
            canvas.drawPath(path, trailPaint)
            trailPaint.shader = null
        }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x
                downY = event.y
                swiping = false
                trail.clear()
                trail.add(event.x to event.y)
                downKey = hit(event.x, event.y)
                if (downKey?.code == "back") {
                    handler.postDelayed(backspaceRepeat, 380)
                }
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                invalidate()
            }
            MotionEvent.ACTION_MOVE -> {
                trail.add(event.x to event.y)
                if (!swiping && layer == Layer.LETTERS && hypot(event.x - downX, event.y - downY) > 28f) {
                    val start = downKey
                    if (start != null && start.code.length == 1 && start.code[0].isLetter()) {
                        swiping = true
                        handler.removeCallbacks(backspaceRepeat)
                    }
                }
                invalidate()
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                handler.removeCallbacks(backspaceRepeat)
                if (swiping) {
                    finishSwipe()
                } else {
                    val key = hit(event.x, event.y) ?: downKey
                    if (key != null) tap(key)
                }
                trail.clear()
                swiping = false
                downKey = null
                invalidate()
            }
        }
        return true
    }

    fun refresh() {
        if (width > 0) layoutKeys(width, height)
        invalidate()
    }

    private fun drawBar(canvas: Canvas, p: Palette) {
        val bar = RectF(8f, 8f, width - 8f, barHeight() - 6f)
        paint.color = p.surface0
        canvas.drawRoundRect(bar, 18f, 18f, paint)
        val speak = speakRect()
        paint.color = p.mauve
        canvas.drawRoundRect(speak, 16f, 16f, paint)
        textPaint.color = if (p.dark) p.crust else 0xFFEFF1F5.toInt()
        textPaint.textSize = 28f
        val sy = speak.centerY() - (textPaint.descent() + textPaint.ascent()) / 2f
        canvas.drawText(host.speakLabel(), speak.centerX(), sy, textPaint)

        val suggestions = host.suggestions()
        textPaint.color = p.text
        textPaint.textSize = 28f
        val slot = (width - speak.right - 24f) / 3f
        for (i in 0 until 3) {
            val label = suggestions.getOrNull(i) ?: ""
            val cx = speak.right + 16f + slot * i + slot / 2f
            canvas.drawText(label, cx, sy, textPaint)
        }
    }

    private fun speakRect(): RectF {
        val top = 14f
        return RectF(16f, top, 168f, barHeight() - 12f)
    }

    private fun barHeight(): Float = 92f

    private fun layoutKeys(w: Int, h: Int) {
        val top = barHeight()
        val gap = 8f
        val rows: List<List<Pair<String, String>>> = when (layer) {
            Layer.LETTERS -> listOf(
                SwipeTypingEngine.row1.map { it.toString() to it.toString() },
                SwipeTypingEngine.row2.map { it.toString() to it.toString() },
                listOf("shift" to "⇧") + SwipeTypingEngine.row3.map { it.toString() to it.toString() } + listOf("back" to "⌫"),
                listOf("123" to "123", "space" to "space", "enter" to "↵"),
            )
            Layer.NUMBERS -> listOf(
                "1234567890".map { it.toString() to it.toString() },
                listOf("-", "/", ":", ";", "(", ")", "$", "&", "@", "\"").map { it to it },
                listOf("#+=" to "#+=", "." to ".", "," to ",", "?" to "?", "!" to "!", "'" to "'", "back" to "⌫"),
                listOf("ABC" to "ABC", "space" to "space", "enter" to "↵"),
            )
            Layer.SYMBOLS -> listOf(
                listOf("[", "]", "{", "}", "#", "%", "^", "*", "+", "=").map { it to it },
                listOf("_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•").map { it to it },
                listOf("123" to "123", "." to ".", "," to ",", "?" to "?", "!" to "!", "'" to "'", "back" to "⌫"),
                listOf("ABC" to "ABC", "space" to "space", "enter" to "↵"),
            )
        }
        val built = mutableListOf<Key>()
        val rowH = (h - top - gap * (rows.size + 1)) / rows.size
        rows.forEachIndexed { rowIndex, row ->
            val y = top + gap + rowIndex * (rowH + gap)
            if (rowIndex == 3) {
                val widths = floatArrayOf(0.22f, 0.56f, 0.22f)
                var x = gap
                row.forEachIndexed { i, (code, label) ->
                    val kw = (w - gap * 2) * widths[i] - gap
                    built.add(Key(label, code, RectF(x, y, x + kw, y + rowH), special = code.length > 1))
                    x += kw + gap
                }
            } else {
                val kw = (w - gap * (row.size + 1)) / row.size
                row.forEachIndexed { i, (code, label) ->
                    val x = gap + i * (kw + gap)
                    built.add(Key(label, code, RectF(x, y, x + kw, y + rowH), special = code.length > 1 || !code[0].isLetter()))
                }
            }
        }
        keys = built
        val letters = built.filter { it.code.length == 1 && it.code[0].isLetter() }
        letterArea = if (letters.isEmpty()) RectF() else RectF(
            letters.minOf { it.rect.left },
            letters.minOf { it.rect.top },
            letters.maxOf { it.rect.right },
            letters.maxOf { it.rect.bottom },
        )
    }

    private fun hit(x: Float, y: Float): Key? {
        if (speakRect().contains(x, y)) return Key("Speak", "speak", speakRect(), true)
        val suggestions = host.suggestions()
        if (y < barHeight() && x > speakRect().right) {
            val slot = (width - speakRect().right - 24f) / 3f
            val index = ((x - speakRect().right - 16f) / slot).toInt().coerceIn(0, 2)
            val word = suggestions.getOrNull(index) ?: return null
            return Key(word, "suggest:$word", RectF(), true)
        }
        return keys.firstOrNull { it.rect.contains(x, y) }
    }

    private fun tap(key: Key) {
        when {
            key.code == "speak" -> host.onSpeak()
            key.code.startsWith("suggest:") -> host.onSuggestion(key.code.removePrefix("suggest:"))
            key.code == "shift" -> {
                val now = System.currentTimeMillis()
                if (now - lastShiftTap < 320) {
                    caps = !caps
                    shifted = caps
                } else {
                    shifted = !shifted
                    if (!shifted) caps = false
                }
                lastShiftTap = now
            }
            key.code == "back" -> host.onBackspace()
            key.code == "space" -> {
                val now = System.currentTimeMillis()
                if (now - lastSpaceTap < 320) host.onText(". ") else host.onText(" ")
                lastSpaceTap = now
                if (!caps) shifted = false
            }
            key.code == "enter" -> host.onEnter()
            key.code == "123" -> { layer = Layer.NUMBERS; layoutKeys(width, height) }
            key.code == "#+=" -> { layer = Layer.SYMBOLS; layoutKeys(width, height) }
            key.code == "ABC" -> { layer = Layer.LETTERS; layoutKeys(width, height) }
            else -> {
                val text = if (shifted || caps) key.code.uppercase() else key.code
                host.onText(text)
                if (shifted && !caps) shifted = false
            }
        }
        invalidate()
    }

    private fun finishSwipe() {
        if (letterArea.width() <= 1f || letterArea.height() <= 1f) return
        val points = trail.map { (x, y) ->
            Point(
                ((x - letterArea.left) / letterArea.width()).coerceIn(0f, 1f),
                ((y - letterArea.top) / letterArea.height()).coerceIn(0f, 1f),
            )
        }
        val words = swipe.decodeSwipe(points, 3)
        val best = words.firstOrNull() ?: return
        val text = if (shifted || caps) best.replaceFirstChar { it.uppercase() } else best
        host.onSuggestion(text)
        if (shifted && !caps) shifted = false
    }

    private fun displayLabel(key: Key): String {
        if (key.code.length == 1 && key.code[0].isLetter() && (shifted || caps)) return key.label.uppercase()
        if (key.code == "shift" && caps) return "⇪"
        return key.label
    }
}
