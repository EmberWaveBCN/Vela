//
//  WallsFlowAmbientAudio.swift
//  Vela
//
//  Natural recorded ambient soundscape engine powered by AVAudioPlayer:
//  - Curated one-tap focus soundscape presets (雨夜书房、海边冥想、炉火咖啡、林间清风)
//  - 5 authentic natural recordings (窗外细雨、海浪潮汐、林间微风、温暖篝火、舒缓咖啡)
//    cached silently on first play under Application Support/Vela/WallsFlow/Sounds/
//  - Independent channel toggle cards (tapping starts/stops immediately, remembering
//    each channel's preferred mix level) + explicit master volume control
//  - Custom local audio import (MP3 / M4A / WAV / AAC)
//

import AVFoundation
import Foundation
import Observation

public enum WallsFlowSoundChannel: String, CaseIterable, Identifiable, Sendable {
    case rain
    case waves
    case wind
    case campfire
    case cafe
    case custom

    public var id: String { rawValue }

    public static var builtInChannels: [WallsFlowSoundChannel] {
        [.rain, .waves, .wind, .campfire, .cafe]
    }

    public var displayName: String {
        switch self {
        case .rain: return "窗外细雨"
        case .waves: return "海浪潮汐"
        case .wind: return "林间微风"
        case .campfire: return "温暖篝火"
        case .cafe: return "舒缓咖啡"
        case .custom: return "本地音频"
        }
    }

    public var subtitle: String {
        switch self {
        case .rain: return "雨打玻璃的静谧白噪音"
        case .waves: return "舒缓起伏的海岸潮声"
        case .wind: return "轻拂松林的自然微风"
        case .campfire: return "木柴噼啪的温暖炉火"
        case .cafe: return "轻柔低语的咖啡馆氛围"
        case .custom: return "已导入的自定义循环音频"
        }
    }

    public var symbolName: String {
        switch self {
        case .rain: return "cloud.rain.fill"
        case .waves: return "water.waves"
        case .wind: return "wind"
        case .campfire: return "flame.fill"
        case .cafe: return "cup.and.saucer.fill"
        case .custom: return "music.note.list"
        }
    }

    fileprivate var remoteRelativePath: String? {
        switch self {
        case .rain: return "public/sounds/rain/rain-on-window.mp3"
        case .waves: return "public/sounds/nature/waves.mp3"
        case .wind: return "public/sounds/nature/wind-in-trees.mp3"
        case .campfire: return "public/sounds/nature/campfire.mp3"
        case .cafe: return "public/sounds/places/cafe.mp3"
        case .custom: return nil
        }
    }

    fileprivate var remoteCandidateURLs: [URL] {
        guard let rel = remoteRelativePath else { return [] }
        return [
            URL(string: "https://cdn.jsdelivr.net/gh/remvze/moodist@main/\(rel)"),
            URL(string: "https://raw.githubusercontent.com/remvze/moodist/main/\(rel)")
        ].compactMap { $0 }
    }
}

public enum WallsFlowSoundPreset: String, CaseIterable, Identifiable, Sendable {
    case rainyStudy
    case oceanMeditation
    case cozyCafe
    case forestBreeze

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rainyStudy: return "雨夜书房"
        case .oceanMeditation: return "海边冥想"
        case .cozyCafe: return "炉火咖啡"
        case .forestBreeze: return "林间清风"
        }
    }

    public var symbolName: String {
        switch self {
        case .rainyStudy: return "cloud.moon.rain.fill"
        case .oceanMeditation: return "water.waves"
        case .cozyCafe: return "cup.and.saucer.fill"
        case .forestBreeze: return "leaf.fill"
        }
    }

    public var channelMix: [WallsFlowSoundChannel: Double] {
        switch self {
        case .rainyStudy:
            return [.rain: 0.68, .campfire: 0.34]
        case .oceanMeditation:
            return [.waves: 0.72, .wind: 0.30]
        case .cozyCafe:
            return [.cafe: 0.62, .campfire: 0.42]
        case .forestBreeze:
            return [.wind: 0.68, .rain: 0.28]
        }
    }
}

@MainActor
@Observable
public final class WallsFlowAmbientAudio {
    public static let shared = WallsFlowAmbientAudio()

    private static let customFilenameKey = "org.vela.browser.wallsflow.custom-sound.filename"
    private static let customTitleKey = "org.vela.browser.wallsflow.custom-sound.title"

