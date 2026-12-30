//
//  WallsFlowModels.swift
//  Vela
//
//  Persistent state and media storage for the WallsFlow-inspired new-tab
//  dashboard across iPhone, iPad, and macOS: live scenes (including Black Hole),
//  local video/image wallpapers, auto-rotation, physics particle effects with
//  accumulation, weather widget, glass palettes, daily mantra, and to-dos.
//

import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

public enum WallsFlowWallpaperKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case blackHole
    case aurora
    case tide
    case ember
    case starfield
    case mistyForest
    case sakura
    case customVideo
    case customImage

    public var id: String { rawValue }

    public static var builtInScenes: [WallsFlowWallpaperKind] {
        [.blackHole, .aurora, .tide, .ember, .starfield, .mistyForest, .sakura]
    }

    public var displayName: String {
        switch self {
        case .blackHole: return "深空黑洞"
        case .aurora: return "极光流光"
        case .tide: return "潮汐微光"
        case .ember: return "晚霞余晖"
        case .starfield: return "深空星轨"
        case .mistyForest: return "晨雾山林"
        case .sakura: return "落樱微风"
        case .customVideo: return "本地视频"
        case .customImage: return "本地图片"
        }
    }

    public var subtitle: String {
        switch self {
        case .blackHole: return "星环吸积盘流光"
        case .aurora: return "极夜流光幕布"
        case .tide: return "深海青蓝波纹"
        case .ember: return "暖橘暮光云海"
        case .starfield: return "星云视差漫游"
        case .mistyForest: return "远山薄雾轻移"
        case .sakura: return "柔粉微风花瓣"
        case .customVideo: return "循环动态视频"
        case .customImage: return "自定义高清图"
        }
    }

    public var previewColors: [Color] {
        switch self {
        case .blackHole:
            return [Color(red: 0.02, green: 0.03, blue: 0.06), Color(red: 0.16, green: 0.28, blue: 0.36), Color(red: 0.56, green: 0.38, blue: 0.30)]
        case .aurora:
            return [Color(red: 0.04, green: 0.08, blue: 0.17), Color(red: 0.08, green: 0.54, blue: 0.52), Color(red: 0.34, green: 0.22, blue: 0.62)]
        case .tide:
            return [Color(red: 0.03, green: 0.12, blue: 0.20), Color(red: 0.06, green: 0.38, blue: 0.52), Color(red: 0.16, green: 0.62, blue: 0.68)]
        case .ember:
            return [Color(red: 0.16, green: 0.08, blue: 0.14), Color(red: 0.72, green: 0.28, blue: 0.22), Color(red: 0.94, green: 0.58, blue: 0.30)]
        case .starfield:
            return [Color(red: 0.03, green: 0.04, blue: 0.10), Color(red: 0.11, green: 0.12, blue: 0.28), Color(red: 0.24, green: 0.18, blue: 0.42)]
        case .mistyForest:
            return [Color(red: 0.07, green: 0.14, blue: 0.14), Color(red: 0.16, green: 0.32, blue: 0.30), Color(red: 0.44, green: 0.58, blue: 0.55)]
        case .sakura:
            return [Color(red: 0.18, green: 0.11, blue: 0.22), Color(red: 0.58, green: 0.30, blue: 0.44), Color(red: 0.95, green: 0.70, blue: 0.76)]
        case .customVideo:
            return [Color(red: 0.12, green: 0.16, blue: 0.24), Color(red: 0.26, green: 0.38, blue: 0.56)]
        case .customImage:
            return [Color(red: 0.18, green: 0.18, blue: 0.22), Color(red: 0.36, green: 0.36, blue: 0.44)]
        }
    }
}

