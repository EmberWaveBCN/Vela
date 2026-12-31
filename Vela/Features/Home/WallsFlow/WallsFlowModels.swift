//
//  WallsFlowModels.swift
//  Vela
//
//  Persistent state, media storage, and study/focus history for the WallsFlow
//  new-tab dashboard across iPhone, iPad, and macOS:
//  - Built-in "晨雾山林" live scene + local video/image wallpapers with aspect
//    ratio modes (smartFit / fill / fit)
//  - Four-season realistic physics effects (springRain, summerDrops,
//    autumnLeaves, winterSnow)
//  - Light / Dark / Follow-App glass appearance modes
//  - Independent top-corner icon visibility (music, notes, bookmarks)
//  - Persistent Pomodoro focus session logs and daily/weekly study statistics
//

import Foundation
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

public enum WallsFlowWallpaperKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case mistyForest
    case customVideo
    case customImage

    public var id: String { rawValue }

    public static var builtInScenes: [WallsFlowWallpaperKind] {
        [.mistyForest]
    }

    public static let downloadMoreURL = URL(
        string: "https://wallsflow.com/?utm_source=wallsflow_extension&utm_medium=referral&utm_campaign=newtab&utm_content=download_more"
    )!

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "mistyForest"
        switch raw {
        case "customVideo":
            self = .customVideo
        case "customImage":
            self = .customImage
        default:
            self = .mistyForest
        }
    }

    public var displayName: String {
        switch self {
        case .mistyForest: return "晨雾山林"
        case .customVideo: return "本地视频"
        case .customImage: return "本地图片"
        }
    }

    public var subtitle: String {
        switch self {
        case .mistyForest: return "远山薄雾轻移，静谧自然"
        case .customVideo: return "循环动态视频"
        case .customImage: return "自定义高清图"
        }
    }

    public var previewColors: [Color] {
        switch self {
        case .mistyForest:
            return [
                Color(red: 0.06, green: 0.13, blue: 0.15),
                Color(red: 0.16, green: 0.33, blue: 0.32),
                Color(red: 0.44, green: 0.60, blue: 0.56)
            ]
        case .customVideo:
            return [Color(red: 0.12, green: 0.16, blue: 0.24), Color(red: 0.26, green: 0.38, blue: 0.56)]
        case .customImage:
            return [Color(red: 0.18, green: 0.18, blue: 0.22), Color(red: 0.36, green: 0.36, blue: 0.44)]
        }
    }
}

public enum WallsFlowWallpaperScaleMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case smartFit
    case fill
    case fit

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .smartFit: return "智能适配"
        case .fill: return "铺满屏幕"
        case .fit: return "完整显示"
        }
    }

    public var detail: String {
        switch self {
        case .smartFit: return "保留完整画面构图，边缘自动以同源柔化背景无缝衔接"
        case .fill: return "等比放大铺满全屏，边缘可能按屏幕比例适度裁切"
        case .fit: return "严格保持原始画面比例完整呈现，不裁切任何区域"
        }
    }
}

public enum WallsFlowAppearanceMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case followApp
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .followApp: return "跟随浏览器"
        case .light: return "浅色"
        case .dark: return "深色"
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
        case .frost: return Color(red: 0.34, green: 0.56, blue: 0.86)
        }
    }

    public var accentColor: Color {
        switch self {
        case .tide: return Color(red: 0.22, green: 0.84, blue: 0.78)
        case .ember: return Color(red: 1.00, green: 0.68, blue: 0.44)
        case .frost: return Color(red: 0.62, green: 0.82, blue: 1.00)
        }
    }

    public var surfaceTintOpacity: Double {
        switch self {
        case .tide: return 0.16
        case .ember: return 0.16
        case .frost: return 0.12
        }
    }
}

