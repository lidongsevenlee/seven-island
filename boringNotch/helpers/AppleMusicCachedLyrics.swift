import Foundation
import OSLog
import SQLite3

enum AppleMusicCachedLyrics {
    typealias Timeline = DesktopLyricsCache.Entry

    static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/com.apple.Music", isDirectory: true)

    private static let logger = Logger(subsystem: "com.local.seven-island", category: "AppleMusicLyrics")
    private static let maximumPayloadSize = 4 * 1024 * 1024

    static func makeBookmark(for url: URL) throws -> Data {
        guard url.standardizedFileURL == directory.standardizedFileURL else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }

    enum AccessIssue: String, Error {
        case unresolved, stale, wrongDirectory, denied, databaseUnavailable

        var message: String {
            switch self {
            case .unresolved: "无法打开已保存的歌词目录授权，请重新选择目录。"
            case .stale: "歌词缓存目录授权已过期，请重新选择目录。"
            case .wrongDirectory: "授权目录已变化，请重新选择 com.apple.Music。"
            case .denied: "无法读取歌词缓存目录，请重新授权。"
            case .databaseUnavailable: "暂时无法打开歌词缓存，请在 Apple Music 中显示歌词后重试。"
            }
        }
    }

    static func accessIssue(for bookmark: Data) async -> AccessIssue? {
        await Task.detached(priority: .utility) {
            do {
                try withDatabase(bookmark: bookmark) { _, _ in }
                return nil
            } catch let issue as AccessIssue {
                return issue
            } catch {
                return .unresolved
            }
        }.value
    }

