import CoreGraphics
import Foundation
import UIKit

/// Fast, low-memory (< 1 MB) geometric swipe-to-type decoder + tap-typing predictor
/// designed specifically for iOS Keyboard Extension memory constraints.
final class SwipeTypingEngine {
    struct KeyCenter {
        let char: Character
        let row: Int
        let x: Double // normalized 0.0 ... 1.0 across QWERTY width
        let y: Double // normalized 0.0 ... 1.0 across 3 letter rows
    }

    private struct LexiconEntry {
        let word: String
        let firstChar: Character
        let lastChar: Character
        let rankScore: Double // smaller is more common (0.0 ... 1.0)
        let template: [CGPoint] // resampled 20-point normalized path
    }

    static let row1: [Character] = Array("qwertyuiop")
    static let row2: [Character] = Array("asdfghjkl")
    static let row3: [Character] = Array("zxcvbnm")

    private let keyCenters: [Character: CGPoint]
    private let neighbors: [Character: Set<Character>]
    private let entries: [LexiconEntry]
    private let checker = UITextChecker()
    private let sampleCount = 20

    init() {
        var centers: [Character: CGPoint] = [:]
        for (i, ch) in Self.row1.enumerated() {
            centers[ch] = CGPoint(x: (Double(i) + 0.5) / 10.0, y: 1.0 / 6.0)
        }
        for (i, ch) in Self.row2.enumerated() {
            centers[ch] = CGPoint(x: (Double(i) + 1.0) / 10.0, y: 3.0 / 6.0)
        }
        for (i, ch) in Self.row3.enumerated() {
            centers[ch] = CGPoint(x: (Double(i) + 2.0) / 10.0, y: 5.0 / 6.0)
        }
        self.keyCenters = centers

        // Precompute nearby keys (within radius 0.21 in normalized space) for fast start/end filtering.
        var nbrs: [Character: Set<Character>] = [:]
        for (a, pa) in centers {
            var set: Set<Character> = [a]
            for (b, pb) in centers {
                let dx = pa.x - pb.x
                let dy = (pa.y - pb.y) * 0.65
                if hypot(dx, dy) <= 0.22 {
                    set.insert(b)
                }
            }
            nbrs[a] = set
        }
        self.neighbors = nbrs

        // Build resampled geometric templates for every word in the frequency-ordered lexicon.
        let words = SwipeLexicon.words
        let total = max(1, words.count - 1)
        var built: [LexiconEntry] = []
        built.reserveCapacity(words.count)

        for (idx, raw) in words.enumerated() {
            let word = raw.lowercased()
            let letters = word.filter { centers[$0] != nil }
            guard let first = letters.first, let last = letters.last, letters.count >= 2 else { continue }

            // Collapse immediate duplicate characters (e.g. "hello" -> path h-e-l-o)
            var keyPoints: [CGPoint] = []
            var prev: Character? = nil
            for ch in letters {
                if ch != prev, let pt = centers[ch] {
                    keyPoints.append(pt)
                    prev = ch
                }
            }
            guard !keyPoints.isEmpty else { continue }
            let sampled = Self.resample(points: keyPoints, count: sampleCount)
            let rank = Double(idx) / Double(total)
            built.append(
                LexiconEntry(
                    word: raw,
                    firstChar: first,
                    lastChar: last,
                    rankScore: rank,
                    template: sampled
                )
            )
        }
        self.entries = built
    }

    /// Maps a normalized (0...1, 0...1) touch point on the 3-row QWERTY grid to its closest letter.
    func nearestKey(atNormalized point: CGPoint) -> Character? {
        var bestChar: Character?
        var bestDist = Double.greatestFiniteMagnitude
        for (ch, center) in keyCenters {
            let dx = point.x - center.x
            let dy = (point.y - center.y) * 0.6
            let d = hypot(dx, dy)
            if d < bestDist {
                bestDist = d
                bestChar = ch
            }
        }
        return bestChar
    }

