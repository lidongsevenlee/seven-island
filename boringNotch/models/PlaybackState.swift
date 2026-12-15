//
//  PlaybackState.swift
//  boringNotch
//
//  Created by Alexander on 2025-03-29.
//

import Foundation

enum RepeatMode: Int, Codable {
    case off = 1
    case one = 2
    case all = 3
}

struct PlaybackClock: Equatable {
    let position: Double
    let timestamp: Date
    let duration: Double
    let rate: Double

    func previewing(_ target: Double?) -> PlaybackClock {
        guard let target, target.isFinite else { return self }
        return PlaybackClock(position: target, timestamp: .distantPast, duration: duration, rate: 0)
    }

    func position(at date: Date) -> Double {
        let delta = timestamp == .distantPast ? 0 : max(0, date.timeIntervalSince(timestamp))
        let projected = max(0, position + delta * rate)
        return duration > 0 ? min(projected, duration) : projected
    }
}

struct PlaybackState {
    var bundleIdentifier: String
    var isPlaying: Bool = false
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var currentTime: Double = 0
    var duration: Double = 0
    var playbackRate: Double = 1
    var isShuffled: Bool = false
    var repeatMode: RepeatMode = .off
    var lastUpdated: Date = Date.distantPast
    var artwork: Data?
    var volume: Double = 0.5
    var isFavorite: Bool = false
    var lyricsSongID: String?
    var lxMusicLyrics: LXMusicLyrics?

    var clock: PlaybackClock {
        PlaybackClock(position: currentTime, timestamp: lastUpdated, duration: duration,
                      rate: isPlaying ? playbackRate : 0)
    }
}

extension PlaybackState: Equatable {
    static func == (lhs: PlaybackState, rhs: PlaybackState) -> Bool {
        return lhs.bundleIdentifier == rhs.bundleIdentifier
            && lhs.isPlaying == rhs.isPlaying
            && lhs.title == rhs.title
            && lhs.artist == rhs.artist
            && lhs.album == rhs.album
            && lhs.playbackRate == rhs.playbackRate
            && lhs.currentTime == rhs.currentTime
            && lhs.duration == rhs.duration
            && lhs.isShuffled == rhs.isShuffled
            && lhs.repeatMode == rhs.repeatMode
            && lhs.artwork == rhs.artwork
            && lhs.isFavorite == rhs.isFavorite
            && lhs.lyricsSongID == rhs.lyricsSongID
            && lhs.lxMusicLyrics == rhs.lxMusicLyrics
    }
}
