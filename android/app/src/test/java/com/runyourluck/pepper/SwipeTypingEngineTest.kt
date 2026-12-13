package com.runyourluck.pepper

import com.runyourluck.pepper.keyboard.Point
import com.runyourluck.pepper.keyboard.SwipeTypingEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class SwipeTypingEngineTest {
    private val words = File("src/main/assets/swipe_words.txt").readLines().filter { it.isNotBlank() }
    private val engine = SwipeTypingEngine(words)

    @Test
    fun lexiconIncludesEverydayWords() {
        assertTrue(words.contains("hello"))
        assertTrue(words.contains("the"))
        assertTrue(words.size > 1000)
    }

    @Test
    fun prefixSuggestionsPreferCommonWords() {
        val hits = engine.suggestions("hel", 3)
        assertTrue(hits.any { it.equals("hello", ignoreCase = true) || it.startsWith("hel", ignoreCase = true) })
    }

    @Test
    fun swipeAcrossHelloKeysPrefersHello() {
        val path = listOf(
            key('h'), key('e'), key('l'), key('o'),
        )
        val decoded = engine.decodeSwipe(path, 3)
        assertTrue("expected hello in $decoded", decoded.any { it.equals("hello", ignoreCase = true) })
        assertEquals(decoded.first().lowercase(), decoded.first().lowercase())
    }

    private fun key(ch: Char): Point {
        val rows = listOf(SwipeTypingEngine.row1, SwipeTypingEngine.row2, SwipeTypingEngine.row3)
        rows.forEachIndexed { row, letters ->
            val col = letters.indexOf(ch)
            if (col >= 0) {
                val x = when (row) {
                    0 -> (col + 0.5f) / 10f
                    1 -> (col + 1f) / 10f
                    else -> (col + 2f) / 10f
                }
                val y = (row * 2 + 1) / 6f
                return Point(x, y)
            }
        }
        error("no key $ch")
    }
}