    static func read(
        bookmark: Data,
        title: String,
        artist: String,
        album: String,
        duration: Double
    ) async -> Timeline? {
        guard !title.isEmpty, !artist.isEmpty, !album.isEmpty, duration.isFinite, duration > 0 else {
            return nil
        }
        let track = Track(title: title, artist: artist, album: album, duration: duration)
        let task = Task.detached(priority: .utility) {
            read(bookmark: bookmark, matching: track)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func read(bookmark: Data, matching track: Track) -> Timeline? {
        do {
            return try withDatabase(bookmark: bookmark) { database, folder in
                search(database: database, folder: folder, matching: track)
            }
        } catch let issue as AccessIssue {
            logger.notice("Apple Music lyrics cache unavailable: \(issue.rawValue, privacy: .public)")
            return nil
        } catch {
            return nil
        }
    }

    private static func withDatabase<T>(bookmark: Data, perform: (OpaquePointer, URL) -> T) throws -> T {
        var stale = false
        guard let folder = try? URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope, .withoutUI, .withoutMounting],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { throw AccessIssue.unresolved }
        guard !stale else { throw AccessIssue.stale }
        guard folder.standardizedFileURL == directory.standardizedFileURL else { throw AccessIssue.wrongDirectory }
        guard folder.startAccessingSecurityScopedResource() else { throw AccessIssue.denied }
        defer { folder.stopAccessingSecurityScopedResource() }

        let path = folder.appendingPathComponent("Cache.db").path
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let database else {
            throw AccessIssue.databaseUnavailable
        }
        sqlite3_busy_timeout(database, 100)
        return perform(database, folder)
    }

    private static func search(database: OpaquePointer, folder: URL, matching track: Track) -> Timeline? {
        let sql = """
            SELECT receiver.isDataOnFS, receiver.receiver_data
              FROM cfurl_cache_response AS response
              JOIN cfurl_cache_receiver_data AS receiver ON receiver.entry_ID = response.entry_ID
             WHERE response.request_key LIKE 'https://amp-api.music.apple.com/v1/catalog/%/songs%'
               AND response.request_key LIKE '%syllable-lyrics%'
             ORDER BY response.entry_ID DESC
             LIMIT 100
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        let deadline = ContinuousClock.now + .seconds(1)
        var best: Timeline?
        var coverage = (lines: -1, cues: 0)
        while !Task.isCancelled, ContinuousClock.now < deadline, sqlite3_step(statement) == SQLITE_ROW {
            guard let payload = payload(from: statement, in: folder),
                  let timeline = timeline(in: payload, matching: track) else { continue }
            let score = LyricTimeline(entry: timeline).timingCoverage
            if score > coverage {
                best = timeline
                coverage = score
                if score.lines == timeline.lines.count { break }
            }
        }
        if let best {
            logger.info("Cached Apple Music TTML matched \(best.lines.count) lines, \(coverage.lines) with word timing")
        } else if !Task.isCancelled {
            logger.info("No matching Apple Music lyrics in the cache search window")
        }
        return best
    }

    private static func payload(from statement: OpaquePointer?, in folder: URL) -> Data? {
        let size = Int(sqlite3_column_bytes(statement, 1))
        guard size > 0, size <= maximumPayloadSize,
              let bytes = sqlite3_column_blob(statement, 1) else { return nil }
        let data = Data(bytes: bytes, count: size)
        guard sqlite3_column_int(statement, 0) == 1 else { return data }
        guard let filename = String(data: data, encoding: .utf8), UUID(uuidString: filename) != nil else {
            return nil
        }
        let file = folder.appendingPathComponent("fsCachedData", isDirectory: true).appendingPathComponent(filename)
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let content = try? handle.read(upToCount: maximumPayloadSize + 1),
              content.count <= maximumPayloadSize else { return nil }
        return content
    }

    struct Track: Sendable {
        let title: String
        let artist: String
        let album: String
        let duration: Double

        func matches(_ metadata: [String: Any]) -> Bool {
            guard let name = metadata["name"] as? String,
                  let artistName = metadata["artistName"] as? String,
                  let albumName = metadata["albumName"] as? String,
                  let milliseconds = metadata["durationInMillis"] as? Double,
                  abs(milliseconds / 1000 - duration) < 1 else { return false }
            return Self.matches(name, title) && Self.matches(artistName, artist) && Self.matches(albumName, album)
        }

        private static func matches(_ lhs: String, _ rhs: String) -> Bool {
            lhs.trimmingCharacters(in: .whitespacesAndNewlines).compare(
                rhs.trimmingCharacters(in: .whitespacesAndNewlines),
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
            ) == .orderedSame
        }
    }

    static func timeline(in payload: Data, matching track: Track) -> Timeline? {
        guard let response = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let songs = response["data"] as? [[String: Any]] else { return nil }
        var best: Timeline?
        var coverage = (lines: -1, cues: 0)
        for song in songs {
            guard let metadata = song["attributes"] as? [String: Any], track.matches(metadata),
                  let relationships = song["relationships"] as? [String: Any],
                  let lyrics = relationships["syllable-lyrics"] as? [String: Any],
                  let resources = lyrics["data"] as? [[String: Any]] else { continue }
            for resource in resources {
                guard let attributes = resource["attributes"] as? [String: Any] else { continue }
                for key in ["ttmlLocalizations", "ttml"] {
                    guard let xml = attributes[key] as? String,
                          let entry = parseTTML(xml, duration: track.duration) else { continue }
                    let score = LyricTimeline(entry: entry).timingCoverage
                    if score > coverage {
                        best = entry
                        coverage = score
                    }
                }
            }
        }
        return best
    }

    static func parseTTML(_ ttml: String, duration: Double) -> Timeline? {
        let reader = TTMLReader()
        let parser = XMLParser(data: Data(ttml.utf8))
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        guard parser.parse(), reader.isTTML, reader.timedLines.count > 1,
              reader.timedLines.allSatisfy({ $0.line.time < duration }) else { return nil }

        var timeline: [TTMLReader.TimedLine] = []
        for entry in reader.timedLines.sorted(by: { $0.line.time < $1.line.time }) {
            if let last = timeline.last, last.line.time == entry.line.time {
                let index = timeline.count - 1
                if last.line.text != entry.line.text {
                    timeline[index].line = .init(time: last.line.time, text: last.line.text + " / " + entry.line.text,
                                                 end: max(last.line.end ?? 0, entry.line.end ?? 0))
                    timeline[index].timings = []
                } else if last.timings.isEmpty {
                    timeline[index].timings = entry.timings
                }
            } else {
                timeline.append(entry)
            }
        }
        guard timeline.count > 1 else { return nil }
        return .init(rows: timeline)
    }

    private final class TTMLReader: NSObject, XMLParserDelegate {
        typealias TimedLine = Timeline.Row

        private struct Segment {
            var text: String
            let interval: LyricsDisplayText.CharacterTiming?
        }

        private struct Line {
            let start: Double
            let end: Double?
            var segments: [Segment] = []
        }

        private(set) var timedLines: [TimedLine] = []
        private(set) var isTTML = false
        private var line: Line?
        private var spanTimings: [LyricsDisplayText.CharacterTiming?] = []

        func parser(
            _ parser: XMLParser,
            didStartElement element: String,
            namespaceURI: String?,
            qualifiedName: String?,
            attributes: [String: String]
        ) {
            if element == "tt", namespaceURI == "http://www.w3.org/ns/ttml" {
                isTTML = true
            } else if element == "p", let begin = attributes["begin"], let time = Self.seconds(begin) {
                line = Line(start: time, end: attributes["end"].flatMap(Self.seconds))
            } else if element == "span", line != nil {
                if let begin = attributes["begin"].flatMap(Self.seconds) {
                    let end = attributes["end"].flatMap(Self.seconds)
                    let valid = attributes["end"] == nil || (end ?? 0) > begin
                    spanTimings.append(valid ? .init(start: begin, end: end) : nil)
                } else {
                    spanTimings.append(spanTimings.last ?? nil)
                }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard var line, !string.isEmpty else { return }
            let interval = spanTimings.last ?? nil
            if let last = line.segments.last, last.interval == interval {
                line.segments[line.segments.count - 1].text.append(string)
            } else {
                line.segments.append(Segment(text: string, interval: interval))
            }
            self.line = line
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            if element == "span", !spanTimings.isEmpty {
                spanTimings.removeLast()
            }
            guard element == "p", let line else { return }
            self.line = nil
            spanTimings.removeAll(keepingCapacity: true)
            let fullText = line.segments.map(\.text).joined()
            let text = fullText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            let timings = characterTimings(for: line, fullText: fullText, trimmedText: text)
            timedLines.append((.init(time: line.start, text: text, end: line.end), timings))
        }

        private func characterTimings(for line: Line, fullText: String, trimmedText: String) -> [LyricsDisplayText.CharacterTiming] {
            guard line.segments.contains(where: { $0.interval != nil && $0.text.contains(where: { !$0.isWhitespace }) }) else {
                return []
            }
            var timings: [LyricsDisplayText.CharacterTiming] = []
            for segment in line.segments {
                guard segment.interval != nil || segment.text.allSatisfy({ $0.isWhitespace || $0.isPunctuation }) else {
                    return []
                }
                let timing = segment.interval ?? timings.last ?? .init(start: line.start, end: line.start)
                timings.append(contentsOf: repeatElement(timing, count: segment.text.count))
            }
            let leadingWhitespace = fullText.prefix(while: \.isWhitespace).count
            let visible = timings.dropFirst(leadingWhitespace).prefix(trimmedText.count)
            guard timings.count == fullText.count, visible.count == trimmedText.count,
                  zip(visible, visible.dropFirst()).allSatisfy({ $0.start <= $1.start }) else { return [] }
            return Array(visible)
        }

        private static func seconds(_ time: String) -> Double? {
            if time.hasSuffix("s") {
                let ms = time.hasSuffix("ms")
                guard let value = Double(time.dropLast(ms ? 2 : 1)), value.isFinite, value >= 0 else { return nil }
                return ms ? value / 1000 : value
            }
            let fields = time.split(separator: ":", omittingEmptySubsequences: false)
            let numbers = fields.compactMap { Double($0) }
            guard (1...3).contains(fields.count), numbers.count == fields.count,
                  numbers.allSatisfy({ $0.isFinite && $0 >= 0 }),
                  let last = numbers.last, fields.count == 1 || last < 60 else { return nil }
            let seconds = numbers.reduce(0) { $0 * 60 + $1 }
            return seconds.isFinite ? seconds : nil
        }
    }
}