public enum WallsFlowRotationInterval: String, CaseIterable, Codable, Identifiable, Sendable {
    case off
    case fiveMinutes
    case fifteenMinutes
    case thirtyMinutes
    case oneHour

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "关闭"
        case .fiveMinutes: return "5分"
        case .fifteenMinutes: return "15分"
        case .thirtyMinutes: return "30分"
        case .oneHour: return "1时"
        }
    }

    public var seconds: TimeInterval? {
        switch self {
        case .off: return nil
        case .fiveMinutes: return 300
        case .fifteenMinutes: return 900
        case .thirtyMinutes: return 1800
        case .oneHour: return 3600
        }
    }
}

public enum WallsFlowGlassPalette: String, CaseIterable, Codable, Identifiable, Sendable {
    case tide
    case ember
    case frost

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tide: return "潮汐 Tide"
        case .ember: return "余晖 Ember"
        case .frost: return "冰霜 Frost"
        }
    }

    public var tintColor: Color {
        switch self {
        case .tide: return Color(red: 0.08, green: 0.64, blue: 0.62)
        case .ember: return Color(red: 0.88, green: 0.46, blue: 0.28)
        case .frost: return Color.white
        }
    }

    public var accentColor: Color {
        switch self {
        case .tide: return Color(red: 0.22, green: 0.84, blue: 0.78)
        case .ember: return Color(red: 1.00, green: 0.68, blue: 0.44)
        case .frost: return Color.white
        }
    }

    public var surfaceTintOpacity: Double {
        switch self {
        case .tide: return 0.16
        case .ember: return 0.16
        case .frost: return 0.10
        }
    }
}

public enum WallsFlowParticleEffect: String, CaseIterable, Codable, Identifiable, Sendable {
    case none
    case snow
    case petals
    case rain
    case fireflies

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "关闭"
        case .snow: return "冬日飘雪"
        case .petals: return "落樱堆积"
        case .rain: return "轻柔细雨"
        case .fireflies: return "微光萤火"
        }
    }

    public var subtitle: String {
        switch self {
        case .none: return "不显示环境微粒"
        case .snow: return "支持底部与控件顶部物理积雪"
        case .petals: return "花瓣随风飘落并在底部堆积"
        case .rain: return "雨滴落在控件与底部产生溅射"
        case .fireflies: return "柔和光点随微风缓动闪烁"
        }
    }

    public var symbolName: String {
        switch self {
        case .none: return "nosign"
        case .snow: return "snowflake"
        case .petals: return "leaf.fill"
        case .rain: return "cloud.drizzle"
        case .fireflies: return "sparkles"
        }
    }
}

public struct WallsFlowTodoItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var text: String
    public var isCompleted: Bool
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        text: String,
        isCompleted: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.isCompleted = isCompleted
        self.createdAt = createdAt
    }
}

