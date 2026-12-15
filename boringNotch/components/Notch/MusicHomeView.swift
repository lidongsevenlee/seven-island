//
//  MusicHomeView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-18.
//  Modified by Harsh Vardhan Goswami & Richard Kunkli & Mustafa Ramadan
//

import Combine
import Defaults
import SwiftUI

// MARK: - Music Player Components

struct AlbumArtSizePreferenceKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        value = CGSize(width: max(value.width, next.width), height: max(value.height, next.height))
    }
}

struct MusicPlayerView: View {
    @EnvironmentObject var vm: BoringViewModel
    let albumArtNamespace: Namespace.ID
    @Binding var seekPreview: Double?

    var body: some View {
        HStack {
            AlbumArtView(vm: vm, albumArtNamespace: albumArtNamespace)
                .padding(.all, 5)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: AlbumArtSizePreferenceKey.self, value: geometry.size)
                    }
                }
            MusicControlsView(seekPreview: $seekPreview).drawingGroup().compositingGroup()
        }
    }
}

struct AlbumArtView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var vm: BoringViewModel
    let albumArtNamespace: Namespace.ID

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if Defaults[.lightingEffect] {
                albumArtBackground
            }
            albumArtButton
        }
    }

    private var albumArtBackground: some View {
        Image(nsImage: musicManager.albumArt)
            .resizable()
            .clipped()
            .clipShape(
                RoundedRectangle(
                    cornerRadius: Defaults[.cornerRadiusScaling]
                        ? MusicPlayerImageSizes.cornerRadiusInset.opened
                        : MusicPlayerImageSizes.cornerRadiusInset.closed)
            )
            .aspectRatio(1, contentMode: .fit)
            .scaleEffect(x: 1.3, y: 1.4)
            .rotationEffect(.degrees(92))
            .blur(radius: 40)
            .opacity(musicManager.isPlaying ? 0.5 : 0)
    }

    private var albumArtButton: some View {
        ZStack {
            Button {
                musicManager.openMusicApp()
            } label: {
                ZStack(alignment:.bottomTrailing) {
                    albumArtImage
                    appIconOverlay
                }
            }
            .buttonStyle(PlainButtonStyle())
            .scaleEffect(musicManager.isPlaying ? 1 : 0.85)
            
            albumArtDarkOverlay
        }
    }

    private var albumArtDarkOverlay: some View {
        Rectangle()
            .aspectRatio(1, contentMode: .fit)
            .foregroundColor(Color.black)
            .opacity(musicManager.isPlaying ? 0 : 0.8)
            .blur(radius: 50)
    }
                

    private var albumArtImage: some View {
        Image(nsImage: musicManager.albumArt)
            .resizable()
            .aspectRatio(1, contentMode: .fit)
            .matchedGeometryEffect(id: "albumArt", in: albumArtNamespace)
            .clipped()
            .clipShape(
                RoundedRectangle(
                    cornerRadius: Defaults[.cornerRadiusScaling]
                        ? MusicPlayerImageSizes.cornerRadiusInset.opened
                        : MusicPlayerImageSizes.cornerRadiusInset.closed)
            )
    }

    @ViewBuilder
    private var appIconOverlay: some View {
        if vm.notchState == .open && !musicManager.usingAppIconForArtwork {
            AppIcon(for: "com.apple.Music")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 30, height: 30)
                .offset(x: 10, y: 10)
                .transition(.scale.combined(with: .opacity))
                .zIndex(2)
        }
    }
}

