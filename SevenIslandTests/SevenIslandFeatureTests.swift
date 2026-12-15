import AppKit
import CoreGraphics
import Foundation
import Defaults
@testable import Seven_Island

@discardableResult
func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) -> Bool {
    if actual != expected {
        fputs("FAIL: \(message)\n  expected: \(expected)\n  actual: \(actual)\n", stderr)
        exit(1)
    }
    return true
}

func testClipboardHistoryDeduplicatesAndFiltersSensitiveText() {
    let normal = ClipboardHistoryStore.nextItems(
        inserting: "hello island",
        into: [],
        limit: 5
    )
    expectEqual(normal.map(\.content), ["hello island"], "records normal clipboard text")

    let deduped = ClipboardHistoryStore.nextItems(
        inserting: "hello island",
        into: normal,
        limit: 5
    )
    expectEqual(deduped.count, 1, "deduplicates repeated clipboard text")

    let sensitive = ClipboardHistoryStore.nextItems(
        inserting: "sk-proj-1234567890abcdefghijklmnopqrstuvwxyz",
        into: deduped,
        limit: 5
    )
    expectEqual(sensitive.map(\.content), ["hello island"], "filters sensitive-looking text")
}

func testClipboardHistoryRespectsMaximumItemLimit() {
    var items: [ClipboardHistoryItem] = []
    for index in 0..<6 {
        items = ClipboardHistoryStore.nextItems(
            inserting: "item \(index)",
            into: items,
            limit: 3
        )
    }

    expectEqual(items.map(\.content), ["item 5", "item 4", "item 3"], "keeps newest items up to limit")
}

func testProjectsLoadFirstLevelDirectories() throws {
    let temp = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temp) }

    let projectsDirectory = temp.appendingPathComponent("Projects", isDirectory: true)
    try FileManager.default.createDirectory(at: projectsDirectory, withIntermediateDirectories: true)

    let beta = projectsDirectory.appendingPathComponent("Beta", isDirectory: true)
    let alpha = projectsDirectory.appendingPathComponent("Alpha", isDirectory: true)
    let hidden = projectsDirectory.appendingPathComponent(".Hidden", isDirectory: true)
    let nested = beta.appendingPathComponent("Nested", isDirectory: true)
    try FileManager.default.createDirectory(at: beta, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: alpha, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try "not a folder".write(to: projectsDirectory.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)

    let service = ProjectLauncherService(
        storageJSONURL: temp.appendingPathComponent("missing-storage.json"),
        stateDatabaseURL: temp.appendingPathComponent("missing.vscdb")
    )

    let previousDepth = Defaults[.vscodeScanDepth]
    let previousIncludeHidden = Defaults[.vscodeIncludeHidden]
    Defaults[.vscodeScanDepth] = 1
    Defaults[.vscodeIncludeHidden] = false
    defer {
        Defaults[.vscodeScanDepth] = previousDepth
        Defaults[.vscodeIncludeHidden] = previousIncludeHidden
    }
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 200)], ofItemAtPath: alpha.path)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 100)], ofItemAtPath: beta.path)
    let projects = service.loadProjects(from: projectsDirectory, includeMissing: false, limit: 30)
    expectEqual(
        projects.map { $0.url.standardizedFileURL.path },
        [alpha.standardizedFileURL.path, beta.standardizedFileURL.path],
        "loads first-level project folders by modification time"
    )
    expectEqual(projects.first?.name, "Alpha", "uses folder name as display name")
}

@MainActor
func testProjectOpenMethods() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("Project & A+B #项目 \(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let codex = ProjectOpenMethod.codex
    let link = codex.link(for: directory)!
    let components = URLComponents(url: link, resolvingAgainstBaseURL: false)!
    expectEqual(components.scheme, "codex", "uses Codex's desktop scheme")
    expectEqual(components.path, "/new", "uses the local chat route")
    expectEqual(components.queryItems, [URLQueryItem(name: "path", value: directory.path)], "round-trips the workspace path")
    expectEqual(components.percentEncodedQuery?.contains("+"), false, "escapes plus signs in query values")
    expectEqual(ProjectOpenMethod.preferred(in: ProjectOpenMethod.presets, id: ProjectOpenMethod.vscode.id),
                .vscode, "uses VS Code as the initial default")

    let method = ProjectOpenMethod(title: "Check folder", kind: .command,
                                  executablePath: "/bin/test", argumentTemplate: "-d\n{path}")
    expectEqual(method.arguments(for: directory), ["-d", directory.path], "passes the project path as one argument")
    let data = try JSONEncoder().encode(method)
    expectEqual(try JSONDecoder().decode(ProjectOpenMethod.self, from: data), method, "persists a custom open method")
    try await ProjectLauncherService().open(ProjectItem(url: directory), with: method)
}