public struct WallsFlowPreferences: Codable, Equatable, Sendable {
    public var useWallsFlowHome: Bool = true
    public var wallpaper: WallsFlowWallpaperKind = .blackHole
    public var customVideoFilename: String? = nil
    public var customImageFilename: String? = nil
    public var rotationInterval: WallsFlowRotationInterval = .off
    public var dimOpacity: Double = 0.16
    public var blurRadius: Double = 0.0
    public var isAnimationPaused: Bool = false
    public var particleEffect: WallsFlowParticleEffect = .snow
    public var particleIntensity: Double = 0.65
    public var glassPalette: WallsFlowGlassPalette = .tide
    public var showsClock: Bool = true
    public var showsSeconds: Bool = false
    public var uses24HourClock: Bool = true
    public var showsWeather: Bool = true
    public var weatherCity: String = "北京"
    public var showsGreeting: Bool = true
    public var showsSearchBar: Bool = true
    public var showsShortcuts: Bool = true
    public var showsPomodoroDial: Bool = true
    public var showsTopCornerTools: Bool = true
    public var showsWidgets: Bool = true
    public var dailyMessage: String = ""
    public var todos: [WallsFlowTodoItem] = []
    public var quickNote: String = ""

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        useWallsFlowHome = try c.decodeIfPresent(Bool.self, forKey: .useWallsFlowHome) ?? true
        wallpaper = try c.decodeIfPresent(WallsFlowWallpaperKind.self, forKey: .wallpaper) ?? .blackHole
        customVideoFilename = try c.decodeIfPresent(String.self, forKey: .customVideoFilename)
        customImageFilename = try c.decodeIfPresent(String.self, forKey: .customImageFilename)
        rotationInterval = try c.decodeIfPresent(WallsFlowRotationInterval.self, forKey: .rotationInterval) ?? .off
        dimOpacity = try c.decodeIfPresent(Double.self, forKey: .dimOpacity) ?? 0.16
        blurRadius = try c.decodeIfPresent(Double.self, forKey: .blurRadius) ?? 0.0
        isAnimationPaused = try c.decodeIfPresent(Bool.self, forKey: .isAnimationPaused) ?? false
        particleEffect = try c.decodeIfPresent(WallsFlowParticleEffect.self, forKey: .particleEffect) ?? .snow
        particleIntensity = try c.decodeIfPresent(Double.self, forKey: .particleIntensity) ?? 0.65
        glassPalette = try c.decodeIfPresent(WallsFlowGlassPalette.self, forKey: .glassPalette) ?? .tide
        showsClock = try c.decodeIfPresent(Bool.self, forKey: .showsClock) ?? true
        showsSeconds = try c.decodeIfPresent(Bool.self, forKey: .showsSeconds) ?? false
        uses24HourClock = try c.decodeIfPresent(Bool.self, forKey: .uses24HourClock) ?? true
        showsWeather = try c.decodeIfPresent(Bool.self, forKey: .showsWeather) ?? true
        weatherCity = try c.decodeIfPresent(String.self, forKey: .weatherCity) ?? "北京"
        showsGreeting = try c.decodeIfPresent(Bool.self, forKey: .showsGreeting) ?? true
        showsSearchBar = try c.decodeIfPresent(Bool.self, forKey: .showsSearchBar) ?? true
        showsShortcuts = try c.decodeIfPresent(Bool.self, forKey: .showsShortcuts) ?? true
        showsPomodoroDial = try c.decodeIfPresent(Bool.self, forKey: .showsPomodoroDial) ?? true
        showsTopCornerTools = try c.decodeIfPresent(Bool.self, forKey: .showsTopCornerTools) ?? true
        showsWidgets = try c.decodeIfPresent(Bool.self, forKey: .showsWidgets) ?? true
        dailyMessage = try c.decodeIfPresent(String.self, forKey: .dailyMessage) ?? ""
        todos = try c.decodeIfPresent([WallsFlowTodoItem].self, forKey: .todos) ?? []
        quickNote = try c.decodeIfPresent(String.self, forKey: .quickNote) ?? ""
    }
}

@MainActor
@Observable
public final class WallsFlowStore {
    public static let shared = WallsFlowStore()

    private static let storageKey = "org.vela.browser.mac.wallsflow.preferences"

    public var preferences: WallsFlowPreferences {
        didSet { persist() }
    }