struct MusicControlsView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var webcamManager = WebcamManager.shared
    @Binding var seekPreview: Double?
    @State private var sliderValue: Double = 0
    @State private var dragging: Bool = false
    @State private var lastDragged: Date = .distantPast
    @Default(.musicControlSlots) private var slotConfig
    @Default(.musicControlSlotLimit) private var slotLimit
    @Default(.enableMusicSpectrum) private var enableMusicSpectrum

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            songInfoAndSlider
            slotToolbar
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var songInfoAndSlider: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 4) {
                songInfo(width: geo.size.width)
                musicSlider
                if enableMusicSpectrum {
                    MusicBarsView(
                        isPlaying: musicManager.isPlaying,
                        color: Defaults[.playerColorTinting]
                            ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.8)
                            : .white
                    )
                    .frame(maxHeight: MusicSpectrumBar.peakCeiling + 3)
                }
            }
        }
        .padding(.top, 6)
        .padding(.leading, 5)
    }

    @ViewBuilder
    private func songInfo(width: CGFloat) -> some View {
        if musicManager.songTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("没有正在播放的歌曲")
                .font(.headline)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                MarqueeText(
                    $musicManager.songTitle, font: .headline, nsFont: .headline, textColor: .white,
                    frameWidth: width)
                MarqueeText(
                    $musicManager.artistName,
                    font: .headline,
                    nsFont: .headline,
                    textColor: Defaults[.playerColorTinting]
                        ? Color(nsColor: musicManager.avgColor)
                            .ensureMinimumBrightness(factor: 0.6) : .gray,
                    frameWidth: width
                )
                .fontWeight(.medium)
            }
        }
    }

    private var musicSlider: some View {
        TimelineView(.animation(minimumInterval: musicManager.playbackRate > 0 ? 0.1 : nil)) { timeline in
            MusicSliderView(
                sliderValue: $sliderValue,
                seekPreview: $seekPreview,
                duration: $musicManager.songDuration,
                lastDragged: $lastDragged,
                color: musicManager.avgColor,
                dragging: $dragging,
                currentDate: timeline.date,
                clock: musicManager.playbackClock,
                allowsSeeking: musicManager.supportsSeeking
            ) { newValue in
                MusicManager.shared.seek(to: newValue)
            }
            .padding(.top, 5)
            .frame(height: 36)
        }
    }

    private var slotToolbar: some View {
        let slots = activeSlots
        return HStack(spacing: 6) {
            ForEach(Array(slots.enumerated()), id: \.offset) { index, slot in
                slotView(for: slot)
                    .frame(alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var activeSlots: [MusicControlButton] {
        let sanitizedLimit = min(
            max(slotLimit, MusicControlButton.minSlotCount),
            MusicControlButton.maxSlotCount
        )
        let padded = slotConfig.padded(to: sanitizedLimit, filler: .none)
        let result = Array(padded.prefix(sanitizedLimit))
        // If calendar and camera are both visible alongside music, hide the edge slots
        let shouldHideEdges = Defaults[.showCalendar] && Defaults[.showMirror] && webcamManager.cameraAvailable && vm.isCameraExpanded
        if shouldHideEdges && result.count >= 5 {
            return Array(result.dropFirst().dropLast())
        }

        return result
    }

    @ViewBuilder
    private func slotView(for slot: MusicControlButton) -> some View {
        switch slot {
        case .shuffle:
            HoverButton(icon: "shuffle", iconColor: musicManager.isShuffled ? .red : .primary, scale: .medium) {
                MusicManager.shared.toggleShuffle()
            }
        case .previous:
            HoverButton(icon: "backward.fill", scale: .medium) {
                MusicManager.shared.previousTrack()
            }
        case .playPause:
            HoverButton(icon: musicManager.isPlaying ? "pause.fill" : "play.fill", scale: .large) {
                MusicManager.shared.togglePlay()
            }
        case .next:
            HoverButton(icon: "forward.fill", scale: .medium) {
                MusicManager.shared.nextTrack()
            }
        case .repeatMode:
            HoverButton(icon: repeatIcon, iconColor: repeatIconColor, scale: .medium) {
                MusicManager.shared.toggleRepeat()
            }
        case .volume:
            VolumeControlView()
        case .favorite:
            FavoriteControlButton()
        case .goBackward:
            HoverButton(icon: "gobackward.15", scale: .medium) {
                MusicManager.shared.skip(seconds: -15)
            }
        case .goForward:
            HoverButton(icon: "goforward.15", scale: .medium) {
                MusicManager.shared.skip(seconds: 15)
            }
        case .none:
            Color.clear.frame(height: 1)
        }
    }

    private var repeatIcon: String {
        switch musicManager.repeatMode {
        case .off:
            return "repeat"
        case .all:
            return "repeat"
        case .one:
            return "repeat.1"
        }
    }

    private var repeatIconColor: Color {
        switch musicManager.repeatMode {
        case .off:
            return .primary
        case .all, .one:
            return .red
        }
    }
}

struct FavoriteControlButton: View {
    @ObservedObject var musicManager = MusicManager.shared

    var body: some View {
        HoverButton(icon: iconName, iconColor: iconColor, scale: .medium) {
            MusicManager.shared.toggleFavoriteTrack()
        }
        .disabled(!musicManager.canFavoriteTrack)
        .opacity(musicManager.canFavoriteTrack ? 1 : 0.35)
    }

    private var iconName: String {
        musicManager.isFavoriteTrack ? "heart.fill" : "heart"
    }

    private var iconColor: Color {
        musicManager.isFavoriteTrack ? .red : .primary
    }
}

private extension Array where Element == MusicControlButton {
    func padded(to length: Int, filler: MusicControlButton) -> [MusicControlButton] {
        if count >= length { return self }
        return self + Array(repeating: filler, count: length - count)
    }
}

// MARK: - Volume Control View

struct VolumeControlView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @State private var volumeSliderValue: Double = 0.5
    @State private var dragging: Bool = false
    @State private var showVolumeSlider: Bool = false
    @State private var lastVolumeUpdateTime: Date = Date.distantPast
    private let volumeUpdateThrottle: TimeInterval = 0.1
    
    var body: some View {
        HStack(spacing: 4) {
            Button(action: {
                if musicManager.volumeControlSupported {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        showVolumeSlider.toggle()
                    }
                }
            }) {
                Image(systemName: volumeIcon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(musicManager.volumeControlSupported ? .white : .gray)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!musicManager.volumeControlSupported)
            .frame(width: 24)

            if showVolumeSlider && musicManager.volumeControlSupported {
                CustomSlider(
                    value: $volumeSliderValue,
                    range: 0.0...1.0,
                    color: .white,
                    dragging: $dragging,
                    lastDragged: .constant(Date.distantPast),
                    onValueChange: { newValue in
                        MusicManager.shared.setVolume(to: newValue)
                    },
                    onDragChange: { newValue in
                        let now = Date()
                        if now.timeIntervalSince(lastVolumeUpdateTime) > volumeUpdateThrottle {
                            MusicManager.shared.setVolume(to: newValue)
                            lastVolumeUpdateTime = now
                        }
                    }
                )
                .frame(width: 48, height: 8)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .clipped()
        .onReceive(musicManager.$volume) { volume in
            if !dragging {
                volumeSliderValue = volume
            }
        }
        .onReceive(musicManager.$volumeControlSupported) { supported in
            if !supported {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showVolumeSlider = false
                }
            }
        }
        .onChange(of: showVolumeSlider) { _, isShowing in
            if isShowing {
                // Sync volume from app when slider appears
                Task {
                    await MusicManager.shared.syncVolumeFromActiveApp()
                }
            }
        }
        .onDisappear {
            // volumeUpdateTask?.cancel() // No longer needed
        }
    }
    
    
    private var volumeIcon: String {
        if !musicManager.volumeControlSupported {
            return "speaker.slash"
        } else if volumeSliderValue == 0 {
            return "speaker.slash.fill"
        } else if volumeSliderValue < 0.33 {
            return "speaker.1.fill"
        } else if volumeSliderValue < 0.66 {
            return "speaker.2.fill"
        } else {
            return "speaker.3.fill"
        }
    }
}

// MARK: - Lyrics Display (outer dispatcher)

struct MusicLyricsDisplayView: View {
    @ObservedObject var musicManager = MusicManager.shared
    let seekPreview: Double?

    var body: some View {
        Group {
            if let timeline = musicManager.lyricTimeline, !timeline.rows.isEmpty {
                SyncedLyricsScrollView(timeline: timeline, clock: musicManager.playbackClock.previewing(seekPreview),
                                       highlight: karaokeHighlightColor)
            } else {
                PlainLyricsScrollView(lines: LyricsDisplayText.lines(fromPlainLyrics: musicManager.currentLyrics))
            }
        }
    }

    private var karaokeHighlightColor: CGColor {
        guard Defaults[.playerColorTinting] else { return CGColor.white }
        let tint = Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.85)
        return NSColor(tint).blended(withFraction: 0.45, of: .white)?.cgColor ?? CGColor.white
    }
}

// MARK: - Synced lyrics

struct SyncedLyricsScrollView: View {
    let timeline: LyricTimeline
    let clock: PlaybackClock
    let highlight: CGColor

    var body: some View {
        GeometryReader { viewport in
            LyricPanel(timeline: timeline, size: viewport.size, clock: clock, highlight: highlight)
                .id(viewport.size.width)
                .id(timeline.id)
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .white, location: 0.15),
                    .init(color: .white, location: 0.85), .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom))
        }
    }
}