public enum WallsFlowParticleEffect: String, CaseIterable, Codable, Identifiable, Sendable {
    case none
    case springRain
    case summerDrops
    case autumnLeaves
    case winterSnow

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "winterSnow"
        switch raw {
        case "none", "fireflies":
            self = .none
        case "springRain", "rain":
            self = .springRain
        case "summerDrops":
            self = .summerDrops
        case "autumnLeaves", "petals":
            self = .autumnLeaves
        case "winterSnow", "snow":
            self = .winterSnow
        default:
            self = .winterSnow
        }
    }

    public var displayName: String {
        switch self {
        case .none: return "关闭"
        case .springRain: return "春 · 春风花雨"
        case .summerDrops: return "夏 · 盛夏雨滴"
        case .autumnLeaves: return "秋 · 秋风红枫"
        case .winterSnow: return "冬 · 冬日飘雪"
        }
    }

    public var shortSeasonName: String {
        switch self {
        case .none: return "关闭"
        case .springRain: return "春雨"
        case .summerDrops: return "夏滴"
        case .autumnLeaves: return "秋枫"
        case .winterSnow: return "冬雪"
        }
    }

    public var subtitle: String {
        switch self {
        case .none: return "不显示季节环境特效"
        case .springRain: return "微风樱花瓣伴春风细雨飘落，碰撞激起涟漪并可划过拨开"
        case .summerDrops: return "玻璃微雾凝结与折射水珠滑落聚并，划过如雨刮擦出清晰视窗"
        case .autumnLeaves: return "红枫银杏叶 3D 翻飞并真实单叶叠落堆积，划过可扫叶旋舞"
        case .winterSnow: return "真实轮廓蓬松积雪与斜坡滑落雪崩，侧栏推雪且可清扫飞溅"
        }
    }

    public var symbolName: String {
        switch self {
        case .none: return "nosign"
        case .springRain: return "cloud.drizzle.fill"
        case .summerDrops: return "drop.fill"
        case .autumnLeaves: return "leaf.fill"
        case .winterSnow: return "snowflake"
        }
    }

    public var supportsManualClear: Bool {
        self == .summerDrops || self == .autumnLeaves || self == .winterSnow
    }

    public var clearActionLabel: String {
        switch self {
        case .summerDrops: return "一键擦净玻璃水珠"
        case .autumnLeaves: return "清扫当前堆积落叶"
        case .winterSnow: return "清扫当前积雪"
        case .springRain, .none: return "重置特效"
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

public struct WallsFlowQuickNoteItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var content: String
    public var isPinned: Bool
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        title: String = "",
        content: String = "",
        isPinned: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.isPinned = isPinned
        self.updatedAt = updatedAt
    }

    public var displayTitle: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty { return trimmedTitle }
        let firstLine = content
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
        if !firstLine.isEmpty {
            return String(firstLine.prefix(14))
        }
        return "新便签"
    }
}

public struct WallsFlowFocusSessionRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var startedAt: Date
    public var completedAt: Date
    public var durationMinutes: Int
    public var presetName: String
    public var taskTitle: String
    public var isFocusSession: Bool

    public init(
        id: String = UUID().uuidString,
        startedAt: Date,
        completedAt: Date = Date(),
        durationMinutes: Int,
        presetName: String,
        taskTitle: String = "",
        isFocusSession: Bool = true
    ) {
        self.id = id
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.durationMinutes = max(1, durationMinutes)
        self.presetName = presetName
        self.taskTitle = taskTitle
        self.isFocusSession = isFocusSession
    }
}

