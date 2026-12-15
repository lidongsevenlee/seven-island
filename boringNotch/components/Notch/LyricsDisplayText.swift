//
//  LyricsDisplayText.swift
//  boringNotch
//

import Foundation

enum LyricsDisplayText {
    struct Line: Equatable {
        let text: String
        let isCurrent: Bool
    }

    typealias SyncedLine = (time: Double, text: String)

    struct CharacterTiming: Codable, Equatable, Sendable {
        let start: Double
        let end: Double?

        init(start: Double, end: Double? = nil) {
            self.start = start
            self.end = end
        }
    }

    private static let lxWordTiming = try! NSRegularExpression(pattern: #"<(\d+),(\d+)>"#)
    private static let lrcWordTiming = try! NSRegularExpression(pattern: #"<(\d+:\d+(?:\.\d+)?)>"#)
    private static let lineTag = try! NSRegularExpression(pattern: #"^\[(\d+:\d+(?:\.\d+)?)\]"#)

    static func lrcOffset(_ lyric: String) -> Double? {
        for line in lyric.split(whereSeparator: \.isNewline) {
            let row = line.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if row.lowercased().hasPrefix("[offset:"), row.hasSuffix("]"),
               let milliseconds = Int(row.dropFirst(8).dropLast()) {
                return Double(milliseconds) / 1000
            }
        }
        return nil
    }

    static func lxMusicTimeline(_ lyric: String, offset: Double) -> DesktopLyricsCache.Entry? {
        let entry = parseSyncedLyrics(lyric, offset: offset, lxMusic: true)
        return entry.quality == 3 ? entry : nil
    }

    /// Enhanced LRC supplies absolute starts. LX Music supplies relative starts and durations in ms.
    static func parseSyncedLyrics(
        _ lyric: String, offset: Double? = nil, lxMusic: Bool = false
    ) -> DesktopLyricsCache.Entry {
        let shift = offset ?? lrcOffset(lyric) ?? 0
        let pattern = lxMusic ? lxWordTiming : lrcWordTiming
        var rows: [DesktopLyricsCache.Entry.Row] = []
        for raw in lyric.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            guard let tag = lineTag.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let marker = Range(tag.range, in: line), let stamp = Range(tag.range(at: 1), in: line),
                  let timestamp = timestampValue(from: line[stamp]) else { continue }
            let start = timestamp - shift
            let body = String(line[marker.upperBound...]).trimmingCharacters(in: .whitespaces)
            if body.isEmpty {
                if let previous = rows.last, previous.line.time < start, previous.line.end == nil,
                   start >= (previous.timings.last?.end ?? previous.timings.last?.start ?? 0) {
                    rows[rows.count - 1].line.end = start
                }
                continue
            }
            let matches = pattern.matches(in: body, range: NSRange(body.startIndex..., in: body))
            var text = ""
            var timings: [CharacterTiming] = []
            var lastEnd: Double?
            var cursor = body.startIndex
            var current: CharacterTiming?

            for match in matches {
                guard let range = Range(match.range, in: body),
                      let stamp = Range(match.range(at: 1), in: body) else { continue }
                let word = body[cursor..<range.lowerBound]
                text += word
                let boundary = timestampValue(from: body[stamp]).map { $0 - shift }
                let closingTag = range.upperBound == body.endIndex || body[range.upperBound...].hasPrefix("<")
                if var current {
                    if closingTag, let boundary, boundary > current.start {
                        current = CharacterTiming(start: current.start, end: boundary)
                        lastEnd = boundary
                    }
                    timings.append(contentsOf: repeatElement(current, count: word.count))
                }

                if lxMusic, let length = Range(match.range(at: 2), in: body),
                   let ms = Double(body[stamp]), let duration = Double(body[length]), (ms + duration).isFinite {
                    current = CharacterTiming(start: start + ms / 1000, end: start + (ms + duration) / 1000)
                } else if let boundary {
                    current = CharacterTiming(start: boundary)
                } else {
                    current = nil
                }
                cursor = range.upperBound
            }
            let tail = body[cursor...]
            text += tail
            if let current {
                timings.append(contentsOf: repeatElement(current, count: tail.count))
            }
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let end = tail.isEmpty ? lastEnd : nil
            rows.append((.init(time: max(0, start), text: text, end: end), timings.count == text.count ? timings : []))
        }
        return .init(rows: rows)
    }

    static func lines(fromPlainLyrics lyrics: String) -> [String] {
        lyrics
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func singleLine(fromPlainLyrics lyrics: String) -> String {
        lines(fromPlainLyrics: lyrics).first ?? ""
    }

    static func multiline(fromPlainLyrics lyrics: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        return lines(fromPlainLyrics: lyrics)
            .prefix(limit)
            .joined(separator: "\n")
    }

    static func displayFallback(isFetching: Bool) -> String {
        isFetching ? "Loading lyrics..." : "无歌词"
    }

    static func containsPersianScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let value = scalar.value
            return value >= 0x0600 && value <= 0x06FF
        }
    }

    static func currentSyncedIndex(from syncedLyrics: [(time: Double, text: String)], elapsed: Double) -> Int? {
        guard let first = syncedLyrics.first, elapsed >= first.time else { return nil }

        var low = 0
        var high = syncedLyrics.count - 1
        var index = 0

        while low <= high {
            let mid = (low + high) / 2
            if syncedLyrics[mid].time <= elapsed {
                index = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        return index
    }

    static func matchesPlaybackTimeline(_ candidate: [SyncedLine], reference: [SyncedLine]) -> Bool {
        guard !reference.isEmpty else { return false }

        let candidatesByText = Dictionary(grouping: candidate, by: { normalizedLyricLine($0.text) })
        let matched = reference.filter { line in
            let text = normalizedLyricLine(line.text)
            return !text.isEmpty && candidatesByText[text, default: []].contains {
                abs($0.time - line.time) <= 1
            }
        }.count
        return matched >= min(reference.count, 3) && matched * 3 >= reference.count * 2
    }

    static func matchesLyricText(_ candidate: [SyncedLine], reference: String) -> Bool {
        let officialLines = Set(lines(fromPlainLyrics: reference).map(normalizedLyricLine).filter { !$0.isEmpty })
        guard !officialLines.isEmpty else { return false }
        let candidateLines = Set(candidate.map { normalizedLyricLine($0.text) }.filter { !$0.isEmpty })
        let matches = officialLines.intersection(candidateLines).count
        return matches >= min(officialLines.count, 3) &&
            matches * 3 >= officialLines.count * 2 &&
            matches * 3 >= candidateLines.count * 2
    }

    private static func normalizedLyricLine(_ text: String) -> String {
        let simplified = text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
        return simplified.replacingOccurrences(of: "妳", with: "你")
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    private static func timestampValue(from text: Substring) -> Double? {
        let parts = text.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]),
              seconds < 60, (minutes * 60 + seconds).isFinite else { return nil }
        return minutes * 60 + seconds
    }

    static func syncedWindow(from syncedLyrics: [(time: Double, text: String)], elapsed: Double, limit: Int = 3) -> [Line] {
        guard let currentIndex = currentSyncedIndex(from: syncedLyrics, elapsed: elapsed) else {
            return []
        }

        let safeLimit = max(limit, 1)
        let beforeCount = safeLimit / 2
        let afterCount = safeLimit - beforeCount - 1
        let startIndex = currentIndex - beforeCount
        let endIndex = currentIndex + afterCount

        return (startIndex...endIndex).map { index in
            let text = syncedLyrics.indices.contains(index) ? syncedLyrics[index].text : ""
            return Line(text: text, isCurrent: index == currentIndex)
        }
    }
}

/// One cue spans the characters that share an interval in the source. Core Text uses UTF-16 offsets.
struct LyricTimeline: Sendable {
    struct Cue: Equatable, Sendable {
        let range: Range<Int>
        let start: Double
        let end: Double?

        func progress(at time: Double) -> Double {
            guard time >= start else { return 0 }
            guard let end, end > start else { return 1 }
            return min(1, (time - start) / (end - start))
        }
    }

    struct Row: Sendable {
        let text: String
        let start: Double
        let end: Double?
        let cues: [Cue]
        let motionEnd: Double
        let focusEnd: Double?

        init(line: DesktopLyricsCache.Entry.Line, timings: [LyricsDisplayText.CharacterTiming], next: Double?) {
            text = line.text
            start = line.time
            let explicitEnd = line.end.flatMap { $0.isFinite && $0 > line.time ? $0 : nil }
            cues = Self.cues(text: line.text, timings: timings, start: line.time, limit: next, end: explicitEnd)
            let stop = explicitEnd ?? cues.last?.end ?? next
            motionEnd = min(next ?? .infinity, explicitEnd ?? .infinity)
            end = stop
            // Let the completed line settle through a short breath before the next scroll.
            if let stop, let next, next - stop < 0.55 {
                focusEnd = next
            } else {
                focusEnd = stop
            }
        }

        private static func cues(text: String, timings: [LyricsDisplayText.CharacterTiming],
                                 start: Double, limit: Double?, end: Double?) -> [Cue] {
            guard !timings.isEmpty, timings.count == text.count else { return [] }
            var cues: [Cue] = []
            var offset = 0
            var first = 0
            for (index, character) in text.enumerated() {
                let timing = timings[index]
                guard timing.start.isFinite, timing.start >= start || start == 0,
                      timing.start < (limit ?? .infinity), timing.start < (end ?? .infinity),
                      timing.end.map({ $0.isFinite && $0 >= timing.start }) ?? true else { return [] }
                offset += character.utf16.count
                let next = index + 1 < timings.count ? timings[index + 1] : nil
                if next == timing { continue }
                if let next, next.start < timing.start { return [] }
                // Start-only LRC can use the next word boundary. The last onset has no implicit duration.
                let stop = timing.end ?? next?.start ?? end
                cues.append(.init(range: first..<offset, start: timing.start, end: stop))
                first = offset
            }
            return cues
        }
    }

    struct Gap: Equatable, Sendable {
        let start: Double
        let end: Double

        init?(start: Double, end: Double, isIntro: Bool = false) {
            // An interlude needs room for both the entry and the exit of the dots.
            guard end - start >= (isIntro ? 2 : 3) else { return nil }
            self.start = start
            self.end = end
        }

        func brightness(dot: Int, at time: Double) -> Double {
            let progress = (time - start) / (end - start)
            let value = min(1, max(0, progress * 3 - Double(dot)))
            return 0.28 + 0.72 * value * value * (3 - 2 * value)
        }
    }

    enum Target: Hashable, Sendable {
        case gap(Int)
        case line(Int)
    }

    struct Focus: Equatable {
        let target: Target
        let active: Int?
    }

    let id = UUID()
    let lines: [LyricsDisplayText.SyncedLine]
    let rows: [Row]
    let gaps: [Int: Gap]
    let targets: [Target]

    /// Rank recordings by rows with usable timing, then by independent highlight intervals.
    var timingCoverage: (lines: Int, cues: Int) {
        rows.reduce(into: (lines: 0, cues: 0)) { coverage, row in
            if !row.cues.isEmpty { coverage.lines += 1 }
            coverage.cues += row.cues.count
        }
    }

    init(entry: DesktopLyricsCache.Entry) {
        lines = entry.syncedLines
        var rows: [Row] = []
        var gaps: [Int: Gap] = [:]
        var targets: [Target] = []
        for index in entry.lines.indices {
            let timings = entry.characterTimings.indices.contains(index) ? entry.characterTimings[index] : []
            let next = entry.lines.indices.contains(index + 1) ? entry.lines[index + 1].time : nil
            let row = Row(line: entry.lines[index], timings: timings, next: next)
            let previousEnd = rows.last?.end ?? 0
            if let gap = Gap(start: previousEnd, end: row.start, isIntro: index == 0) {
                gaps[index] = gap
                targets.append(.gap(index))
            }
            rows.append(row)
            targets.append(.line(index))
        }
        self.rows = rows
        self.gaps = gaps
        self.targets = targets
    }

    func focus(at time: Double) -> Focus {
        let index = LyricsDisplayText.currentSyncedIndex(from: lines, elapsed: time)
        let next = (index ?? -1) + 1
        if let gap = gaps[next], time >= gap.start {
            return Focus(target: .gap(next), active: nil)
        }
        guard let index else { return Focus(target: .line(0), active: nil) }
        let singing = time < (rows[index].focusEnd ?? .infinity)
        return Focus(target: .line(index), active: singing ? index : nil)
    }

    func nextBoundary(after time: Double) -> Double? {
        guard let index = LyricsDisplayText.currentSyncedIndex(from: lines, elapsed: time) else {
            return rows.first?.start
        }
        let next = rows.indices.contains(index + 1) ? rows[index + 1].start : nil
        if let end = rows[index].focusEnd, end > time { return min(end, next ?? .infinity) }
        return next
    }
}
