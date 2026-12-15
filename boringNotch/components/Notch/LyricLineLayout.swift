import AppKit
import CoreText

private func smoothStep(_ fraction: Double) -> Double {
    let t = min(1, max(0, fraction))
    return t * t * (3 - 2 * t)
}

/// A moving crest with a lower, sustained trail. Each new onset can start while
/// the preceding glyph is settling. Only the source cue controls the fill.
struct LyricWave {
    let onset: Double
    let span: Double
    let release: Double
    static let fall = 0.42

    init(cue: LyricTimeline.Cue, portion: Range<Double> = 0..<1, next: Double, release: Double) {
        let duration = max(0, (cue.end ?? cue.start) - cue.start)
        onset = cue.start + duration * portion.lowerBound
        span = max(0, min(next, cue.start + duration * portion.upperBound) - onset)
        self.release = release
    }

    func lift(at time: Double) -> Double {
        let elapsed = time - onset
        guard span > 0, elapsed > 0, time < release + Self.fall else { return 0 }
        let rise = min(0.86, 0.29 + span * 0.70)
        let crest = smoothStep(elapsed / rise)
        let settle = smoothStep((elapsed - rise) / max(0.62, span - rise + 0.28))
        let tail = 1 - smoothStep((time - release) / Self.fall)
        return min(1.24, span * 7.0) * crest * (1 - 0.24 * settle) * tail
    }
}

/// Shape the whole line before splitting its runs. This keeps kerning, ligatures and wrapping stable
/// as the emphasis moves. All dimensions are in points, including a small inset for the wave.
final class LyricLineLayout {
    private struct Fragment {
        let run: CTRun
        let glyphs: CFRange
        let baseline: CGPoint
        let cue: Int
        let width: CGFloat
        let origin: CGFloat
        let precedingWidth: CGFloat
        let rtl: Bool
        let outline: CGPath?
    }

    private let lines: [(CTLine, CGPoint)]
    private let fragments: [Fragment]
    private let widths: [CGFloat]
    private let waves: [LyricWave]
    private let cues: [LyricTimeline.Cue]
    private let lastChange: Double
    let height: CGFloat