public struct WallsFlowPreferences: Codable, Equatable, Sendable {
    public var useWallsFlowHome: Bool = true
    public var wallpaper: WallsFlowWallpaperKind = .mistyForest
    public var wallpaperScaleMode: WallsFlowWallpaperScaleMode = .smartFit
    public var appearanceMode: WallsFlowAppearanceMode = .followApp
    public var customVideoFilename: String? = nil
    public var customImageFilename: String? = nil
    public var rotationInterval: WallsFlowRotationInterval = .off
    public var dimOpacity: Double = 0.14
    public var blurRadius: Double = 0.0
    public var isAnimationPaused: Bool = false
    public var particleEffect: WallsFlowParticleEffect = .winterSnow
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
    public var showsMusicButton: Bool = true
    public var showsNotesButton: Bool = true
    public var showsBookmarkButton: Bool = true
    public var showsTopCornerTools: Bool = true
    public var showsWidgets: Bool = true
    public var dailyMessage: String = ""
    public var todos: [WallsFlowTodoItem] = []
    public var quickNote: String = ""
    public var quickNotes: [WallsFlowQuickNoteItem] = []
    public var focusHistory: [WallsFlowFocusSessionRecord] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        useWallsFlowHome = try c.decodeIfPresent(Bool.self, forKey: .useWallsFlowHome) ?? true
        wallpaper = try c.decodeIfPresent(WallsFlowWallpaperKind.self, forKey: .wallpaper) ?? .mistyForest
        wallpaperScaleMode = try c.decodeIfPresent(WallsFlowWallpaperScaleMode.self, forKey: .wallpaperScaleMode) ?? .smartFit
        appearanceMode = try c.decodeIfPresent(WallsFlowAppearanceMode.self, forKey: .appearanceMode) ?? .followApp
        customVideoFilename = try c.decodeIfPresent(String.self, forKey: .customVideoFilename)
        customImageFilename = try c.decodeIfPresent(String.self, forKey: .customImageFilename)
        rotationInterval = try c.decodeIfPresent(WallsFlowRotationInterval.self, forKey: .rotationInterval) ?? .off
        dimOpacity = try c.decodeIfPresent(Double.self, forKey: .dimOpacity) ?? 0.14
        blurRadius = try c.decodeIfPresent(Double.self, forKey: .blurRadius) ?? 0.0
        isAnimationPaused = try c.decodeIfPresent(Bool.self, forKey: .isAnimationPaused) ?? false
        particleEffect = try c.decodeIfPresent(WallsFlowParticleEffect.self, forKey: .particleEffect) ?? .winterSnow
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
        let legacyTopTools = try c.decodeIfPresent(Bool.self, forKey: .showsTopCornerTools) ?? true
        showsTopCornerTools = legacyTopTools
        showsMusicButton = try c.decodeIfPresent(Bool.self, forKey: .showsMusicButton) ?? legacyTopTools
        showsNotesButton = try c.decodeIfPresent(Bool.self, forKey: .showsNotesButton) ?? legacyTopTools
        showsBookmarkButton = try c.decodeIfPresent(Bool.self, forKey: .showsBookmarkButton) ?? legacyTopTools
        showsWidgets = try c.decodeIfPresent(Bool.self, forKey: .showsWidgets) ?? true
        dailyMessage = try c.decodeIfPresent(String.self, forKey: .dailyMessage) ?? ""
        todos = try c.decodeIfPresent([WallsFlowTodoItem].self, forKey: .todos) ?? []
        quickNote = try c.decodeIfPresent(String.self, forKey: .quickNote) ?? ""
        let decodedNotes = try c.decodeIfPresent([WallsFlowQuickNoteItem].self, forKey: .quickNotes) ?? []
        if decodedNotes.isEmpty && !quickNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            quickNotes = [WallsFlowQuickNoteItem(title: "快捷便签", content: quickNote, isPinned: true)]
        } else {
            quickNotes = decodedNotes
        }
        focusHistory = try c.decodeIfPresent([WallsFlowFocusSessionRecord].self, forKey: .focusHistory) ?? []
    }
}

@MainActor
@Observable
public final class WallsFlowStore {
    public static let shared = WallsFlowStore()

    private static let storageKey = "org.vela.browser.mac.wallsflow.preferences"

    public var preferences: WallsFlowPreferences {
        didSet { schedulePersist() }
    }

    public private(set) var mediaRevision: Int = 0
    public private(set) var accumulationResetToken: Int = 0
    public var lastImportError: String? = nil

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let encoder = JSONEncoder()
    @ObservationIgnored private let decoder = JSONDecoder()
    @ObservationIgnored private var persistTask: Task<Void, Never>?
    @ObservationIgnored private var lifecycleObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var cachedCustomVideoURL: URL? = nil
    @ObservationIgnored private var cachedCustomImageURL: URL? = nil