    public private(set) var isPlaying = false
    public private(set) var downloadingChannels: Set<WallsFlowSoundChannel> = []
    public private(set) var cachedChannels: Set<WallsFlowSoundChannel> = []
    public private(set) var customTrackName: String? = nil
    public private(set) var selectedPreset: WallsFlowSoundPreset? = nil
    public var masterVolume: Double = 0.85
    public var lastError: String? = nil

    public var volumes: [WallsFlowSoundChannel: Double] = [
        .rain: 0.60,
        .waves: 0.0,
        .wind: 0.0,
        .campfire: 0.0,
        .cafe: 0.0,
        .custom: 0.0
    ]

    /// Remembers each channel's last non-zero mix level so toggling a card off
    /// and back on restores the user's preferred loudness cleanly.
    @ObservationIgnored private var rememberedVolumes: [WallsFlowSoundChannel: Double] = [
        .rain: 0.60,
        .waves: 0.62,
        .wind: 0.58,
        .campfire: 0.55,
        .cafe: 0.58,
        .custom: 0.68
    ]
    @ObservationIgnored private var players: [WallsFlowSoundChannel: AVAudioPlayer] = [:]
    @ObservationIgnored private var downloadTasks: [WallsFlowSoundChannel: Task<Void, Never>] = [:]
    @ObservationIgnored private let defaults: UserDefaults

    private static let cachedSoundsDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Vela/WallsFlow/Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    public static var soundsDirectory: URL {
        cachedSoundsDirectory
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.customTrackName = defaults.string(forKey: Self.customTitleKey)
        refreshCachedState()
    }

    public func volume(for channel: WallsFlowSoundChannel) -> Double {
        volumes[channel] ?? 0
    }

    /// True when the channel is turned on in the current mix (volume > 0.01).
    public func isChannelEnabled(_ channel: WallsFlowSoundChannel) -> Bool {
        if channel == .custom && !hasCustomAudio { return false }
        return (volumes[channel] ?? 0) > 0.01
    }

    /// True when playback is active AND this channel is contributing sound.
    public func isChannelActive(_ channel: WallsFlowSoundChannel) -> Bool {
        isPlaying && isChannelEnabled(channel)
    }

    public var activeChannelCount: Int {
        WallsFlowSoundChannel.allCases.filter { isChannelEnabled($0) }.count
    }

    public func setMasterVolume(_ value: Double) {
        let clamped = max(0, min(1, value))
        masterVolume = clamped
        for (channel, player) in players {
            player.volume = effectivePlayerVolume(for: channel)
        }
    }

    private func effectivePlayerVolume(for channel: WallsFlowSoundChannel) -> Float {
        Float(max(0, min(1, (volumes[channel] ?? 0) * masterVolume)))
    }

    /// Tapping a sound channel card toggles it on/off immediately and begins
    /// playing right away when turned on — eliminating silent mystery sliders.
    public func toggleChannel(_ channel: WallsFlowSoundChannel) {
        if channel == .custom && !hasCustomAudio { return }
        selectedPreset = nil
        lastError = nil

        if isChannelActive(channel) {
            // Turn off this channel while remembering its preferred volume
            let current = volumes[channel] ?? 0
            if current > 0.05 {
                rememberedVolumes[channel] = current
            }
            volumes[channel] = 0
            stopChannelPlayer(channel)
            if !hasActiveVolume {
                isPlaying = false
                deactivateAudioSession()
            }
        } else {
            // Turn on this channel and start playback immediately
            let restored = max(0.25, rememberedVolumes[channel] ?? 0.60)
            volumes[channel] = (volumes[channel] ?? 0) > 0.05 ? (volumes[channel] ?? restored) : restored
            if !isPlaying {
                configureAudioSession()
                isPlaying = true
                for other in WallsFlowSoundChannel.allCases where other != channel {
                    if isChannelEnabled(other) {
                        ensureChannelPlaying(other)
                    }
                }
            }
            ensureChannelPlaying(channel)
        }
    }