    /// Decodes a normalized touch path (coordinates in 0...1 across the 3-row QWERTY grid)
    /// into the top ranked word candidates.
    func decodeSwipe(normalizedPoints: [CGPoint], maxResults: Int = 3) -> [String] {
        guard normalizedPoints.count >= 2,
              let firstPt = normalizedPoints.first,
              let lastPt = normalizedPoints.last,
              let startKey = nearestKey(atNormalized: firstPt),
              let endKey = nearestKey(atNormalized: lastPt) else {
            return []
        }

        let allowedStarts = neighbors[startKey] ?? [startKey]
        let allowedEnds = neighbors[endKey] ?? [endKey]

        let inputPath = Self.resample(points: normalizedPoints, count: sampleCount)
        let inputLen = Self.polylineLength(normalizedPoints)

        var scored: [(word: String, score: Double)] = []
        scored.reserveCapacity(64)

        for entry in entries {
            guard allowedStarts.contains(entry.firstChar),
                  allowedEnds.contains(entry.lastChar) else { continue }

            // Point-by-point spatial distance between user path and ideal key path
            var distSum: Double = 0
            for i in 0..<sampleCount {
                let a = inputPath[i]
                let b = entry.template[i]
                let dx = a.x - b.x
                let dy = (a.y - b.y) * 0.72
                distSum += hypot(dx, dy)
            }
            let meanDist = distSum / Double(sampleCount)

            // Endpoint bonuses keep start & end keys crisp
            let startExactBonus: Double = (entry.firstChar == startKey) ? -0.025 : 0.03
            let endExactBonus: Double = (entry.lastChar == endKey) ? -0.025 : 0.03

            // Penalize huge path length mismatch (e.g. short 2-letter swipe matching a long zigzag word)
            let templateLen = Self.polylineLength(entry.template)
            let lenDiff = abs(inputLen - templateLen) * 0.08

            // Gentle frequency bias so common words beat rare neighbors on ties
            let freqBias = entry.rankScore * 0.045

            let totalScore = meanDist + startExactBonus + endExactBonus + lenDiff + freqBias
            if totalScore < 0.34 {
                scored.append((entry.word, totalScore))
            }
        }

        scored.sort { $0.score < $1.score }

        var results: [String] = []
        var seen: Set<String> = []
        for item in scored {
            let key = item.word.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                results.append(item.word)
                if results.count >= maxResults { break }
            }
        }
        return results
    }

    /// Returns tap-typing completions & spell-check suggestions for the word currently being typed.
    func suggestions(forCurrentWord word: String, maxResults: Int = 3) -> [String] {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let nsWord = trimmed as NSString
        let fullRange = NSRange(location: 0, length: nsWord.length)
        var out: [String] = []

        // 1. Check spelling fixes if misspelled
        let misspelled = checker.rangeOfMisspelledWord(
            in: trimmed,
            range: fullRange,
            startingAt: 0,
            wrap: false,
            language: "en_US"
        )
        if misspelled.location != NSNotFound,
           let guesses = checker.guesses(forWordRange: misspelled, in: trimmed, language: "en_US") {
            out.append(contentsOf: guesses.prefix(maxResults))
        }

        // 2. Prefix completions from iOS system lexicon
        if out.count < maxResults,
           let completions = checker.completions(forPartialWordRange: fullRange, in: trimmed, language: "en_US") {
            for c in completions where !out.contains(c) {
                out.append(c)
                if out.count >= maxResults { break }
            }
        }

        // 3. Fallback prefix scan in our frequency-ordered lexicon
        if out.count < maxResults {
            let lower = trimmed.lowercased()
            for entry in entries where entry.word.lowercased().hasPrefix(lower) && entry.word.lowercased() != lower {
                if !out.contains(entry.word) {
                    out.append(entry.word)
                    if out.count >= maxResults { break }
                }
            }
        }

        return Array(out.prefix(maxResults))
    }

    // MARK: - Geometry Helpers

    private static func polylineLength(_ pts: [CGPoint]) -> Double {
        guard pts.count >= 2 else { return 0 }
        var total: Double = 0
        for i in 1..<pts.count {
            total += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
        }
        return total
    }

    private static func resample(points: [CGPoint], count: Int) -> [CGPoint] {
        guard let first = points.first else { return [] }
        if points.count == 1 {
            return Array(repeating: first, count: count)
        }

        let totalLen = polylineLength(points)
        if totalLen < 1e-5 {
            return Array(repeating: first, count: count)
        }

        let step = totalLen / Double(count - 1)
        var result: [CGPoint] = [first]
        result.reserveCapacity(count)

        var accumulated: Double = 0
        var prev = first
        var idx = 1

        while idx < points.count && result.count < count {
            let curr = points[idx]
            let segLen = hypot(curr.x - prev.x, curr.y - prev.y)
            if accumulated + segLen >= step && segLen > 1e-6 {
                let t = (step - accumulated) / segLen
                let nx = prev.x + t * (curr.x - prev.x)
                let ny = prev.y + t * (curr.y - prev.y)
                let newPt = CGPoint(x: nx, y: ny)
                result.append(newPt)
                prev = newPt
                accumulated = 0
            } else {
                accumulated += segLen
                prev = curr
                idx += 1
            }
        }

        while result.count < count {
            result.append(points.last ?? first)
        }
        return result
    }
}