private struct LyricPanel: View {
    @StateObject private var layout: LyricPanelLayout
    @State private var browsingCenter: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let size: CGSize
    let clock: PlaybackClock
    let highlight: CGColor

    init(timeline: LyricTimeline, size: CGSize, clock: PlaybackClock, highlight: CGColor) {
        _layout = StateObject(wrappedValue: LyricPanelLayout(timeline: timeline, width: size.width))
        self.size = size
        self.clock = clock
        self.highlight = highlight
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: clock.rate <= 0)) { tick in
            let time = clock.position(at: tick.date)
            let frame = layout.frame(at: time, reduceMotion: reduceMotion)
            let center = browsingCenter ?? frame.center
            let visible = layout.visibleItems(center: center, height: size.height)
            ZStack {
                ForEach(visible) { item in
                    let emphasis = layout.emphasis(of: item, frame: frame, time: time, reduceMotion: reduceMotion)
                    let y = browsingCenter.map { item.center - $0 } ?? layout.offset(of: item, frame: frame)
                    content(item, time: time, emphasis: emphasis, offset: y, active: frame.focus.active)
                        .frame(width: size.width, height: item.height)
                        .offset(y: y - size.height * 0.055)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .onChange(of: frame.focus.target) { browsingCenter = nil }
            #if DEBUG
            .onChange(of: frame.to) { trace("scroll", index: frame.to, sample: time) }
            .onChange(of: frame.focus.target) {
                if let item = layout.items.first(where: { $0.target == frame.focus.target }) {
                    trace("onset", index: item.id, sample: time)
                }
            }
            #endif
            .transaction { $0.animation = nil }
        }
        .overlay {
            LyricScrollInput { delta in
                guard let first = layout.items.first, let last = layout.items.last else { return }
                let y = browsingCenter ?? layout.frame(at: clock.position(at: .now), reduceMotion: reduceMotion).center
                browsingCenter = min(last.center, max(first.center, y - delta))
            }
        }
    }

    #if DEBUG
    private func trace(_ event: String, index: Int, sample: Double) {
        guard CommandLine.arguments.contains("--preview-lyrics"), layout.items.indices.contains(index) else { return }
        let start = layout.items[index].start
        let now = clock.position(at: .now)
        NotchDiagnostics.logger.notice("""
            lyricEvent=\(event, privacy: .public) start=\(start, privacy: .public) \
            sample=\(sample, privacy: .public) now=\(now, privacy: .public) rate=\(clock.rate, privacy: .public)
            """)
    }
    #endif

    @ViewBuilder
    private func content(_ item: LyricPanelLayout.Item, time: Double, emphasis: Double, offset: CGFloat, active: Int?) -> some View {
        switch item.target {
        case .gap(let next):
            if let gap = layout.timeline.gaps[next] {
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { dot in
                        Circle().fill(.white).frame(width: 5, height: 5)
                            .opacity(reduceMotion ? 0.7 : gap.brightness(dot: dot, at: time))
                    }
                }
                .opacity(emphasis)
                .accessibilityHidden(true)
            }
        case .line(let index):
            let row = layout.timeline.rows[index]
            let timed = !row.cues.isEmpty
            let distance = min(1, abs(offset) / max(1, size.height * 0.55))
            let fade = 1 - distance * distance * 0.68
            let unsung = timed ? min(1, max(0, 1 - (time - row.start) / 0.30)) : 0
            let resting = (0.49 + 0.37 * unsung) * fade
            let blur = (1 - emphasis) * (0.53 + 1.56 * distance)
            LyricInk(layout: item.layout, time: item.layout?.sampleTime(at: time),
                     highlight: highlight, reduceMotion: reduceMotion)
            .equatable()
            .frame(width: size.width, height: item.height)
            .blur(radius: reduceMotion ? 0 : blur)
            .drawingGroup()
            .opacity(resting + (1 - resting) * emphasis)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(row.text))
            .accessibilityAddTraits(active == index ? .isSelected : [])
        }
    }
}