    /// Applies a curated one-tap focus soundscape preset and begins playback immediately.
    public func applyPreset(_ preset: WallsFlowSoundPreset) {
        lastError = nil
        if selectedPreset == preset && isPlaying {
            stop()
            return
        }
        selectedPreset = preset

        for channel in WallsFlowSoundChannel.builtInChannels {
            let target = preset.channelMix[channel] ?? 0
            volumes[channel] = target
            if target > 0.01 {
                rememberedVolumes[channel] = target
            } else {
                stopChannelPlayer(channel)
            }
        }
        if hasCustomAudio {
            volumes[.custom] = 0
            stopChannelPlayer(.custom)
        }

        configureAudioSession()
        isPlaying = true
        for channel in WallsFlowSoundChannel.builtInChannels where (volumes[channel] ?? 0) > 0.01 {
            if let player = players[channel] {
                player.volume = effectivePlayerVolume(for: channel)
                if !player.isPlaying { player.play() }
            } else {
                ensureChannelPlaying(channel)
            }
        }
    }

    public func setVolume(_ value: Double, for channel: WallsFlowSoundChannel) {
        let clamped = max(0, min(1, value))
        volumes[channel] = clamped
        selectedPreset = nil
        if clamped > 0.02 {
            rememberedVolumes[channel] = clamped
        }

        if clamped <= 0.01 {
            stopChannelPlayer(channel)
            if !hasActiveVolume {
                isPlaying = false
                deactivateAudioSession()
            }
            return
        }

        // Adjusting any channel's volume above 0% starts playback immediately
        if !isPlaying {
            configureAudioSession()
            isPlaying = true
        }

        if let player = players[channel] {
            player.volume = effectivePlayerVolume(for: channel)
            if !player.isPlaying {
                player.play()
            }
        } else {
            ensureChannelPlaying(channel)
        }
    }

    public var hasCustomAudio: Bool {
        customAudioURL != nil
    }