    private static let isRunningUnitTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private static let cachedMediaDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Vela/WallsFlow", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? decoder.decode(WallsFlowPreferences.self, from: data) {
            self.preferences = decoded
        } else {
            self.preferences = WallsFlowPreferences()
        }
        refreshResolvedMediaURLs()

        if !Self.isRunningUnitTests {
            let center = NotificationCenter.default
            let flushNames: [Notification.Name] = [
                UIApplication.willResignActiveNotification,
                UIApplication.didEnterBackgroundNotification,
                UIApplication.willTerminateNotification
            ]
            for name in flushNames {
                let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.flushPersistence()
                    }
                }
                lifecycleObservers.append(token)
            }
        }
    }

    deinit {
        for token in lifecycleObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func schedulePersist() {
        if Self.isRunningUnitTests {
            persistNow()
            return
        }
        persistTask?.cancel()
        persistTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self else { return }
            self.persistTask = nil
            self.persistNow()
        }
    }

    public func flushPersistence() {
        guard persistTask != nil else { return }
        persistTask?.cancel()
        persistTask = nil
        persistNow()
    }

    private func persistNow() {
        if let data = try? encoder.encode(preferences) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    private func refreshResolvedMediaURLs() {
        let dir = Self.cachedMediaDirectory
        if let videoName = preferences.customVideoFilename {
            let url = dir.appendingPathComponent(videoName)
            cachedCustomVideoURL = FileManager.default.fileExists(atPath: url.path) ? url : nil
        } else {
            cachedCustomVideoURL = nil
        }
        if let imageName = preferences.customImageFilename {
            let url = dir.appendingPathComponent(imageName)
            cachedCustomImageURL = FileManager.default.fileExists(atPath: url.path) ? url : nil
        } else {
            cachedCustomImageURL = nil
        }
    }

    public func clearAccumulation() {
        accumulationResetToken &+= 1
    }

    public func advanceWallpaperIfRotating() {
        var candidates: [WallsFlowWallpaperKind] = [.mistyForest]
        if customVideoURL != nil { candidates.append(.customVideo) }
        if customImageURL != nil { candidates.append(.customImage) }
        guard candidates.count > 1,
              let idx = candidates.firstIndex(of: preferences.wallpaper) else {
            preferences.wallpaper = .mistyForest
            return
        }
        preferences.wallpaper = candidates[(idx + 1) % candidates.count]
    }

    public static var mediaDirectory: URL {
        cachedMediaDirectory
    }

    public var customVideoURL: URL? {
        cachedCustomVideoURL
    }

    public var customImageURL: URL? {
        cachedCustomImageURL
    }

    public func removeCustomVideo() {
        if let old = preferences.customVideoFilename {
            try? FileManager.default.removeItem(at: Self.mediaDirectory.appendingPathComponent(old))
        }
        preferences.customVideoFilename = nil
        cachedCustomVideoURL = nil
        if preferences.wallpaper == .customVideo {
            preferences.wallpaper = .mistyForest
        }
        mediaRevision &+= 1
    }

    public func removeCustomImage() {
        if let old = preferences.customImageFilename {
            try? FileManager.default.removeItem(at: Self.mediaDirectory.appendingPathComponent(old))
        }
        preferences.customImageFilename = nil
        cachedCustomImageURL = nil
        if preferences.wallpaper == .customImage {
            preferences.wallpaper = .mistyForest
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
            refreshResolvedMediaURLs()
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
            refreshResolvedMediaURLs()
            mediaRevision &+= 1
        } catch {
            lastImportError = "保存相册图片失败：\(error.localizedDescription)"
        }
    }

    // MARK: - To-Do Operations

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

    // MARK: - Multi-Note Quick Notes Operations

    public var sortedQuickNotes: [WallsFlowQuickNoteItem] {
        preferences.quickNotes.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    @discardableResult
    public func ensureInitialQuickNote() -> WallsFlowQuickNoteItem {
        if let existing = sortedQuickNotes.first {
            return existing
        }
        let seed = WallsFlowQuickNoteItem(
            title: "",
            content: preferences.quickNote,
            isPinned: false,
            updatedAt: Date()
        )
        preferences.quickNotes = [seed]
        return seed
    }

    @discardableResult
    public func createQuickNote(title: String = "", content: String = "") -> WallsFlowQuickNoteItem {
        let note = WallsFlowQuickNoteItem(title: title, content: content, isPinned: false, updatedAt: Date())
        preferences.quickNotes.insert(note, at: 0)
        syncLegacyQuickNote()
        return note
    }

    public func updateQuickNote(id: String, title: String, content: String) {
        if let idx = preferences.quickNotes.firstIndex(where: { $0.id == id }) {
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if preferences.quickNotes[idx].title == trimmedTitle && preferences.quickNotes[idx].content == content {
                return
            }
            preferences.quickNotes[idx].title = trimmedTitle
            preferences.quickNotes[idx].content = content
            preferences.quickNotes[idx].updatedAt = Date()
        } else {
            let note = WallsFlowQuickNoteItem(
                id: id,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                content: content,
                isPinned: false,
                updatedAt: Date()
            )
            preferences.quickNotes.insert(note, at: 0)
        }
        syncLegacyQuickNote()
    }

    public func togglePinQuickNote(id: String) {
        guard let idx = preferences.quickNotes.firstIndex(where: { $0.id == id }) else { return }
        preferences.quickNotes[idx].isPinned.toggle()
        preferences.quickNotes[idx].updatedAt = Date()
        syncLegacyQuickNote()
    }

    public func removeQuickNote(id: String) {
        preferences.quickNotes.removeAll { $0.id == id }
        syncLegacyQuickNote()
    }

    private func syncLegacyQuickNote() {
        preferences.quickNote = sortedQuickNotes.first?.content ?? ""
    }

    // MARK: - Study / Focus Session History & Analytics

    public func recordFocusSession(_ record: WallsFlowFocusSessionRecord) {
        preferences.focusHistory.insert(record, at: 0)
        if preferences.focusHistory.count > 200 {
            preferences.focusHistory.removeLast(preferences.focusHistory.count - 200)
        }
    }

    public func removeFocusSession(id: String) {
        preferences.focusHistory.removeAll { $0.id == id }
    }

    public func clearFocusHistory() {
        preferences.focusHistory.removeAll()
    }

    public var todayFocusMinutes: Int {
        let cal = Calendar.current
        return preferences.focusHistory
            .filter { $0.isFocusSession && cal.isDateInToday($0.completedAt) }
            .reduce(0) { $0 + $1.durationMinutes }
    }

    public var weekFocusMinutes: Int {
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date())) ?? Date()
        return preferences.focusHistory
            .filter { $0.isFocusSession && $0.completedAt >= cutoff }
            .reduce(0) { $0 + $1.durationMinutes }
    }

    public var totalFocusMinutes: Int {
        preferences.focusHistory
            .filter(\.isFocusSession)
            .reduce(0) { $0 + $1.durationMinutes }
    }

    public var currentStudyStreakDays: Int {
        let cal = Calendar.current
        let activeDays = Set(
            preferences.focusHistory
                .filter(\.isFocusSession)
                .map { cal.startOfDay(for: $0.completedAt) }
        )
        guard !activeDays.isEmpty else { return 0 }
        var day = cal.startOfDay(for: Date())
        if !activeDays.contains(day),
           let yesterday = cal.date(byAdding: .day, value: -1, to: day),
           activeDays.contains(yesterday) {
            day = yesterday
        }
        var streak = 0
        while activeDays.contains(day) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return streak
    }

    public struct DailyStudyBucket: Identifiable, Equatable {
        public let id: String
        public let label: String
        public let minutes: Int
        public let isToday: Bool
    }

    public func last7DaysStudyBuckets() -> [DailyStudyBucket] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "E"

        return (0..<7).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: todayStart),
                  let nextDay = cal.date(byAdding: .day, value: 1, to: day) else {
                return nil
            }
            let mins = preferences.focusHistory
                .filter { $0.isFocusSession && $0.completedAt >= day && $0.completedAt < nextDay }
                .reduce(0) { $0 + $1.durationMinutes }
            let rawLabel = offset == 0 ? "今天" : formatter.string(from: day).replacingOccurrences(of: "周", with: "")
            return DailyStudyBucket(
                id: "\(offset)-\(day.timeIntervalSince1970)",
                label: rawLabel,
                minutes: mins,
                isToday: offset == 0
            )
        }
    }
}