private struct LyricInk: View, Equatable {
    let layout: LyricLineLayout?
    let time: Double?
    let highlight: CGColor
    let reduceMotion: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.layout === rhs.layout && lhs.time == rhs.time &&
            lhs.highlight == rhs.highlight && lhs.reduceMotion == rhs.reduceMotion
    }

    var body: some View {
        Canvas { context, _ in
            context.withCGContext {
                layout?.draw(in: $0, at: time, highlight: highlight, reduceMotion: reduceMotion)
            }
        }
    }
}

private struct LyricScrollInput: NSViewRepresentable {
    let scroll: (CGFloat) -> Void

    final class InputView: NSView {
        var scroll: ((CGFloat) -> Void)?
        override func scrollWheel(with event: NSEvent) {
            scroll?(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12))
        }
    }

    func makeNSView(context: Context) -> InputView { InputView() }
    func updateNSView(_ view: InputView, context: Context) { view.scroll = scroll }
}

// MARK: - Plain lyrics (no timestamps): static scroll

private struct PlainLyricsScrollView: View {
    let lines: [String]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .center, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
    }
}

struct AppleMusicLyricsPageView: View {
    @ObservedObject var musicManager = MusicManager.shared

    private var lyricLines: [String] {
        LyricsDisplayText.lines(fromPlainLyrics: musicManager.currentLyrics)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(lyricLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.96))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .scrollClipDisabled()
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.white.opacity(0.05))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        }
    }
}