    public var customAudioURL: URL? {
        guard let name = defaults.string(forKey: Self.customFilenameKey) else { return nil }
        let url = Self.soundsDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var hasActiveVolume: Bool {
        WallsFlowSoundChannel.allCases.contains { channel in
            if channel == .custom && !hasCustomAudio { return false }
            return (volumes[channel] ?? 0) > 0.01
        }
    }

    public func isCached(_ channel: WallsFlowSoundChannel) -> Bool {
        cachedChannels.contains(channel)
    }

    public func isDownloading(_ channel: WallsFlowSoundChannel) -> Bool {
        downloadingChannels.contains(channel)
    }

    public func togglePlay() {
        if isPlaying {
            stop()
        } else {
            if !hasActiveVolume {
                volumes[.rain] = rememberedVolumes[.rain] ?? 0.60
            }
            start()
        }
    }

    public func start() {
        lastError = nil
        configureAudioSession()
        isPlaying = true

        for channel in WallsFlowSoundChannel.allCases {
            if channel == .custom && !hasCustomAudio { continue }
            if (volumes[channel] ?? 0) > 0.01 {
                ensureChannelPlaying(channel)
            }
        }
    }

    public func stop() {
        for task in downloadTasks.values {
            task.cancel()
        }
        downloadTasks.removeAll()
        downloadingChannels.removeAll()

        for player in players.values {
            player.stop()
        }
        players.removeAll()
        isPlaying = false
        deactivateAudioSession()
    }

    public func importCustomAudio(from sourceURL: URL) {
        lastError = nil
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let ext = sourceURL.pathExtension.lowercased()
        let supported: Set<String> = ["mp3", "m4a", "wav", "aac", "aif", "aiff", "caf"]
        guard supported.contains(ext) else {
            lastError = "仅支持导入 MP3 / M4A / WAV / AAC 音频文件。"
            return
        }

        let fm = FileManager.default
        let dir = Self.soundsDirectory
        let targetName = "custom-ambient-\(Int(Date().timeIntervalSince1970)).\(ext)"
        let targetURL = dir.appendingPathComponent(targetName)

        do {
            if let old = defaults.string(forKey: Self.customFilenameKey) {
                try? fm.removeItem(at: dir.appendingPathComponent(old))
            }
            try fm.copyItem(at: sourceURL, to: targetURL)
            defaults.set(targetName, forKey: Self.customFilenameKey)
            let title = sourceURL.deletingPathExtension().lastPathComponent
            defaults.set(title, forKey: Self.customTitleKey)
            customTrackName = title
            refreshCachedState()

            stopChannelPlayer(.custom)
            let customVol = max(0.30, rememberedVolumes[.custom] ?? 0.68)
            volumes[.custom] = customVol
            rememberedVolumes[.custom] = customVol
            selectedPreset = nil
            if !isPlaying {
                start()
            } else {
                ensureChannelPlaying(.custom)
            }
        } catch {
            lastError = "导入本地音频失败：\(error.localizedDescription)"
        }
    }

    public func removeCustomAudio() {
        stopChannelPlayer(.custom)
        if let old = defaults.string(forKey: Self.customFilenameKey) {
            try? FileManager.default.removeItem(at: Self.soundsDirectory.appendingPathComponent(old))
        }
        defaults.removeObject(forKey: Self.customFilenameKey)
        defaults.removeObject(forKey: Self.customTitleKey)
        customTrackName = nil
        volumes[.custom] = 0
        refreshCachedState()
        if isPlaying && !hasActiveVolume {
            isPlaying = false
        }
    }

    // MARK: - Playback & Silent Caching

    private func stopChannelPlayer(_ channel: WallsFlowSoundChannel) {
        players[channel]?.stop()
        players.removeValue(forKey: channel)
        downloadTasks[channel]?.cancel()
        downloadTasks.removeValue(forKey: channel)
        downloadingChannels.remove(channel)
    }

    private func localFileURL(for channel: WallsFlowSoundChannel) -> URL? {
        if channel == .custom {
            return customAudioURL
        }
        return Self.soundsDirectory.appendingPathComponent("\(channel.rawValue).mp3")
    }

    private func refreshCachedState() {
        var next = Set<WallsFlowSoundChannel>()
        for channel in WallsFlowSoundChannel.allCases {
            if let url = localFileURL(for: channel), FileManager.default.fileExists(atPath: url.path) {
                next.insert(channel)
            }
        }
        cachedChannels = next
    }

    private func configureAudioSession() {
        #if !targetEnvironment(macCatalyst)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        #endif
    }

    private func deactivateAudioSession() {
        #if !targetEnvironment(macCatalyst)
        guard players.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }

    private func ensureChannelPlaying(_ channel: WallsFlowSoundChannel) {
        guard isPlaying, (volumes[channel] ?? 0) > 0.01 else { return }
        guard let targetURL = localFileURL(for: channel) else { return }

        if FileManager.default.fileExists(atPath: targetURL.path) {
            startPlayer(for: channel, url: targetURL)
            return
        }

        guard downloadTasks[channel] == nil else { return }
        let candidates = channel.remoteCandidateURLs
        guard !candidates.isEmpty else { return }

        downloadingChannels.insert(channel)
        downloadTasks[channel] = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.downloadingChannels.remove(channel)
                self.downloadTasks.removeValue(forKey: channel)
            }

            let downloaded = await Self.fetchAudioFile(from: candidates, destination: targetURL)
            guard !Task.isCancelled else { return }

            if downloaded {
                self.refreshCachedState()
                if self.isPlaying, (self.volumes[channel] ?? 0) > 0.01 {
                    self.startPlayer(for: channel, url: targetURL)
                }
            } else {
                self.lastError = "未能下载「\(channel.displayName)」音源，请检查网络或导入本地音频。"
                if self.players.isEmpty && self.downloadingChannels.isEmpty {
                    self.isPlaying = false
                }
            }
        }
    }

    private func startPlayer(for channel: WallsFlowSoundChannel, url: URL) {
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            player.volume = effectivePlayerVolume(for: channel)
            player.prepareToPlay()
            player.play()
            players[channel] = player
            lastError = nil
        } catch {
            if channel != .custom {
                try? FileManager.default.removeItem(at: url)
                refreshCachedState()
            }
            lastError = "播放「\(channel.displayName)」失败：\(error.localizedDescription)"
        }
    }

    private nonisolated static func fetchAudioFile(from urls: [URL], destination: URL) async -> Bool {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        for url in urls {
            if Task.isCancelled { return false }
            do {
                var request = URLRequest(url: url)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      data.count > 16_384 else {
                    continue
                }
                let dir = destination.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let tmp = dir.appendingPathComponent(".tmp-\(UUID().uuidString).mp3")
                try data.write(to: tmp, options: .atomic)
                if FileManager.default.fileExists(atPath: destination.path) {
                    try? FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: tmp, to: destination)
                return true
            } catch {
                continue
            }
        }
        return false
    }
}