    init(row: LyricTimeline.Row, width: CGFloat) {
        let size = NSFont.preferredFont(forTextStyle: .subheadline).pointSize + 4
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        let lyricFont = LyricsDisplayText.containsPersianScript(row.text)
            ? NSFont(name: "Vazirmatn-Regular", size: size) ?? font : font
        let string = NSAttributedString(string: row.text, attributes: [
            .font: lyricFont,
            .ligature: 0,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ])
        let typesetter = CTTypesetterCreateWithAttributedString(string)
        var lines: [(CTLine, CGPoint)] = []
        var fragments: [Fragment] = []
        var widths = [CGFloat](repeating: 0, count: row.cues.count)
        let units = row.cues.isEmpty ? [] : Self.motionUnits(in: row.text)
        var start = 0
        var y: CGFloat = 3
        while start < string.length {
            let count = Self.lineBreak(typesetter, start: start, length: string.length, width: max(1, width - 8))
            guard count > 0 else { break }
            let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            let advance = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            let x = (width - advance + CTLineGetTrailingWhitespaceWidth(line)) / 2
            let point = CGPoint(x: x, y: y + ascent)
            lines.append((line, point))
            if !row.cues.isEmpty {
                for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                    let n = CTRunGetGlyphCount(run)
                    var indices = [CFIndex](repeating: 0, count: n)
                    CTRunGetStringIndices(run, CFRange(), &indices)
                    var first = 0
                    while first < n {
                        guard let cue = row.cues.firstIndex(where: { $0.range.contains(indices[first]) }) else { break }
                        var last = first + 1
                        while last < n && row.cues[cue].range.contains(indices[last])
                                && units[indices[first]] == units[indices[last]] { last += 1 }
                        let glyphs = CFRange(location: first, length: last - first)
                        let span = CTRunGetTypographicBounds(run, glyphs, nil, nil, nil)
                        var origin = CGPoint.zero
                        CTRunGetPositions(run, CFRange(location: first, length: 1), &origin)
                        let outline = Self.outline(of: run, glyphs: glyphs)
                        fragments.append(Fragment(run: run, glyphs: glyphs, baseline: point, cue: cue,
                                                  width: span, origin: origin.x, precedingWidth: widths[cue],
                                                  rtl: CTRunGetStatus(run).contains(.rightToLeft),
                                                  outline: outline))
                        widths[cue] += span
                        first = last
                    }
                }
            }
            y += ceil(ascent + descent + leading) + 2
            start += count
        }
        self.cues = row.cues
        // The small height difference persists through breaths inside a line.
        let lastFill = row.cues.map { $0.end ?? $0.start }.max() ?? 0
        let release = min(lastFill, row.motionEnd)
        waves = fragments.map { fragment in
            let index = fragment.cue
            let cue = row.cues[index]
            let width = widths[index]
            let left = fragment.precedingWidth
            let right = left + fragment.width
            let next = index + 1 < row.cues.count ? row.cues[index + 1].start : row.motionEnd
            let from = width > 0 ? max(0, min(1, left / width)) : 0
            let to = width > 0 ? max(from, min(1, right / width)) : 0
            return LyricWave(cue: cue, portion: from..<to, next: min(next, row.motionEnd), release: release)
        }
        lastChange = max(lastFill, release + LyricWave.fall)
        self.lines = lines
        self.fragments = fragments
        self.widths = widths
        height = y + 1
    }

    /// Use the shaped outlines at fractional positions even on a 1x display.
    /// A bitmap glyph (such as a color emoji) retains the Core Text renderer.
    private static func outline(of run: CTRun, glyphs: CFRange) -> CGPath? {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let value = attributes[kCTFontAttributeName] else { return nil }
        let font = value as! CTFont
        var ids = [CGGlyph](repeating: 0, count: glyphs.length)
        var points = [CGPoint](repeating: .zero, count: glyphs.length)
        CTRunGetGlyphs(run, glyphs, &ids)
        CTRunGetPositions(run, glyphs, &points)
        let outline = CGMutablePath()
        for (id, position) in zip(ids, points) {
            guard let path = CTFontCreatePathForGlyph(font, id, nil) else { return nil }
            outline.addPath(path, transform: .init(translationX: position.x, y: position.y))
        }
        return outline
    }

    /// Each Han character and each space-delimited word can move with the light.
    /// Keep all UTF-16 offsets of a composed character together.
    private static func motionUnits(in text: String) -> [Int] {
        var result: [Int] = []
        var unit = 0
        var newWord = false
        for character in text {
            let han = character.unicodeScalars.first?.properties.isIdeographic == true
            if han || newWord { unit += 1 }
            result.append(contentsOf: repeatElement(unit, count: character.utf16.count))
            newWord = character.isWhitespace || han
        }
        return result
    }

    /// Reuse identical ink for incoming and completed rows while the panel moves.
    func sampleTime(at time: Double) -> Double? {
        guard let first = cues.first else { return nil }
        return min(lastChange, max(first.start.nextDown, time))
    }

    private static func lineBreak(_ typesetter: CTTypesetter, start: Int, length: Int, width: CGFloat) -> Int {
        let count = CTTypesetterSuggestLineBreak(typesetter, start, width)
        let remaining = length - start
        guard count > 0, count < remaining,
              CTTypesetterSuggestLineBreak(typesetter, start + count, width) == remaining - count else {
            return count
        }
        // Balance the final pair of lines at a natural break when both halves still fit.
        let pair = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: remaining))
        let half = CTLineGetTypographicBounds(pair, nil, nil, nil) / 2
        let split = CTTypesetterSuggestLineBreak(typesetter, start, half + 1)
        guard split > 0, split < count,
              CTTypesetterSuggestLineBreak(typesetter, start + split, width) == remaining - split else { return count }
        return split
    }

    /// The canvas uses a top-left origin. Core Text draws upwards from a baseline.
    func draw(in context: CGContext, at time: Double?, highlight: CGColor, reduceMotion: Bool) {
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.setShouldSubpixelPositionFonts(true)
        context.setShouldSubpixelQuantizeFonts(false)
        guard let time, !fragments.isEmpty else {
            context.setFillColor(time == nil ? CGColor.white : highlight)
            for (line, point) in lines {
                context.textPosition = CGPoint(x: point.x, y: -point.y)
                CTLineDraw(line, context)
            }
            return
        }

        let dim = CGColor(gray: 1, alpha: 0.53)
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [highlight, dim] as CFArray, locations: [0, 1])
        for (i, fragment) in fragments.enumerated() {
            let progress = cues[fragment.cue].progress(at: time)
            let width = widths[fragment.cue]
            let feather = min(6, width * 0.42)
            let filled = (width + 2 * feather) * progress - feather - fragment.precedingWidth
            let full = progress >= 1 || filled >= fragment.width + feather
            let partial = !full && progress > 0 && filled > -feather && feather > 0
            let lift = reduceMotion ? 0 : waves[i].lift(at: time)
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: fragment.baseline.x, y: -fragment.baseline.y + lift)
            context.setFillColor(full ? highlight : dim)
            if let outline = fragment.outline {
                context.addPath(outline)
                if partial { context.clip() } else { context.fillPath() }
            } else {
                context.textPosition = .zero
                context.setTextDrawingMode(partial ? .clip : .fill)
                CTRunDraw(fragment.run, context, fragment.glyphs)
            }
            if partial, let gradient {
                let edge = fragment.origin + (fragment.rtl ? fragment.width - filled : filled)
                let radius = fragment.rtl ? -feather : feather
                context.drawLinearGradient(gradient,
                    start: CGPoint(x: edge - radius, y: 0),
                    end: CGPoint(x: edge + radius, y: 0),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }
    }
}