// MARK: - Main View

struct MusicHomeView: View {
    @EnvironmentObject var vm: BoringViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var webcamManager = WebcamManager.shared
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @Default(.enableLyrics) var enableLyrics
    @State private var albumArtHeight: CGFloat = 0
    @State private var seekPreview: Double?
    private let lyricsPanelSpacing: CGFloat = 12
    let albumArtNamespace: Namespace.ID

    var body: some View {
        Group {
            if !coordinator.firstLaunch {
                mainContent
            }
        }
        // simplified: use a straightforward opacity transition
        .transition(.opacity)
    }

    private var shouldShowCamera: Bool {
        Defaults[.showMirror] && webcamManager.cameraAvailable && vm.isCameraExpanded
    }

    private var mainContent: some View {
        HStack(alignment: .top, spacing: (shouldShowCamera && Defaults[.showCalendar]) ? 10 : 15) {
            HStack(alignment: .center, spacing: 0) {
                MusicPlayerView(albumArtNamespace: albumArtNamespace, seekPreview: $seekPreview)
                    .onChange(of: musicManager.songTitle) { seekPreview = nil }
                    .onPreferenceChange(AlbumArtSizePreferenceKey.self) { size in
                        guard size.height > 0 else { return }
                        albumArtHeight = size.height
                    }

                lyricsPanelSlot
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: lyricsPanelWidth)

            if Defaults[.showCalendar] {
                CalendarView()
                    .frame(width: shouldShowCamera ? 170 : 215)
                    .onHover { isHovering in
                        vm.isHoveringCalendar = isHovering
                    }
                    .environmentObject(vm)
                    .transition(.opacity)
            }

            if shouldShowCamera {
                CameraPreviewView(webcamManager: webcamManager)
                    .scaledToFit()
                    .opacity(vm.notchState == .closed ? 0 : 1)
                    .blur(radius: vm.notchState == .closed ? 20 : 0)
                    .animation(.interactiveSpring(response: 0.32, dampingFraction: 0.76, blendDuration: 0), value: shouldShowCamera)
            }
        }
        .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
        .blur(radius: vm.notchState == .closed ? 30 : 0)
    }

    private var shouldShowExpandedLyrics: Bool {
        enableLyrics && musicManager.hasLyrics && (musicManager.isPlaying || !musicManager.isPlayerIdle)
    }