func testAppLauncherScansMultipleDirectories() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }

    func makeApp(at url: URL, name: String) throws {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        let binaries = contents.appendingPathComponent("MacOS", isDirectory: true)
        try files.createDirectory(at: binaries, withIntermediateDirectories: true)
        let info: [String: String] = [
            "CFBundleIdentifier": "test.seven-island.\(UUID().uuidString)",
            "CFBundleDisplayName": name,
            "CFBundleExecutable": "TestApp",
            "CFBundlePackageType": "APPL",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        let executable = binaries.appendingPathComponent("TestApp")
        try "#!/bin/sh\nexit 0\n".write(to: executable, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
    }

    let applications = root.appendingPathComponent("Applications", isDirectory: true)
    let utilities = applications.appendingPathComponent("Utilities", isDirectory: true)
    let extra = root.appendingPathComponent("Tools", isDirectory: true)
    let first = utilities.appendingPathComponent("Alpha Tool.app", isDirectory: true)
    let second = extra.appendingPathComponent("Beta.app", isDirectory: true)
    try makeApp(at: first, name: "Alpha")
    try makeApp(at: second, name: "Beta Display Name")
    let projectMethod = ProjectOpenMethod.forApplication(second)
    expectEqual(projectMethod.title, "Beta Display Name", "names a project opener after the selected app")
    expectEqual(projectMethod.kind, .folder, "selecting an app automatically configures folder opening")
    expectEqual(projectMethod.applicationURL, second, "retains the selected app's path")
    try makeApp(at: second.appendingPathComponent("Contents/Helpers/Embedded.app"), name: "Embedded Helper")
    try "document".write(to: extra.appendingPathComponent("Not an app.app"), atomically: true, encoding: .utf8)
    try files.createSymbolicLink(at: extra.appendingPathComponent("Alpha Shortcut.app"), withDestinationURL: first)
    let jar = extra.appendingPathComponent("Gamma Tool.JAR")
    try Data().write(to: jar)
    try files.createSymbolicLink(at: applications.appendingPathComponent("Gamma Shortcut.jar"), withDestinationURL: jar)
    try files.createDirectory(at: extra.appendingPathComponent("Directory.jar"), withIntermediateDirectories: false)

    let items = AppLauncherService.loadApplications(from: [applications, utilities, extra])
    expectEqual(items.map(\.url.path), [first, second, jar].map { $0.resolvingSymlinksInPath().path },
                "finds bundles and regular JAR files across directories and keeps one entry per path")
    expectEqual(items.map(\.kind), [.app, .app, .jar], "identifies JAR files case-insensitively")
    expectEqual(items.map(\.name), ["Alpha", "Beta Display Name", "Gamma Tool.JAR"], "uses app display names and JAR filenames")
    expectEqual(items.last?.matches(query: "tool.jar"), true, "searches the JAR extension")
    expectEqual(items.first?.matches(query: "alpha tool"), true, "searches the app filename")
    expectEqual(items.first?.matches(query: "UTILITIES"), true, "searches the app directory")
    let configured = AppLauncherService.applicationDirectories(adding: [extra, extra])
    expectEqual(configured.last?.path, extra.resolvingSymlinksInPath().path, "adds custom directories after defaults")
    expectEqual(configured.count, AppLauncherService.defaultApplicationDirectories.count + 1,
                "keeps one entry per configured directory")
}

func testLyricsDisplayTextBuildsSingleAndMultilineLyrics() {
    let plainLyrics = """

    First line

    Second line
    Third line
    Fourth line
    """

    expectEqual(
        LyricsDisplayText.singleLine(fromPlainLyrics: plainLyrics),
        "First line",
        "closed notch uses the first non-empty plain lyric line"
    )
    expectEqual(
        LyricsDisplayText.multiline(fromPlainLyrics: plainLyrics, limit: 3),
        "First line\nSecond line\nThird line",
        "expanded home limits plain lyrics to multiple readable lines"
    )
}

func testLyricsDisplayTextCentersCurrentSyncedLyricInWindow() {
    let syncedLyrics: [(time: Double, text: String)] = [
        (0, "Before"),
        (10, "Current"),
        (20, "After"),
        (30, "Later")
    ]

    let window = LyricsDisplayText.syncedWindow(from: syncedLyrics, elapsed: 12)
    expectEqual(window.map(\.text), ["Before", "Current", "After"], "expanded synced lyrics centers the current line")
    expectEqual(window.map(\.isCurrent), [false, true, false], "marks only the center current lyric as active")
}

func testLyricWaveFollowsCuesAndSeeks() {
    let entry = LyricsDisplayText.parseSyncedLyrics("[00:10.00]<00:10.00>A<00:11.00>B<00:13.00>C<00:16.00>D\n[00:20.00]Next")
    let timeline = LyricTimeline(entry: entry)
    let cues = timeline.rows[0].cues
    expectEqual(cues.count, 4, "uses each distinct onset")
    expectEqual(cues[1].progress(at: 12), 0.5, "follows the B-to-C interval")
    expectEqual(cues[2].progress(at: 15), 2.0 / 3, "follows the C-to-D interval")
    expectEqual(cues[1].progress(at: 10.99), 0, "seeking back clears the highlight")
    let held = LyricWave(cue: cues[1], next: 13, release: 13)
    expectEqual(held.lift(at: 11), 0, "starts on the baseline")
    expectEqual(held.lift(at: 12) > 0 && held.lift(at: 12) < 1.3, true, "a sustained syllable has a small crest")
    expectEqual(held.lift(at: 13) > held.lift(at: 13.2) && held.lift(at: 13.2) > 0, true, "soft return after the note")
    expectEqual(held.lift(at: 13.5), 0, "lands after the tail")
    expectEqual(cues[3].end, nil, "keeps the last onset open when its duration is unknown")
    expectEqual(cues[3].progress(at: 16), 1, "a final onset lights immediately")
    expectEqual(LyricWave(cue: cues[3], next: 20, release: 20).lift(at: 18), 0, "an open onset has no invented wave")
    expectEqual(timeline.rows[1].cues, [], "line-only text has no character animation")
    expectEqual(timeline.focus(at: 20).active, 1, "line focus switches on the boundary")
}

func testLyricTimingFallbacksAndGrouping() {
    let entry = LyricsDisplayText.parseSyncedLyrics("""
        [offset:500]
        [00:10.50]<00:10.50>Go <00:11.50>🌊<00:11.90>
        [00:20.50]Line only
        [00:34.50]prefix<00:34.70>word
        [00:41.50]<00:42.00>晚<00:41.80>早
        """)
    let timeline = LyricTimeline(entry: entry)
    let cues = timeline.rows[0].cues
    expectEqual(cues.map(\.start), [10, 11], "offset applies to shared starts")
    expectEqual(cues.map(\.range), [0..<3, 3..<5], "a word and a composed glyph retain their UTF-16 ranges")
    expectEqual(cues.last?.end, 11.4, "keeps the end marker")
    expectEqual(timeline.rows[2].text, "prefixword", "keeps untimed text")
    expectEqual(timeline.rows.dropFirst().allSatisfy { $0.cues.isEmpty }, true, "falls back per row on missing or reversed timing")
    expectEqual(timeline.gaps[2], nil, "a long interval between line starts does not establish a rest")
    expectEqual(timeline.focus(at: 30).active, 1, "line-only text retains focus until the following line")
    let partial = LyricTimeline.Row(line: .init(time: 1, text: "文字"), timings: [.init(start: 1)], next: 10)
    expectEqual(partial.cues, [], "length mismatch falls back to the whole row")
    let invalid = LyricTimeline.Row(line: .init(time: 1, text: "字"), timings: [.init(start: 1, end: .nan)], next: 10)
    expectEqual(invalid.cues, [], "nonfinite intervals have no wave")
    let lx = LyricsDisplayText.lxMusicTimeline("[00:06.00]<100,400>同词<900,700>分", offset: 0)!
    expectEqual(LyricTimeline(entry: lx).rows[0].cues.map(\.start), [6.1, 6.9], "LX words share one interval")
}

func testLyricsGapBoundariesAndDots() {
    let entry = LyricsDisplayText.parseSyncedLyrics("""
        [00:04.00]<00:04.00>星<00:04.40><00:05.00>光<00:06.00>
        [00:12.00]Next
        [00:23.00]Last
        """)
    let timeline = LyricTimeline(entry: entry)
    expectEqual(timeline.focus(at: 0).target, .gap(0), "centers the intro")
    expectEqual(timeline.focus(at: 3.999).active, nil, "the first lyric stays dim before its onset")
    expectEqual(timeline.focus(at: 4).active, 0, "lights the first lyric at the exact onset")
    expectEqual(timeline.rows[0].cues.map { $0.progress(at: 4.8) }, [1, 0], "holds the highlight between notes")
    let first = LyricWave(cue: timeline.rows[0].cues[0], next: 5, release: 6)
    expectEqual(first.lift(at: 4.9) > 0 && first.lift(at: 6.5) == 0, true, "the trail settles in the interlude")
    expectEqual(timeline.nextBoundary(after: 5), 6, "schedules the explicit end")
    expectEqual(timeline.focus(at: 6).target, .gap(1), "rests begin at the supplied end")
    expectEqual(timeline.focus(at: 10).active, nil, "keeps the next text dim during a rest")
    expectEqual(timeline.nextBoundary(after: 10), 12, "schedules the next onset")
    let gap = timeline.gaps[1]!
    expectEqual(gap.start, 6, "interlude start")
    expectEqual(gap.end, 12, "interlude end")
    let levels = (0..<3).map { gap.brightness(dot: $0, at: 9) }
    expectEqual(levels[0] > levels[1] && levels[1] > levels[2], true, "the three dots light in order")
    expectEqual(timeline.focus(at: 12).active, 1, "resumes exactly on the next line")
    expectEqual(timeline.focus(at: 3).target, .gap(0), "a backward seek restores the intro")
    expectEqual(LyricTimeline.Gap(start: 0, end: 1.99), nil, "short pauses have no dots")
    expectEqual(LyricTimeline.Gap(start: 0, end: 2.07, isIntro: true) != nil, true, "preserve short intros")
    let breathing = LyricTimeline(entry: .init(rows: [
        (.init(time: 28.771, text: "前", end: 32.076), [.init(start: 28.771, end: 32.076)]),
        (.init(time: 34.148, text: "后", end: 39.1), [.init(start: 34.148, end: 39.1)])
    ]))
    expectEqual(breathing.targets, [.gap(0), .line(0), .line(1)], "a 2.072 s breath uses one continuous scroll")
    expectEqual(breathing.rows[1].cues[0].progress(at: 34.147), 0, "the new word waits through the breath")
    let passage = LyricPanelLayout(timeline: breathing, width: 200)
    let approach = passage.frame(at: 33.3)
    expectEqual(approach.from == 1 && approach.to == 2 && approach.center > passage.items[1].center,
                true, "the next visual lyric is entering during the breath")
    expectEqual(timeline.nextBoundary(after: 23), nil, "last line has no invented deadline")

    let blank = LyricTimeline(entry: LyricsDisplayText.parseSyncedLyrics("[00:00.00]One\n[00:02.00]\n[00:06.00]Two"))
    expectEqual(blank.gaps[1]?.start, 2, "an explicit empty LRC line marks a rest")
    let shortRest = LyricTimeline(entry: LyricsDisplayText.parseSyncedLyrics("[00:00.00]One\n[00:02.00]\n[00:02.30]Two"))
    expectEqual(shortRest.focus(at: 2.15).active, 0, "a brief breath holds the completed line")
    expectEqual(shortRest.nextBoundary(after: 1), 2.3, "one transition for tightly spaced lines")
}

func testLyricPanelMotionUsesPlaybackPosition() {
    let entry = LyricsDisplayText.parseSyncedLyrics("""
        [00:00.00]前句
        [00:03.00]<00:03.00>一起<00:03.50>听风<00:04.00>吹过这片原野<00:05.75>
        [00:06.00]下一句
        [00:06.25]短句
        [00:06.40]尾声
        """)
    let timeline = LyricTimeline(entry: entry)
    let panel = LyricPanelLayout(timeline: timeline, width: 96)
    let first = panel.items[0], wrapped = panel.items[1]
    expectEqual(wrapped.height > first.height, true, "layout measures wrapped lines before playback")
    expectEqual(wrapped.center - first.center, (wrapped.height + first.height) / 2 + 14, "constant spacing")
    let transition = panel.frame(at: 3)
    expectEqual(transition.center > first.center && transition.center < wrapped.center, true,
                "scroll is underway at the timestamp")
    expectEqual(panel.frame(at: 2.999).focus.active, 0, "the previous cue owns the last instant")
    expectEqual(transition.focus.active, 1, "new cue owns its actual onset")
    expectEqual(timeline.rows[1].cues[0].progress(at: 2.999), 0, "anticipatory motion keeps words unsung")
    expectEqual(panel.frame(at: 3.60).center, wrapped.center, "new row settles in the center")
    expectEqual(panel.frame(at: 3, reduceMotion: true).center, wrapped.center, "reduce motion skips travel")
    expectEqual(panel.frame(at: 2.999, reduceMotion: true).center, first.center, "reduce motion keeps exact timing")
    let strength = panel.emphasis(of: wrapped, frame: transition, time: 3)
    expectEqual(strength > 0 && strength < 1, true, "focus blends at the boundary")
    expectEqual(panel.emphasis(of: first, frame: transition, time: 3) + strength, 1, "complementary emphasis")

    var previousY: CGFloat = 0
    for step in 0...7000 {
        let time = Double(step) / 1000
        let frame = panel.frame(at: time)
        let visible = panel.visibleItems(center: frame.center, height: 100)
        precondition(visible.contains { $0.target == frame.focus.target })
        precondition(frame.center >= previousY && (step == 0 || frame.center - previousY < 1))
        previousY = frame.center
    }

    let stamp = Date(timeIntervalSince1970: 100)
    for rate in [0.5, 1, 1.5, 2] {
        let clock = PlaybackClock(position: 1, timestamp: stamp, duration: 10, rate: rate)
        let time = clock.position(at: stamp.addingTimeInterval(2 / rate))
        expectEqual(abs(panel.frame(at: time).center - transition.center) < 0.001, true, "rate moves the same path")
        let preview = clock.previewing(6.28)
        expectEqual(preview.rate, 0, "a drag holds its exact destination")
        expectEqual(panel.frame(at: preview.position(at: stamp.addingTimeInterval(30))).focus.active, 3, "forward drag")
        expectEqual(panel.frame(at: clock.previewing(3).position(at: stamp)).center, transition.center, "backward drag")
        expectEqual(clock.previewing(nil), clock, "the live sample resumes after dragging")
    }
    let paused = PlaybackClock(position: 3.0625, timestamp: stamp, duration: 10, rate: 0)
    let frozen = paused.position(at: stamp.addingTimeInterval(60))
    expectEqual(panel.frame(at: frozen).center, panel.frame(at: 3.0625).center, "pause freezes the transition")
    let wave = LyricWave(cue: timeline.rows[1].cues[0], next: 3.5, release: 5.75)
    expectEqual(wave.lift(at: frozen), wave.lift(at: 3.0625), "pause freezes the timed wave")
    expectEqual(wave.lift(at: 3.001) < 0.0001 && wave.lift(at: 3.499) > 1, true, "gradual rise across the word")
    let short = LyricTimeline.Cue(range: 0..<1, start: 0, end: 0.04)
    let tiny = LyricWave(cue: short, next: 0.04, release: 0.04)
    expectEqual(tiny.lift(at: 0.02) < 0.2, true, "a short syllable has a smaller excursion")
}

// Real adjacent paragraph boundaries, with short stand-in text.
func testLyricFlowAcrossBreath() {
    let entry = DesktopLyricsCache.Entry(rows: [
        (.init(time: 134.298, text: "前", end: 142.470), [.init(start: 140.102, end: 142.470)]),
        (.init(time: 143.180, text: "新句", end: 147.734), [.init(start: 143.180, end: 143.658), .init(start: 143.658, end: 147.734)]),
        (.init(time: 148.010, text: "下", end: 152.336), [.init(start: 148.010, end: 152.336)])
    ])
    let panel = LyricPanelLayout(timeline: LyricTimeline(entry: entry), width: 200)
    let items = Array(panel.items.suffix(3))
    let start = panel.frame(at: 142)
    let mid = panel.frame(at: 142.30)
    let shifts = items.map { panel.offset(of: $0, frame: start) - panel.offset(of: $0, frame: mid) }
    expectEqual(shifts[0] > shifts[1] && shifts[1] > shifts[2] && shifts[2] > 0, true,
                "the outgoing, entering and neighboring rows follow one another")
    let incoming = panel.timeline.rows[1].cues[0]
    expectEqual(incoming.progress(at: 143.179), 0, "motion keeps the first word dim until its timestamp")
    expectEqual(panel.frame(at: 143.18).focus.active, 1, "the next line owns the real onset")
    expectEqual(panel.frame(at: 142.99).center, items[1].center, "focus settles during a supplied breath")
    var previous = items.map { panel.offset(of: $0, frame: start) }
    for i in 0...6500 {
        let t = 142 + Double(i) / 1000
        let sample = panel.frame(at: t)
        let offsets = items.map { panel.offset(of: $0, frame: sample) }
        for index in items.indices {
            precondition(offsets[index] <= previous[index] + 1e-8 && previous[index] - offsets[index] < 0.3)
            if index > 0 { precondition(offsets[index] - offsets[index - 1] >= items[index].height) }
        }
        previous = offsets
    }
    expectEqual(panel.frame(at: 142.30).center, mid.center, "backward seek repeats the same motion")
}

func testLyricPanelGapsAndLineTiming() {
    let entry = LyricsDisplayText.parseSyncedLyrics("""
        [00:05.00]开始
        [00:08.00]
        [00:12.00]继续
        [00:14.00]最后
        [00:16.00]
        """)
    let panel = LyricPanelLayout(timeline: LyricTimeline(entry: entry), width: 200)
    for time in [4.99, 11.99] {
        let frame = panel.frame(at: time)
        expectEqual(frame.focus.active, nil, "gap retains focus until the next line")
        expectEqual(panel.emphasis(of: panel.items[frame.to], frame: frame, time: time), 0,
                    "upcoming text stays blurred during the gap")
    }
    expectEqual(panel.timeline.rows.allSatisfy { $0.cues.isEmpty }, true, "line timing creates no word cues")
    expectEqual(panel.frame(at: 12.5).center, panel.frame(at: 13.5).center, "line-only lyrics rest between transitions")
    let final = panel.frame(at: 16.5)
    expectEqual(final.focus.active, nil, "explicit last end clears focus")
    expectEqual(panel.emphasis(of: panel.items.last!, frame: final, time: 16.5), 0, "last line finishes fading")
}

private func lyricPixels(_ layout: LyricLineLayout, width: Int, at time: Double, reduceMotion: Bool) -> [UInt8] {
    let height = Int(ceil(layout.height)) * 2
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    pixels.withUnsafeMutableBytes { data in
        let context = CGContext(data: data.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 2, y: -2)
        layout.draw(in: context, at: time, highlight: .white, reduceMotion: reduceMotion)
    }
    return pixels
}

func testLyricMotionGlidesAcrossSharedSpan() {
    func movingColumns(_ layout: LyricLineLayout, at time: Double) -> Set<Int> {
        let moving = lyricPixels(layout, width: 240, at: time, reduceMotion: false)
        let still = lyricPixels(layout, width: 240, at: time, reduceMotion: true)
        return Set(moving.indices.lazy.filter { moving[$0] != still[$0] }.map { ($0 / 4) % 240 })
    }
    let line = DesktopLyricsCache.Entry.Line(time: 1, text: "星星星星", end: 2)
    let shared = LyricTimeline.Row(line: line, timings: Array(repeating: .init(start: 1, end: 2), count: 4), next: 3)
    let layout = LyricLineLayout(row: shared, width: 120)
    expectEqual(shared.cues.count, 1, "a shared span retains one source interval")
    var previous = -1
    for time in [1.125, 1.375, 1.625, 1.875] {
        let columns = movingColumns(layout, at: time)
        expectEqual(columns.isEmpty, false, "a local wave follows the highlight at \(time)")
        if previous < 0 {
            expectEqual(columns.max()! - columns.min()! < 40, true, "only the leading glyph moves at first")
        } else {
            expectEqual(columns.min()! < previous, true, "the preceding glyph settles gradually")
        }
        expectEqual(columns.max()! > previous, true, "the crest advances in reading order")
        previous = columns.max()!
    }
    let overlap = LyricTimeline.Row(line: line, timings: (0..<4).map { .init(start: 1 + 0.2 * Double($0), end: 2) }, next: 1.8)
    let overlapped = LyricLineLayout(row: overlap, width: 120)
    expectEqual(overlap.cues.filter { (0..<1).contains($0.progress(at: 1.7)) }.count, 4, "independent fills can overlap")
    expectEqual(movingColumns(overlapped, at: 1.1).max()! < 100, true, "later onsets wait even with overlapping ends")
    expectEqual(movingColumns(overlapped, at: 1.7).max()! > 144, true, "the wave reaches the fourth onset")
    expectEqual(movingColumns(overlapped, at: 2.25).isEmpty, true, "the trailing motion finishes after the line change")
    expectEqual(movingColumns(layout, at: 2.5).isEmpty, true, "a shared span settles after its tail")
    let breath = LyricTimeline.Row(line: .init(time: 144.407, text: "星光", end: 146.346),
                                   timings: [.init(start: 144.407, end: 144.895),
                                             .init(start: 145.428, end: 146.346)], next: 147.734)
    let phrase = LyricLineLayout(row: breath, width: 120)
    let trail = movingColumns(phrase, at: 145.420)
    expectEqual(!trail.isEmpty && trail.max()! < 122, true, "a 533 ms breath retains the sung glyph's height")
    expectEqual(breath.cues[1].progress(at: 145.420), 0, "the next word still waits for its own timestamp")
    expectEqual(movingColumns(phrase, at: 146.8).isEmpty, true, "the phrase returns to baseline after the last note")
    let centers = (0...60).map { step -> Double in
        let pixels = lyricPixels(layout, width: 240, at: 1 + Double(step) / 60, reduceMotion: false)
        var sum = 0.0, mass = 0.0
        for p in stride(from: 3, to: pixels.count, by: 4) where (p / 4) % 240 < 90 {
            let alpha = Double(pixels[p])
            sum += alpha * Double(p / 960)
            mass += alpha
        }
        return sum / mass
    }
    expectEqual(Set(centers.map { Int($0 * 50) }).count > 12, true, "subpixel motion has many distinct heights")
    expectEqual(zip(centers, centers.dropFirst()).allSatisfy { abs($1 - $0) < 0.42 }, true, "gentle per-frame displacement at 2x")
    let wrapped = LyricLineLayout(row: shared, width: 48)
    let normal = lyricPixels(wrapped, width: 96, at: 1.125, reduceMotion: false)
    let still = lyricPixels(wrapped, width: 96, at: 1.125, reduceMotion: true)
    expectEqual(normal != still && normal.suffix(normal.count / 2) == still.suffix(still.count / 2),
                true, "a wrapped shared span lifts on the first visual line first")
}

func testWrappedLyricPixelsFollowTheSungRow() {
    let sample = (0..<8).map { "<\($0 * 500),400>星" }.joined()
    let entry = LyricsDisplayText.lxMusicTimeline("[00:00.00]" + sample, offset: 0)!
    let layout = LyricLineLayout(row: LyricTimeline(entry: entry).rows[0], width: 76)
    func render(at time: Double, reduceMotion: Bool = false) -> [UInt8] {
        lyricPixels(layout, width: 152, at: time, reduceMotion: reduceMotion)
    }

    let before = render(at: 0)
    let middle = render(at: 1.95, reduceMotion: true)
    let done = render(at: 4.5)
    let split = before.count / 2
    expectEqual(before.prefix(split) != middle.prefix(split), true, "the first visual row lights first")
    expectEqual(before.suffix(split) == middle.suffix(split), true, "the second row waits for its own timestamps")
    expectEqual(middle.prefix(split) == done.prefix(split), true, "completed glyphs stay lit")
    expectEqual(middle.suffix(split) != done.suffix(split), true, "the last glyphs light on the second row")
    expectEqual(render(at: 0.2) != render(at: 0.2, reduceMotion: true), true, "motion lifts the active glyph")
    expectEqual(render(at: 0.45) != render(at: 0.45, reduceMotion: true), true, "the crest carries into the following syllable")
    expectEqual(render(at: 0.45, reduceMotion: true) == render(at: 0.49, reduceMotion: true), true, "fill stays put between notes")
    expectEqual(render(at: 0) == before, true, "seeking back reproduces the same pixels")
}

func testPlaybackClockKeepsLyricPositionAcrossUpdates() throws {
    func apply(_ json: String, to previous: PlaybackState, at seconds: Double) throws -> PlaybackState {
        let update = try JSONDecoder().decode(NowPlayingUpdate.self, from: Data(json.utf8))
        return update.applying(to: previous, now: Date(timeIntervalSince1970: seconds))
    }
    let first = try apply(#"{"payload":{"title":"A","elapsedTimeMicros":5200000,"durationMicros":90750000,"timestampEpochMicros":100250000,"playing":true}}"#,
                          to: .idle(bundleIdentifier: ""), at: 101)
    expectEqual(first.duration, 90.75, "reads source duration in microseconds")
    expectEqual(first.clock.position(at: Date(timeIntervalSince1970: 101)), 5.95, "uses the original subsecond timestamp")
    let legacy = try apply(#"{"payload":{"elapsedTime":5.2,"timestamp":"1970-01-01T00:01:40.250Z","playing":true}}"#,
                           to: .idle(bundleIdentifier: ""), at: 101)
    expectEqual(legacy.lastUpdated, first.lastUpdated, "legacy fractional ISO timestamps keep their original precision")
    let fast = try apply(#"{"diff":true,"payload":{"playbackRate":2}}"#, to: first, at: 101)
    let paused = try apply(#"{"diff":true,"payload":{"playing":false}}"#, to: fast, at: 102)
    expectEqual(paused.clock.position(at: Date(timeIntervalSince1970: 111)), 7.95, "freezes at the new rate's pause position")
    let seek = try apply(#"{"diff":true,"payload":{"elapsedTime":3}}"#, to: paused, at: 112)
    let resumed = try apply(#"{"diff":true,"payload":{"playing":true}}"#, to: seek, at: 120)
    expectEqual(resumed.clock.position(at: Date(timeIntervalSince1970: 121)), 5, "resumes from the seek position")
    expectEqual(resumed.clock.position(at: Date(timeIntervalSince1970: 200)), 90.75, "caps at the track end")
    let next = try apply(#"{"diff":true,"payload":{"title":"B"}}"#, to: resumed, at: 122)
    expectEqual(next.currentTime, 0, "a new song starts on its own clock")
    let unknown = PlaybackClock(position: 5, timestamp: .distantPast, duration: 0, rate: 1)
    expectEqual(unknown.position(at: .now), 5, "an unanchored sample stays at its reported position")
}

func testLyricsDisplayTextParsesEnhancedLRCCharacterTimestamps() {
    let parsed = LyricsDisplayText.parseSyncedLyrics(
        "[00:10.00]<00:10.00>你<00:10.50>好<00:11.20>世<00:11.70>界"
    )

    expectEqual(parsed.lines.map(\.text), ["你好世界"], "removes enhanced LRC inline timestamps from display text")
    expectEqual(parsed.characterTimings.map { $0.map(\.start) }, [[10.0, 10.5, 11.2, 11.7]], "keeps one timestamp per displayed character")
}

func testLyricsDisplayTextParsesQRCCharacterTimestamps() {
    let parsed = DesktopPlayerLyrics.wordTimeline("[10000,3000](0,500)你(500,700)好(1200,600)世(1800,700)界", format: .proxy)!

    expectEqual(parsed.characterTimings[0].map(\.end), [10.5, 11.2, 11.8, 12.5], "retains QRC end times")
    expectEqual(parsed.lines.map(\.text), ["你好世界"], "removes QRC inline timestamps from display text")
    expectEqual(parsed.characterTimings.map { $0.map(\.start) }, [[10.0, 10.5, 11.2, 11.8]], "converts QRC word offsets into absolute character timestamps")
}

func testAppleMusicAccessibilityLyricsValidatesCompleteTiming() {
    typealias Row = AppleMusicAccessibilityLyrics.Row
    let plain = Row(text: "First line", timeLabels: [])
    let first = Row(text: "First line", timeLabels: ["00:12.50"])
    let second = Row(text: "[00:15.25]Second line", timeLabels: [])
    let timed = AppleMusicAccessibilityLyrics(rows: [first, second], duration: 90)
    expectEqual(timed?.text, "First line\nSecond line", "keeps the Apple Music line text")
    expectEqual(timed?.syncedLines.map(\.time), [12.5, 15.25], "reads explicit line timestamps")
    expectEqual(AppleMusicAccessibilityLyrics(rows: [plain, second], duration: 90)?.syncedLines.count, 0, "leaves partial timing to a fallback")
    expectEqual(AppleMusicAccessibilityLyrics(rows: [second, first], duration: 90)?.syncedLines.count, 0, "rejects reversed timing")
    expectEqual(AppleMusicAccessibilityLyrics(rows: [first, second], duration: 13)?.syncedLines.count, 0, "rejects timing beyond the current track")
}

func testAppleMusicCachedLyricsParsesAppleTimestampFormats() {
    let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
        <p begin="17.948" end="23.010"><span>First</span> line</p>
        <p begin="1:01.165" end="1:05.000">Second line</p>
        </div></body></tt>
        """
    let lines = AppleMusicCachedLyrics.parseTTML(ttml, duration: 90)?.syncedLines ?? []
    expectEqual(lines.map(\.time), [17.948, 61.165], "reads decimal and clock timestamps in the same TTML")
    expectEqual(lines.map(\.text), ["First line", "Second line"], "joins lyric spans into line text")
    expectEqual(LyricsDisplayText.currentSyncedIndex(from: lines, elapsed: 61.164), 0, "holds the preceding line")
    expectEqual(LyricsDisplayText.currentSyncedIndex(from: lines, elapsed: 61.165), 1, "switches on the TTML line time")
    expectEqual(AppleMusicCachedLyrics.parseTTML(ttml, duration: 60)?.lines.count, nil, "rejects timestamps beyond the track")
}

func testAppleMusicCacheSelectsTimedResource() throws {
    let lineLRC = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
        <p begin="44.26">First</p><p begin="47.99">AB</p></div></body></tt>
        """
    let enhanced = lineLRC.replacingOccurrences(of: ">AB</p>", with:
        "><span begin=\"47.99\" end=\"48.2\">A</span><span begin=\"48.5\" end=\"49.3\">B</span></p>")
    let attributes: [String: Any] = ["name": "A", "artistName": "Singer", "albumName": "Album", "durationInMillis": 326325]
    let resource = ["attributes": ["ttmlLocalizations": lineLRC, "ttml": enhanced]]
    let song: [String: Any] = ["attributes": attributes, "relationships": ["syllable-lyrics": ["data": [resource]]]]
    let payload = try JSONSerialization.data(withJSONObject: ["data": [song]])
    let target = AppleMusicCachedLyrics.Track(title: "A", artist: "Singer", album: "Album", duration: 326.325)
    let cached = AppleMusicCachedLyrics.timeline(in: payload, matching: target)!
    let timeline = LyricTimeline(entry: cached)
    expectEqual(timeline.rows.last?.cues.map(\.start), [47.99, 48.5], "prefers timed spans from the matching cache resource")
    expectEqual(timeline.rows.last?.cues.map { $0.progress(at: 48.3) }, [1, 0], "the next syllable stays dim during a pause")
    let other = AppleMusicCachedLyrics.Track(title: "A", artist: "Singer", album: "Live", duration: 326.325)
    expectEqual(AppleMusicCachedLyrics.timeline(in: payload, matching: other)?.quality, nil, "keeps other recordings separate")

    let grouped = lineLRC.replacingOccurrences(of: ">AB</p>", with:
        "><span begin=\"47.99\" end=\"49.3\">AB</span></p>")
    let complete = grouped.replacingOccurrences(of: ">First</p>", with:
        "><span begin=\"44.26\" end=\"45\">First</span></p>")
    for (first, second, expected) in [(grouped, enhanced, enhanced), (enhanced, complete, complete)] {
        let resource = ["attributes": ["ttmlLocalizations": first, "ttml": second]]
        let song: [String: Any] = ["attributes": attributes, "relationships": ["syllable-lyrics": ["data": [resource]]]]
        let data = try JSONSerialization.data(withJSONObject: ["data": [song]])
        let selected = AppleMusicCachedLyrics.timeline(in: data, matching: target)
        expectEqual(selected?.characterTimings, AppleMusicCachedLyrics.parseTTML(expected, duration: 326.325)?.characterTimings,
                    "prefers coverage, then finer timing within the same recording")
    }
}

func testAppleMusicCacheAccessIssues() async {
    let issue = await AppleMusicCachedLyrics.accessIssue(for: Data("invalid".utf8))
    expectEqual(issue, .unresolved, "reports an unreadable bookmark")
    let other = AppleMusicCachedLyrics.directory.deletingLastPathComponent()
    expectEqual(try? AppleMusicCachedLyrics.makeBookmark(for: other), nil, "rejects parent directory access")
}

func testAppleMusicCachedLyricsFollowsTimedSpans() {
    let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
        <p begin="10.0" end="14.0"> <span begin="10.0" end="10.5">你</span><span begin="12.0" end="13.0"><span>好</span>啊</span> </p>
        <p begin="20.0" end="21.0">下一句</p>
        </div></body></tt>
        """
    let timeline = AppleMusicCachedLyrics.parseTTML(ttml, duration: 30)
    expectEqual(timeline?.lines.map(\.text), ["你好啊", "下一句"], "preserves the text of timed spans")
    expectEqual(timeline?.characterTimings.first?.map(\.start), [10, 12, 12], "keeps shared span starts")
    expectEqual(timeline?.characterTimings.first?.map(\.end), [10.5, 13, 13], "keeps shared span ends")
    expectEqual(timeline?.characterTimings.last, [], "preserves line-only timing")

    let track = LyricTimeline(entry: timeline!)
    let cues = track.rows[0].cues
    expectEqual(cues.map(\.range), [0..<1, 1..<3], "nested span retains one source interval")
    for (elapsed, expected) in [(10.25, [0.5, 0]), (11, [1, 0]), (12.5, [1, 0.5]), (13.1, [1, 1]), (11, [1, 0])] {
        expectEqual(cues.map { $0.progress(at: elapsed) }, expected, "follows the playback position at \(elapsed) seconds")
    }
    expectEqual(track.gaps[1]?.start, 14, "the paragraph end defines the interlude")
    expectEqual(track.focus(at: 21).active, nil, "releases the final line at its supplied end")

    let mixed = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
        <p begin="2s" end="5s"><span begin="2000ms">A</span> <span begin="3s" end="5s">word</span>!</p>
        <p begin="6s"><span begin="6s" end="6.5s">one</span> untimed</p>
        </div></body></tt>
        """
    let rows = LyricTimeline(entry: AppleMusicCachedLyrics.parseTTML(mixed, duration: 12)!).rows
    expectEqual(rows[0].cues.map(\.start), [2, 3], "preserves TTML start-only spans and punctuation")
    expectEqual(rows[0].cues.map(\.end), [3, 5], "uses the next start and supplied end")
    expectEqual(rows[1].cues.isEmpty, true, "incomplete sung text falls back to line timing")
}

func testLyricsDisplayTextChecksFallbackRecordingTiming() {
    let official: [LyricsDisplayText.SyncedLine] = [(10, "第一句。"), (14, "第二句"), (22, "第三句")]
    let sameRecording: [LyricsDisplayText.SyncedLine] = [(10.2, "第一句"), (14.1, "第二句"), (22.5, "第 三 句")]
    let differentRecording = sameRecording.map { (time: $0.time + 2, text: $0.text) }

    expectEqual(LyricsDisplayText.matchesPlaybackTimeline(sameRecording, reference: official), true, "accepts matching text and timing")
    expectEqual(LyricsDisplayText.matchesPlaybackTimeline(differentRecording, reference: official), false, "rejects shifted recordings")
    expectEqual(LyricsDisplayText.matchesPlaybackTimeline(Array(sameRecording.prefix(1)), reference: official), false, "requires more than one common line")
}

func testLyricsDisplayTextRejectsSameTitleWithDifferentWords() {
    let official = "镜子里的微笑\n灯下看见你的名字\n还记得那年冬天\nLinda, Linda"
    let differentVersion: [LyricsDisplayText.SyncedLine] = [
        (12, "明月照街头"), (16, "风吹过窗边"), (20, "再会我的朋友"), (24, "LINDA LINDA")
    ]
    let sameVersion: [LyricsDisplayText.SyncedLine] = [
        (12, "鏡子裡的微笑"), (16, "燈下看見妳的名字"), (20, "還記得那年冬天"), (24, "LINDA LINDA")
    ]

    expectEqual(LyricsDisplayText.matchesLyricText(differentVersion, reference: official), false, "rejects a shared title and different verses")
    expectEqual(LyricsDisplayText.matchesLyricText(sameVersion, reference: official), true, "matches punctuation and traditional Chinese variants")
}

func testLyricsDisplayTextProvidesUnavailableFallback() {
    expectEqual(
        LyricsDisplayText.displayFallback(isFetching: false),
        "无歌词",
        "uses localized no-lyrics placeholder when lookup finishes without text"
    )
    expectEqual(
        LyricsDisplayText.displayFallback(isFetching: true),
        "Loading lyrics...",
        "keeps loading state visible during lookup"
    )
}

func testSystemPlaybackUpdatesKeepPlayerMetadataSeparate() throws {
    let netease = try JSONDecoder().decode(NowPlayingUpdate.self, from: Data("""
        {"payload":{"bundleIdentifier":"com.netease.163music","title":"晚风测试曲","artist":"示例歌手",
        "playing":true,"duration":169,"elapsedTime":12,"artworkData":"Y292ZXI="},"diff":false}
        """.utf8)).applying(to: .idle(bundleIdentifier: ""))
    let position = try JSONDecoder().decode(NowPlayingUpdate.self, from: Data("""
        {"payload":{"elapsedTime":25},"diff":true}
        """.utf8)).applying(to: netease)

    expectEqual(netease.isFrom(MediaControllerType.neteaseMusic.systemPlayerBundleIdentifier), true, "matches the NetEase source")
    expectEqual(netease.usesAdapterTransport, true, "routes NetEase controls through the adapter")
    expectEqual(position.title, "晚风测试曲", "keeps the Chinese title on a progress update")
    expectEqual(position.artwork, Data("cover".utf8), "keeps artwork on a progress update")
    expectEqual(position.currentTime, 25, "applies the new progress")

    let qq = try JSONDecoder().decode(NowPlayingUpdate.self, from: Data("""
        {"payload":{"bundleIdentifier":"com.tencent.QQMusicMac","title":"Test Track","playing":true},"diff":true}
        """.utf8)).applying(to: position)

    expectEqual(qq.isFrom(MediaControllerType.qqMusic.systemPlayerBundleIdentifier), true, "matches the QQ Music source")
    expectEqual(qq.usesAdapterTransport, true, "routes QQ Music controls through the adapter")
    expectEqual(qq.isFrom(MediaControllerType.neteaseMusic.systemPlayerBundleIdentifier), false, "matches only the active player")
    expectEqual(qq.title, "Test Track", "applies the new player's song")
    expectEqual(qq.artist, "", "starts the new player with empty artist metadata")
    expectEqual(qq.currentTime, 0, "starts the new player at its own progress")
    expectEqual(qq.artwork, nil, "clears the prior player's artwork")
}

func testQRCUsesProviderWordTimestampsOnThePlaybackTimeline() {
    let parsed = DesktopPlayerLyrics.wordTimeline("[6051,3062](6051,100)星(6151,200)光", format: .proxy)!
    expectEqual(parsed.lines.map(\.text), ["星光"], "reads the provider's lyric text")
    expectEqual(parsed.characterTimings.map { $0.map(\.start) }, [[6.051, 6.151]], "uses absolute provider timestamps")
}

func testDesktopLyricCatalogMatchesThePlayingRecording() throws {
    let payload = Data("""
        {"data":{"items":[
          {"mid":"alternate","name":"夜色 (现场版)","singer":["歌手"],"album":"现场","duration":"200"},
          {"mid":"short","name":"夜色","singer":["歌手"],"album":"夜色","duration":"45"},
          {"mid":"studio","name":"夜色","singer":["歌手Artist"],"album":"夜色","duration":"200"}
        ]}}
        """.utf8)
    let response = try JSONSerialization.jsonObject(with: payload) as? [String: Any] ?? [:]
    let recording = PlayerLyricsCatalog.Recording(title: "夜色", artist: "歌手", album: "夜色", duration: 200)
    expectEqual(PlayerLyricsCatalog.qqProxySongs(from: response, for: recording).map(\.id), ["studio"],
                "matches the nested search result with the correct recording length")

    let duet = PlayerLyricsCatalog.Recording(title: "合唱", artist: "歌手甲/歌手乙", album: "合唱", duration: 150)
    expectEqual(duet.matches(title: "合唱", artists: ["歌手乙", "歌手甲"], album: "合唱", duration: 150), true,
                "recognizes both credits regardless of ordering")
    expectEqual(duet.matches(title: "合唱", artists: ["歌手甲"], album: "合唱", duration: 150), false,
                "requires every credited artist")
}

func testDesktopLyricsCachePersistsRecordingVersions() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let writer = DesktopLyricsCache(directory: directory)
    let reader = DesktopLyricsCache(directory: directory)
    let studio = DesktopLyricsCache.Key(bundleIdentifier: "com.netease.163music", title: "夜色",
                                       artist: "歌手", album: "专辑", duration: 200.1)!
    let sameRecording = DesktopLyricsCache.Key(bundleIdentifier: "com.netease.163music", title: "夜色",
                                               artist: "歌手", album: " 专辑 ", duration: 200)!
    let differentVersion = DesktopLyricsCache.Key(bundleIdentifier: "com.netease.163music", title: "夜色",
                                                   artist: "歌手", album: "专辑", duration: 201)!
    let preview = DesktopLyricsCache.Key(bundleIdentifier: "com.netease.163music", title: "夜色",
                                        artist: "歌手", album: "专辑", duration: 30)!
    let plain = DesktopLyricsCache.Entry(text: "星光", lines: [], characterTimings: [])
    let timed = DesktopLyricsCache.Entry(text: "星光", lines: [.init(time: 6, text: "星光")],
                                        characterTimings: [[.init(start: 6, end: 6.3), .init(start: 6.3)]])

    await writer.store(timed, for: studio)
    await writer.store(plain, for: studio)
    await writer.store(plain, for: preview)
    let restored = await reader.load(for: sameRecording)
    expectEqual(restored?.lines.first?.time, 6, "restores line timing from disk")
    expectEqual(restored?.characterTimings, timed.characterTimings, "retains the richer lyric timestamps")
    let missingVersion = await reader.load(for: differentVersion)
    expectEqual(missingVersion?.text, nil, "keeps distinct recording durations separate")
    let restoredPreview = await reader.load(for: preview)
    expectEqual(restoredPreview?.lines.count, 0, "restores preview lyrics in plain text mode")
    expectEqual(restoredPreview?.text, plain.text, "persists plain lyrics")
}

func testNativeDesktopLyricsKeepWordStartAndEndTimes() {
    let encrypted = "ee7befb746f93831d42dcdf2e21f0d5d924943e250c9b32f6d731ce7c8a4cd011e1d0670eb609a569e12e878068bc7f76f8af13c375c0612329533e9ae0058998511241f0e86d4598a3a437092d05f3fd65bd1c7281ab3e3b550ab427b904fcc37c30ecf4069f4d9737e7f3504932264"
    let qrc = DesktopPlayerLyrics.decodedQRC(encrypted).flatMap(DesktopPlayerLyrics.qqTimeline)
    let yrc = DesktopPlayerLyrics.netEaseTimeline("[6000,2000](6000,550,0)星(6550,700,0)光")
    let expectedTiming: [[LyricsDisplayText.CharacterTiming]] = [
        [.init(start: 6, end: 6.55), .init(start: 6.55, end: 7.25)],
    ]
    expectEqual(qrc?.lines.first?.text, "星光", "decrypts and parses QQ's native postfix QRC")
    expectEqual(qrc?.characterTimings, expectedTiming, "keeps the native QRC timeline")
    expectEqual(yrc?.lines.first?.text, "星光", "parses NetEase's native prefix YRC")
    expectEqual(yrc?.characterTimings, expectedTiming, "keeps the native YRC timeline")
    expectEqual(DesktopPlayerLyrics.decodedQRC("broken"), nil, "rejects malformed QRC payloads")
}

func testDesktopLyricsMatchPreviewAndQQMetadataAliases() {
    let sample = PlayerLyricsCatalog.Recording(title: "这样爱你对不对", artist: "陈淑桦", album: "爱的进行式", duration: 35.03)
    let full = PlayerLyricsCatalog.Song(id: "211225", title: sample.title, artists: [sample.artist], album: sample.album, duration: 236.333)
    let alternate = PlayerLyricsCatalog.Song(id: "2", title: sample.title, artists: [sample.artist], album: "演唱会", duration: 236.333)
    expectEqual(sample.matchesNetEasePreview(full), true, "allows a 35-second preview to find the same album recording")
    expectEqual(sample.matchesNetEasePreview(alternate), false, "keeps preview matching specific to the album")

    let duet = PlayerLyricsCatalog.Recording(title: "Fight as ONE", artist: "陈奕迅", album: "Fight as ONE", duration: 222)
    expectEqual(duet.matchesQQLyricsMetadata(title: "Fight as One", artists: ["陈奕迅,蔡依林"], album: duet.album),
                true, "matches a QQ track when one co-artist is omitted")
    expectEqual(duet.matchesQQLyricsMetadata(title: "Fight as One", artists: ["蔡依林"], album: duet.album),
                false, "requires the artist reported by the player")
    let album = "I Knew You Were Trouble (Tribute to Taylor Swift)"
    let cover = PlayerLyricsCatalog.Recording(title: "I Knew You Were Trouble", artist: "Party Hit Kings", album: album, duration: 220)
    expectEqual(cover.matchesQQLyricsMetadata(title: album, artists: [cover.artist], album: album),
                true, "matches the QQ tribute suffix with the matching album")
    expectEqual(cover.matchesQQLyricsMetadata(title: "I Knew You Were Trouble", artists: ["Taylor Swift"], album: "Red"),
                false, "rejects the original recording for the cover")
    expectEqual(cover.matchesQQLyricsMetadata(title: "I Knew You Were Trouble (Live)", artists: [cover.artist], album: album),
                false, "preserves the identity of live recordings")
}

func testPlaybackSongIDsTrackTheCurrentRecording() throws {
    let decoder = JSONDecoder()
    let first = try decoder.decode(NowPlayingUpdate.self, from: Data(#"{"payload":{"bundleIdentifier":"com.tencent.QQMusicMac","title":"First","contentItemIdentifier":"256962630"}}"#.utf8))
    let initial = first.applying(to: .idle(bundleIdentifier: ""))
    expectEqual(initial.lyricsSongID, "256962630", "retains the player's numeric song identifier")
    let tick = try decoder.decode(NowPlayingUpdate.self, from: Data(#"{"diff":true,"payload":{"elapsedTime":4}}"#.utf8))
    expectEqual(tick.applying(to: initial).lyricsSongID, "256962630", "retains song ID during progress updates")
    let next = try decoder.decode(NowPlayingUpdate.self, from: Data(#"{"diff":true,"payload":{"title":"Next"}}"#.utf8))
    expectEqual(next.applying(to: initial).lyricsSongID, nil, "clears the previous ID on a metadata-only track transition")
    expectEqual(PlayerLyricsCatalog.Source.numericSongID("254CD19A-FD3C-4AA1-9698-92F33C20AB61"), nil,
                "skips the media session UUID")
}

@MainActor
func testScreenCapturePermissionRequestsRequireConfirmation() async {
    var confirmations = 0
    var requests = 0
    let alreadyAuthorized = await ScreenshotTool.authorizeCapture(preflight: { true }, confirmRequest: {
        confirmations += 1
        return true
    }, request: {
        requests += 1
        return true
    })
    precondition(alreadyAuthorized && confirmations == 0 && requests == 0)

    let opensSettings = await ScreenshotTool.authorizeCapture(preflight: { false }, confirmRequest: {
        confirmations += 1
        return false
    }, request: {
        requests += 1
        return true
    })
    precondition(!opensSettings && confirmations == 1 && requests == 0)

    let denied = await ScreenshotTool.authorizeCapture(preflight: { false }, confirmRequest: {
        confirmations += 1
        return true
    }, request: {
        requests += 1
        return false
    })
    precondition(!denied && confirmations == 2 && requests == 1)
}

@MainActor
func testScreenshotSelectionUsesBackingPixelsAndSavesPNG() throws {
    let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let window = CGRect(x: 8, y: 6, width: 60, height: 36)
    let display = ScreenshotDisplay(frame: CGRect(x: -100, y: 0, width: 100, height: 50),
                                    image: context.makeImage()!, windowRegions: [window], frontmostWindowRegion: window)
    expectEqual(display.suggestedRegion(at: CGPoint(x: 20, y: 20)), window, "defaults to the window at the pointer")
    expectEqual(display.suggestedRegion(at: CGPoint(x: 90, y: 20)), display.bounds, "defaults to the current display outside windows")
    expectEqual(display.pixel(at: CGPoint(x: 10.4, y: 4.6)), CGPoint(x: 20, y: 9), "samples an exact Retina pixel")
    expectEqual(display.pixel(at: CGPoint(x: 100, y: 50)), CGPoint(x: 199, y: 99), "clamps pixels at the display edge")
    expectEqual(display.pixelRect(for: CGRect(x: 10.25, y: 4.5, width: 9, height: 6)),
                CGRect(x: 20, y: 9, width: 19, height: 12), "includes every selected Retina backing pixel")
    expectEqual(display.pixelRect(for: CGRect(x: 95, y: 47, width: 20, height: 6)),
                CGRect(x: 190, y: 94, width: 10, height: 6), "clips selection to the captured display")

    let handles = ScreenshotResizeHandle.all
    expectEqual(handles.map { $0.position(in: window) }, [
        CGPoint(x: 8, y: 6), CGPoint(x: 38, y: 6), CGPoint(x: 68, y: 6), CGPoint(x: 68, y: 24),
        CGPoint(x: 68, y: 42), CGPoint(x: 38, y: 42), CGPoint(x: 8, y: 42), CGPoint(x: 8, y: 24)
    ], "puts handles at all four corners and four edge midpoints")
    expectEqual(handles[1].resize(window, by: CGVector(dx: 30, dy: 4), within: display.bounds),
                CGRect(x: 8, y: 10, width: 60, height: 32), "top handle resizes only vertically")
    expectEqual(handles[3].resize(window, by: CGVector(dx: 50, dy: 18), within: display.bounds),
                CGRect(x: 8, y: 6, width: 92, height: 36), "right handle resizes only horizontally and clips to the display")
    expectEqual(handles[6].resize(window, by: CGVector(dx: -10, dy: 4), within: display.bounds),
                CGRect(x: 0, y: 6, width: 68, height: 40), "corner handle resizes both axes")

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("screenshot-tests-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = folder.appendingPathComponent("first.png")
    let image = display.image.cropping(to: display.pixelRect(for: CGRect(x: 10, y: 5, width: 20, height: 12)))!
    let screenshot = CapturedScreenshot(image: image, size: CGSize(width: 20, height: 12))!
    try screenshot.save(to: first)
    expectEqual(try Data(contentsOf: first), screenshot.png, "saves the selected PNG bytes")
}

@MainActor
func testScreenshotAnnotationOutputAndHistory() {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let source = CGContext(data: nil, width: 160, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                           space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    source.setFillColor(NSColor.blue.cgColor)
    source.fill(CGRect(x: 0, y: 60, width: 160, height: 60))
    source.setFillColor(NSColor.green.cgColor)
    source.fill(CGRect(x: 0, y: 0, width: 160, height: 60))
    source.setFillColor(NSColor.white.cgColor)
    for x in stride(from: 20, to: 120, by: 2) {
        source.fill(CGRect(x: x, y: 0, width: 1, height: 120))
    }
    let display = ScreenshotDisplay(frame: CGRect(x: 240, y: -200, width: 80, height: 60),
                                    image: source.makeImage()!, windowRegions: [], frontmostWindowRegion: nil)
    let selection = CGRect(x: 4, y: 4, width: 62, height: 44)
    let renderer = ScreenshotAnnotationRenderer(display: display)
    var history = ScreenshotAnnotationHistory()
    var style = ScreenshotAnnotation.Style()
    style.color = .red

    func sample(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: 4)
        let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!
        rgba.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return rgba
    }

    func render() -> CGImage {
        renderer.capture(selection, annotations: history.visible)!
    }

    let unedited = render()
    expectEqual([unedited.width, unedited.height], [124, 88], "retains 2x crop resolution")
    let point = CGPoint(x: 18, y: 13)
    let pencil = ScreenshotAnnotation(tool: .pencil, style: style, points: [point, CGPoint(x: 40, y: 13)])
    history.append(pencil)
    let painted = render()
    let x = 35
    let y = 18
    expectEqual(sample(painted, x: x, y: y), [255, 0, 0, 255], "draws at the top-down screenshot coordinates")
    expectEqual(sample(painted, x: 4, y: 67), sample(unedited, x: 4, y: 67), "keeps background pixels at the crop offset")

    let eraser = ScreenshotAnnotation(tool: .eraser, style: style, points: [CGPoint(x: 22, y: 13)])
    history.append(eraser)
    expectEqual(sample(render(), x: x, y: y), sample(unedited, x: x, y: y), "erases annotation without making a hole in the image")
    history.undo()
    expectEqual(sample(render(), x: x, y: y), sample(painted, x: x, y: y), "undo restores the erased stroke")
    history.redo()
    expectEqual(sample(render(), x: x, y: y), sample(unedited, x: x, y: y), "redo reapplies the eraser")
    history.undo()

    style.usesArea = true
    let area = [CGPoint(x: 15, y: 20), CGPoint(x: 45, y: 40)]
    history.append(ScreenshotAnnotation(tool: .mosaic, style: style, points: area))
    expectEqual(history.canRedo, false, "a new edit discards the previous redo branch")
    let mosaic = render()
    let originalTexture = (40...49).map { sample(unedited, x: $0, y: 41) }
    let pixelatedTexture = (40...49).map { sample(mosaic, x: $0, y: 41) }
    expectEqual(Set(pixelatedTexture).count < Set(originalTexture).count || pixelatedTexture != originalTexture,
                true, "flattens mosaic into the selected area")
    expectEqual(sample(mosaic, x: 12, y: 40), sample(unedited, x: 12, y: 40), "mosaic leaves adjacent areas intact")
    history.undo()
    history.append(ScreenshotAnnotation(tool: .blur, style: style, points: area))
    let blurred = render()
    expectEqual(sample(blurred, x: 40, y: 41) != sample(unedited, x: 40, y: 41), true, "flattens gaussian blur")
    expectEqual(sample(blurred, x: 12, y: 40), sample(unedited, x: 12, y: 40), "blur stays inside its drawn area")
}

func testScreenshotAnnotationObjectEdits() {
    let style = ScreenshotAnnotation.Style()
    let rect = ScreenshotAnnotation(tool: .rectangle, style: style, points: [
        CGPoint(x: 30, y: 20), CGPoint(x: 70, y: 60)
    ])
    let moved = rect.offsetBy(dx: 20, dy: 10)
    let target = CGRect(x: 50, y: 30, width: 60, height: 55)
    let resized = moved.resized(to: target, using: .init(x: .maximum, y: .maximum))
    expectEqual(resized.editBounds, target, "resizes an existing object around its opposite corner")
    expectEqual(resized.hitTest(CGPoint(x: 90, y: 65)), true, "hit-tests the edited position")
    expectEqual(resized.hitTest(CGPoint(x: 32, y: 22)), false, "the old position is clear")

    var history = ScreenshotAnnotationHistory()
    history.append(rect)
    history.replace(at: 0, with: resized)
    history.remove(at: 0)
    expectEqual(history.visible.isEmpty, true, "deletes the selected object")
    history.undo()
    expectEqual(history.visible.first?.editBounds, target, "undo restores the edited object")
    history.undo()
    expectEqual(history.visible.first?.editBounds, rect.editBounds, "undo restores the original geometry")
    history.apply(.size(2), toLast: .rectangle)
    history.redo()
    expectEqual(history.visible.first?.editBounds, target, "redo restores resized geometry")
    expectEqual(history.visible.first?.style.size, 2, "redo keeps the updated style of the same object")

    let single = ScreenshotAnnotation(tool: .text, style: style, points: [.zero], text: "第一行")
    let multi = ScreenshotAnnotation(tool: .text, style: style, points: [.zero], text: "第一行\n第二行")
    expectEqual(multi.editBounds.height > single.editBounds.height, true, "each line increases the text bounds")
    let growth = multi.resized(to: CGRect(origin: .zero, size: CGSize(width: multi.editBounds.width * 2,
                                                                    height: multi.editBounds.height * 2)),
                               using: .init(x: .maximum, y: .maximum))
    expectEqual(growth.textScale, 2, "scales multiline text proportionally")
}

@main
enum SevenIslandFeatureTestRunner {
    static func main() async {
        do {
            testClipboardHistoryDeduplicatesAndFiltersSensitiveText()
            testClipboardHistoryRespectsMaximumItemLimit()
            try testProjectsLoadFirstLevelDirectories()
            try await testProjectOpenMethods()
            try testAppLauncherScansMultipleDirectories()
            testLyricsDisplayTextBuildsSingleAndMultilineLyrics()
            testLyricsDisplayTextCentersCurrentSyncedLyricInWindow()
            testLyricWaveFollowsCuesAndSeeks()
            testLyricTimingFallbacksAndGrouping()
            testLyricsGapBoundariesAndDots()
            testLyricPanelMotionUsesPlaybackPosition()
            testLyricPanelGapsAndLineTiming()
            testWrappedLyricPixelsFollowTheSungRow()
            testLyricMotionGlidesAcrossSharedSpan()
            testLyricFlowAcrossBreath()
            try testPlaybackClockKeepsLyricPositionAcrossUpdates()
            testLyricsDisplayTextParsesEnhancedLRCCharacterTimestamps()
            testLyricsDisplayTextParsesQRCCharacterTimestamps()
            testLyricsDisplayTextProvidesUnavailableFallback()
            testAppleMusicAccessibilityLyricsValidatesCompleteTiming()
            testAppleMusicCachedLyricsParsesAppleTimestampFormats()
            try testAppleMusicCacheSelectsTimedResource()
            await testAppleMusicCacheAccessIssues()
            testAppleMusicCachedLyricsFollowsTimedSpans()
            testLyricsDisplayTextChecksFallbackRecordingTiming()
            testLyricsDisplayTextRejectsSameTitleWithDifferentWords()
            try testSystemPlaybackUpdatesKeepPlayerMetadataSeparate()
            testQRCUsesProviderWordTimestampsOnThePlaybackTimeline()
            try testDesktopLyricCatalogMatchesThePlayingRecording()
            try await testDesktopLyricsCachePersistsRecordingVersions()
            testNativeDesktopLyricsKeepWordStartAndEndTimes()
            testDesktopLyricsMatchPreviewAndQQMetadataAliases()
            try testPlaybackSongIDsTrackTheCurrentRecording()
            await testScreenCapturePermissionRequestsRequireConfirmation()
            try testScreenshotSelectionUsesBackingPixelsAndSavesPNG()
            testScreenshotAnnotationOutputAndHistory()
            testScreenshotAnnotationObjectEdits()
            print("SevenIslandFeatureTests passed")
        } catch {
            fputs("FAIL: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