/// The panel and every glyph sample the same song position. Measurements stay fixed during playback.
final class LyricPanelLayout: ObservableObject {
    struct Item: Identifiable {
        let id: Int
        let target: LyricTimeline.Target
        let layout: LyricLineLayout?
        let center: CGFloat
        let height: CGFloat
        let start: Double
    }

    struct Frame {
        let center: CGFloat
        let focus: LyricTimeline.Focus
        let from: Int
        let to: Int
        let phase: Double
        let progress: Double
    }

    let timeline: LyricTimeline
    let items: [Item]
    private let slots: [LyricTimeline.Target: Int]
    private let transitions: [ClosedRange<Double>]

    init(timeline: LyricTimeline, width: CGFloat) {
        self.timeline = timeline
        var items: [Item] = []
        var offset: CGFloat = 0
        for (index, target) in timeline.targets.enumerated() {
            let layout: LyricLineLayout?
            let start: Double
            switch target {
            case .line(let row):
                layout = LyricLineLayout(row: timeline.rows[row], width: width)
                start = timeline.rows[row].start
            case .gap(let next):
                layout = nil
                start = timeline.gaps[next]!.start
            }
            let height = layout?.height ?? 22
            items.append(Item(id: index, target: target, layout: layout, center: offset + height / 2,
                              height: height, start: start))
            offset += height + 14
        }
        self.items = items
        slots = Dictionary(uniqueKeysWithValues: items.map { ($0.target, $0.id) })
        transitions = items.map { item in
            guard item.id > 0 else { return item.start...item.start }
            let previous = items[item.id - 1]
            let spacing = item.center - previous.center
            // The departing row leads the next one. Longer moves have more time to settle.
            let duration = min(0.88, 0.56 + spacing * 0.0035)
            let span = max(0, item.start - previous.start)
            let nextSpan = item.id + 1 < items.count ? max(0, items[item.id + 1].start - item.start) : .infinity
            let approach: Double
            switch (previous.target, item.target) {
            case (_, .gap):
                approach = 0
            case (.gap, .line):
                approach = duration * 0.28
            case let (.line(outgoing), .line(incoming)):
                let row = timeline.rows[outgoing]
                let breath = max(0, item.start - (row.end ?? item.start))
                let timed = !row.cues.isEmpty && !timeline.rows[incoming].cues.isEmpty
                // A supplied rest allows the visual handoff to finish before the first word.
                let lead = timed ? 0.83 : 0.40
                approach = duration * lead + min(duration * 0.70, breath * 0.72)
            }
            let before = min(span * 0.64, approach)
            let after = min(nextSpan * 0.34, duration - before)
            return (item.start - before)...(item.start + after)
        }
    }