    private var usesAppleMusicLyricsPage: Bool {
        musicManager.lyricsSource == .appleMusicOfficial && musicManager.lyricTimeline?.rows.isEmpty == true &&
            !musicManager.currentLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var expandedLyricsWidth: CGFloat { usesAppleMusicLyricsPage ? 220 : 200 }

    private var lyricsPanelWidth: CGFloat {
        shouldShowExpandedLyrics ? expandedLyricsWidth + lyricsPanelSpacing : 0
    }

    private var lyricsPanelSlot: some View {
        ZStack(alignment: .trailing) {
            if shouldShowExpandedLyrics {
                expandedLyricsPanel
                    .frame(width: expandedLyricsWidth, height: expandedLyricsHeight)
                    .padding(.leading, lyricsPanelSpacing)
                    .transition(.opacity)
            }
        }
        .frame(width: lyricsPanelWidth, alignment: .trailing)
        .clipped()
        .allowsHitTesting(shouldShowExpandedLyrics)
        .accessibilityHidden(!shouldShowExpandedLyrics)
    }

    @ViewBuilder
    private var expandedLyricsPanel: some View {
        if usesAppleMusicLyricsPage {
            AppleMusicLyricsPageView()
        } else {
            MusicLyricsDisplayView(seekPreview: seekPreview)
        }
    }

    private var expandedLyricsHeight: CGFloat {
        max(albumArtHeight, MusicPlayerImageSizes.size.opened.height + 10)
    }
}

struct MusicSliderView: View {
    @Binding var sliderValue: Double
    @Binding var seekPreview: Double?
    @Binding var duration: Double
    @Binding var lastDragged: Date
    var color: NSColor
    @Binding var dragging: Bool
    let currentDate: Date
    let clock: PlaybackClock
    let allowsSeeking: Bool
    var onValueChange: (Double) -> Void


    var body: some View {
        VStack {
            CustomSlider(
                value: $sliderValue,
                range: 0...duration,
                color: Defaults[.sliderColor] == SliderColorEnum.albumArt
                    ? Color(nsColor: color).ensureMinimumBrightness(factor: 0.8)
                    : Defaults[.sliderColor] == SliderColorEnum.accent ? .effectiveAccent : .white,
                dragging: $dragging,
                lastDragged: $lastDragged,
                onValueChange: onValueChange,
                onDragChange: { seekPreview = $0 }
            )
            .frame(height: 10, alignment: .center)
            .allowsHitTesting(allowsSeeking)

            HStack {
                Text(timeString(from: sliderValue))
                Spacer()
                Text(timeString(from: duration))
            }
            .fontWeight(.medium)
            .foregroundColor(
                Defaults[.playerColorTinting]
                    ? Color(nsColor: color).ensureMinimumBrightness(factor: 0.6) : .gray
            )
            .font(.caption)
        }
        .onChange(of: currentDate, initial: true) {
            guard !dragging, seekPreview == nil else { return }
            sliderValue = clock.position(at: currentDate)
        }
        .onChange(of: clock) {
            guard !dragging, clock.timestamp >= lastDragged else { return }
            seekPreview = nil
            sliderValue = clock.position(at: .now)
        }
        .task(id: lastDragged) {
            // Hold the released position until the player replies. A failed seek returns to playback.
            guard lastDragged != .distantPast else { return }
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            if !dragging, seekPreview != nil {
                seekPreview = nil
                sliderValue = clock.position(at: .now)
            }
        }
        .onDisappear { seekPreview = nil }
        .onChange(of: allowsSeeking) {
            guard !allowsSeeking else { return }
            dragging = false
            seekPreview = nil
            lastDragged = .distantPast
        }
    }

    func timeString(from seconds: Double) -> String {
        let totalMinutes = Int(seconds) / 60
        let remainingSeconds = Int(seconds) % 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        } else {
            return String(format: "%d:%02d", minutes, remainingSeconds)
        }
    }
}

struct CustomSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var color: Color = .white
    @Binding var dragging: Bool
    @Binding var lastDragged: Date
    var onValueChange: ((Double) -> Void)?
    var onDragChange: ((Double) -> Void)?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = CGFloat(dragging ? 9 : 5)
            let rangeSpan = range.upperBound - range.lowerBound

            let progress = rangeSpan == .zero ? 0 : (value - range.lowerBound) / rangeSpan
            let filledTrackWidth = min(max(progress, 0), 1) * width

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(.gray.opacity(0.3))
                    .frame(height: height)

                Rectangle()
                    .fill(color)
                    .frame(width: filledTrackWidth, height: height)
            }
            .cornerRadius(height / 2)
            .frame(height: 10)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        withAnimation {
                            dragging = true
                        }
                        let newValue = range.lowerBound + Double(gesture.location.x / width) * rangeSpan
                        value = min(max(newValue, range.lowerBound), range.upperBound)
                        onDragChange?(value)
                    }
                    .onEnded { _ in
                        onValueChange?(value)
                        dragging = false
                        lastDragged = Date()
                    }
            )
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: dragging)
        }
    }
}