    /// Monotonically incremented whenever a custom video/image file is replaced on disk.
    public private(set) var mediaRevision: Int = 0
    /// Monotonically incremented when the user clicks "清扫积雪/堆积".
    public private(set) var accumulationResetToken: Int = 0
    public var lastImportError: String? = nil

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? decoder.decode(WallsFlowPreferences.self, from: data) {
            self.preferences = decoded
        } else {
            self.preferences = WallsFlowPreferences()
        }
    }

    private func persist() {
        if let data = try? encoder.encode(preferences) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    public func clearAccumulation() {
        accumulationResetToken &+= 1
    }

    public func advanceWallpaperIfRotating() {
        let scenes = WallsFlowWallpaperKind.builtInScenes
        guard let currentIndex = scenes.firstIndex(of: preferences.wallpaper) else {
            preferences.wallpaper = scenes.first ?? .blackHole
            return
        }
        preferences.wallpaper = scenes[(currentIndex + 1) % scenes.count]
    }

    public static var mediaDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Vela/WallsFlow", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public var customVideoURL: URL? {
        guard let name = preferences.customVideoFilename else { return nil }
        let url = Self.mediaDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var customImageURL: URL? {
        guard let name = preferences.customImageFilename else { return nil }
        let url = Self.mediaDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func removeCustomVideo() {
        if let old = preferences.customVideoFilename {
            try? FileManager.default.removeItem(at: Self.mediaDirectory.appendingPathComponent(old))
        }
        preferences.customVideoFilename = nil
        if preferences.wallpaper == .customVideo {
            preferences.wallpaper = .blackHole
        }
        mediaRevision &+= 1
    }

    public func removeCustomImage() {
        if let old = preferences.customImageFilename {
            try? FileManager.default.removeItem(at: Self.mediaDirectory.appendingPathComponent(old))
        }
        preferences.customImageFilename = nil
        if preferences.wallpaper == .customImage {
            preferences.wallpaper = .blackHole
        }
        mediaRevision &+= 1
    }

    public func importMedia(from sourceURL: URL) {
        lastImportError = nil
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let ext = sourceURL.pathExtension.lowercased()
        let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
        let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "bmp", "tiff"]

        let isVideo = videoExtensions.contains(ext)
        let isImage = imageExtensions.contains(ext)

        guard isVideo || isImage else {
            lastImportError = "仅支持导入 MP4/MOV/M4V 视频或 JPG/PNG/HEIC/WebP 图片。"
            return
        }

        let fileManager = FileManager.default
        let dir = Self.mediaDirectory
        let targetName = isVideo
            ? "custom-wallpaper-\(Int(Date().timeIntervalSince1970)).\(ext)"
            : "custom-image-\(Int(Date().timeIntervalSince1970)).\(ext)"
        let targetURL = dir.appendingPathComponent(targetName)

        do {
            if fileManager.fileExists(atPath: targetURL.path) {
                try fileManager.removeItem(at: targetURL)
            }
            try fileManager.copyItem(at: sourceURL, to: targetURL)

            if isVideo {
                if let old = preferences.customVideoFilename, old != targetName {
                    try? fileManager.removeItem(at: dir.appendingPathComponent(old))
                }
                preferences.customVideoFilename = targetName
                preferences.wallpaper = .customVideo
            } else {
                if let old = preferences.customImageFilename, old != targetName {
                    try? fileManager.removeItem(at: dir.appendingPathComponent(old))
                }
                preferences.customImageFilename = targetName
                preferences.wallpaper = .customImage
            }
            mediaRevision &+= 1
        } catch {
            lastImportError = "导入壁纸失败：\(error.localizedDescription)"
        }
    }

    public func importImageData(_ data: Data, fileExtension: String = "jpg") {
        lastImportError = nil
        let ext = fileExtension.lowercased().isEmpty ? "jpg" : fileExtension.lowercased()
        let fileManager = FileManager.default
        let dir = Self.mediaDirectory
        let targetName = "custom-image-\(Int(Date().timeIntervalSince1970)).\(ext)"
        let targetURL = dir.appendingPathComponent(targetName)

        do {
            try data.write(to: targetURL, options: .atomic)
            if let old = preferences.customImageFilename, old != targetName {
                try? fileManager.removeItem(at: dir.appendingPathComponent(old))
            }
            preferences.customImageFilename = targetName
            preferences.wallpaper = .customImage
            mediaRevision &+= 1
        } catch {
            lastImportError = "保存相册图片失败：\(error.localizedDescription)"
        }
    }

    public func addTodo(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        preferences.todos.insert(WallsFlowTodoItem(text: trimmed), at: 0)
    }

    public func toggleTodo(id: String) {
        guard let index = preferences.todos.firstIndex(where: { $0.id == id }) else { return }
        preferences.todos[index].isCompleted.toggle()
    }

    public func removeTodo(id: String) {
        preferences.todos.removeAll { $0.id == id }
    }

    public func clearCompletedTodos() {
        preferences.todos.removeAll { $0.isCompleted }
    }
}