    // A rounded acceleration with a longer glide into the resting position.
    private static func travel(_ phase: Double, lag: Double) -> Double {
        let x = min(1, max(0, (phase - lag) / (1 - lag)))
        let t = 1 - x
        return 1 - t * t * t * t * t * (1 + 5 * x)
    }

    func visibleItems(center: CGFloat, height: CGFloat) -> ArraySlice<Item> {
        let radius = height / 2 + 32
        var low = 0, high = items.count
        while low < high {
            let mid = (low + high) / 2
            let item = items[mid]
            if item.center + item.height / 2 < center - radius {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return items[low...].prefix { $0.center - $0.height / 2 <= center + radius }
    }

    func frame(at time: Double, reduceMotion: Bool = false) -> Frame {
        let focus = timeline.focus(at: time)
        let index = slots[focus.target] ?? 0
        func settled(_ id: Int) -> Frame {
            Frame(center: items.isEmpty ? 0 : items[id].center, focus: focus, from: id, to: id, phase: 1, progress: 1)
        }
        guard !reduceMotion, !items.isEmpty else { return settled(index) }
        let next = index + 1
        let destination = next < items.count && time >= transitions[next].lowerBound ? next : index
        let window = transitions[destination]
        guard destination > 0, time < window.upperBound else { return settled(destination) }
        let source = destination - 1
        let phase = max(0, (time - window.lowerBound) / (window.upperBound - window.lowerBound))
        let progress = Self.travel(phase, lag: 0.065)
        let center = items[source].center + (items[destination].center - items[source].center) * progress
        return Frame(center: center, focus: focus, from: source, to: destination, phase: phase, progress: progress)
    }

    func offset(of item: Item, frame: Frame) -> CGFloat {
        guard frame.from != frame.to else { return item.center - frame.center }
        // Successive rows follow the same path a little later. Their order stays fixed.
        let lag = Double(min(3, max(0, item.id - frame.from))) * 0.065
        let distance = items[frame.to].center - items[frame.from].center
        return item.center - items[frame.from].center - distance * Self.travel(frame.phase, lag: lag)
    }

    func emphasis(of item: Item, frame: Frame, time: Double, reduceMotion: Bool = false) -> Double {
        guard item.id == frame.from || item.id == frame.to else { return 0 }
        let blend = smoothStep(frame.phase / 0.50)
        let amount = item.id == frame.to ? blend : 1 - blend
        switch item.target {
        case .gap:
            guard item.id > 0, !reduceMotion else { return amount }
            return amount * smoothStep((time - item.start) / 0.15)
        case .line(let index):
            if reduceMotion { return frame.focus.active == index ? 1 : 0 }
            var strength = amount
            if (item.id == 0 && item.start > 0) || timeline.gaps[index] != nil {
                strength *= smoothStep((time - item.start) / 0.21)
            }
            // Short breaths are part of the handoff. A real break or outro can fade independently.
            if index + 1 == timeline.rows.count, let end = timeline.rows[index].focusEnd {
                strength *= 1 - smoothStep((time - end) / 0.36)
            }
            return strength
        }
    }
}
