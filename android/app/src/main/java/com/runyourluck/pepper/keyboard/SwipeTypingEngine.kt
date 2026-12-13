package com.runyourluck.pepper.keyboard

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max

data class Point(val x: Float, val y: Float)

/**
 * Geometric swipe decoder ported from the iOS Pepper keyboard.
 * Coordinates are normalized 0..1 across the three letter rows.
 */
class SwipeTypingEngine(words: List<String>) {
    private data class Entry(
        val word: String,
        val first: Char,
        val last: Char,
        val rank: Float,
        val template: List<Point>,
    )

    private val keyCenters: Map<Char, Point>
    private val neighbors: Map<Char, Set<Char>>
    private val entries: List<Entry>
    private val sampleCount = 20

    init {
        val centers = mutableMapOf<Char, Point>()
        row1.forEachIndexed { i, ch -> centers[ch] = Point((i + 0.5f) / 10f, 1f / 6f) }
        row2.forEachIndexed { i, ch -> centers[ch] = Point((i + 1f) / 10f, 3f / 6f) }
        row3.forEachIndexed { i, ch -> centers[ch] = Point((i + 2f) / 10f, 5f / 6f) }
        keyCenters = centers

        val nbrs = mutableMapOf<Char, Set<Char>>()
        for ((a, pa) in centers) {
            val set = mutableSetOf(a)
            for ((b, pb) in centers) {
                val dx = pa.x - pb.x
                val dy = (pa.y - pb.y) * 0.65f
                if (hypot(dx, dy) <= 0.22f) set.add(b)
            }
            nbrs[a] = set
        }
        neighbors = nbrs

        val total = max(1, words.size - 1)
        entries = words.mapIndexedNotNull { idx, raw ->
            val letters = raw.lowercase().filter { centers.containsKey(it) }
            if (letters.length < 2) return@mapIndexedNotNull null
            val points = mutableListOf<Point>()
            var prev: Char? = null
            for (ch in letters) {
                if (ch != prev) {
                    points.add(centers.getValue(ch))
                    prev = ch
                }
            }
            Entry(
                word = raw,
                first = letters.first(),
                last = letters.last(),
                rank = idx.toFloat() / total.toFloat(),
                template = resample(points, sampleCount),
            )
        }
    }

    fun nearestKey(point: Point): Char? {
        var best: Char? = null
        var bestDist = Float.MAX_VALUE
        for ((ch, center) in keyCenters) {
            val d = hypot(point.x - center.x, (point.y - center.y) * 0.6f)
            if (d < bestDist) {
                bestDist = d
                best = ch
            }
        }
        return best
    }

    fun decodeSwipe(points: List<Point>, maxResults: Int = 3): List<String> {
        if (points.size < 2) return emptyList()
        val startKey = nearestKey(points.first()) ?: return emptyList()
        val endKey = nearestKey(points.last()) ?: return emptyList()
        val allowedStarts = neighbors[startKey] ?: setOf(startKey)
        val allowedEnds = neighbors[endKey] ?: setOf(endKey)
        val inputPath = resample(points, sampleCount)
        val inputLen = polylineLength(points)

        val scored = mutableListOf<Pair<String, Float>>()
        for (entry in entries) {
            if (entry.first !in allowedStarts || entry.last !in allowedEnds) continue
            var distSum = 0f
            for (i in 0 until sampleCount) {
                val a = inputPath[i]
                val b = entry.template[i]
                distSum += hypot(a.x - b.x, (a.y - b.y) * 0.72f)
            }
            val meanDist = distSum / sampleCount
            val startBonus = if (entry.first == startKey) -0.025f else 0.03f
            val endBonus = if (entry.last == endKey) -0.025f else 0.03f
            val lenDiff = abs(inputLen - polylineLength(entry.template)) * 0.08f
            val score = meanDist + startBonus + endBonus + lenDiff + entry.rank * 0.045f
            if (score < 0.34f) scored.add(entry.word to score)
        }
        scored.sortBy { it.second }
        val out = mutableListOf<String>()
        val seen = mutableSetOf<String>()
        for ((word, _) in scored) {
            val key = word.lowercase()
            if (seen.add(key)) {
                out.add(word)
                if (out.size >= maxResults) break
            }
        }
        return out
    }

    fun suggestions(prefix: String, maxResults: Int = 3): List<String> {
        val lower = prefix.trim().lowercase()
        if (lower.isEmpty()) return emptyList()
        val out = mutableListOf<String>()
        for (entry in entries) {
            val word = entry.word.lowercase()
            if (word.startsWith(lower) && word != lower) {
                if (entry.word !in out) out.add(entry.word)
                if (out.size >= maxResults) break
            }
        }
        return out
    }

    companion object {
        val row1 = "qwertyuiop".toList()
        val row2 = "asdfghjkl".toList()
        val row3 = "zxcvbnm".toList()

        fun polylineLength(pts: List<Point>): Float {
            var total = 0f
            for (i in 1 until pts.size) {
                total += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
            }
            return total
        }

        fun resample(points: List<Point>, count: Int): List<Point> {
            if (points.isEmpty()) return emptyList()
            if (points.size == 1) return List(count) { points.first() }
            val total = polylineLength(points)
            if (total < 1e-5f) return List(count) { points.first() }
            val step = total / (count - 1)
            val result = mutableListOf(points.first())
            var accumulated = 0f
            var prev = points.first()
            var idx = 1
            while (idx < points.size && result.size < count) {
                val curr = points[idx]
                val seg = hypot(curr.x - prev.x, curr.y - prev.y)
                if (accumulated + seg >= step && seg > 1e-6f) {
                    val t = (step - accumulated) / seg
                    val next = Point(prev.x + t * (curr.x - prev.x), prev.y + t * (curr.y - prev.y))
                    result.add(next)
                    prev = next
                    accumulated = 0f
                } else {
                    accumulated += seg
                    prev = curr
                    idx++
                }
            }
            while (result.size < count) result.add(points.last())
            return result
        }
    }
}
