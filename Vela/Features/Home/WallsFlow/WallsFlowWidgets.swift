//
//  WallsFlowWidgets.swift
//  Vela
//
//  Authentic WallsFlow-inspired controls for iPhone, iPad, and macOS:
//  - On-canvas circular precision watch-dial Pomodoro timer (with 4 session dots
//    and 3 tiny circular reset / play-pause / next-phase icon buttons)
//  - Top-left icon popovers for Focus Soundscape Mixer & Notes/To-Do
//  - Right-edge collapsible sliding settings drawer (Wallpapers / Widgets / Settings)
//

import CoreTransferable
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - PhotosPicker Video Transferable

struct WallsFlowPickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("wallsflow-picked-\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: temp.path) {
                try? FileManager.default.removeItem(at: temp)
            }
            try FileManager.default.copyItem(at: received.file, to: temp)
            return WallsFlowPickedMovie(url: temp)
        }
    }
}

// MARK: - Adaptive Sheet (iPhone) / Popover (iPad & Mac) Presentation

struct WallsFlowAdaptivePanel<PanelContent: View>: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @Binding var isPresented: Bool
    let arrowEdge: Edge
    let detents: Set<PresentationDetent>
    @ViewBuilder let panelContent: () -> PanelContent

    func body(content: Content) -> some View {
        if horizontalSizeClass == .compact {
            content.sheet(isPresented: $isPresented) {
                panelContent()
                    .presentationDetents(detents)
                    .presentationDragIndicator(.visible)
            }
        } else {
            content.popover(isPresented: $isPresented, arrowEdge: arrowEdge) {
                panelContent()
            }
        }
    }
}

extension View {
    func wallsFlowPanel<PanelContent: View>(
        isPresented: Binding<Bool>,
        arrowEdge: Edge = .top,
        detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder content: @escaping () -> PanelContent
    ) -> some View {
        modifier(
            WallsFlowAdaptivePanel(
                isPresented: isPresented,
                arrowEdge: arrowEdge,
                detents: detents,
                panelContent: content
            )
        )
    }
}

// MARK: - Pomodoro Focus Timer Engine

@MainActor
@Observable
public final class WallsFlowFocusTimer {
    public static let shared = WallsFlowFocusTimer()

    public enum Preset: String, CaseIterable, Identifiable {
        case focus = "专注时间"
        case shortBreak = "短休"
        case longBreak = "长休"

        public var id: String { rawValue }
        public var minutes: Int {
            switch self {
            case .focus: return 25
            case .shortBreak: return 5
            case .longBreak: return 15
            }
        }

        public var next: Preset {
            switch self {
            case .focus: return .shortBreak
            case .shortBreak: return .longBreak
            case .longBreak: return .focus
            }
        }
    }

    public private(set) var activePreset: Preset = .focus
    public private(set) var totalSeconds: Int = 25 * 60
    public private(set) var remainingSeconds: Int = 25 * 60
    public private(set) var isRunning: Bool = false
    public private(set) var completedSessions: Int = 0

    @ObservationIgnored private var tickTask: Task<Void, Never>?

    public var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return 1.0 - (Double(remainingSeconds) / Double(totalSeconds))
    }

    public var formattedTime: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    public func selectPreset(_ preset: Preset) {
        pause()
        activePreset = preset
        totalSeconds = preset.minutes * 60
        remainingSeconds = totalSeconds
    }

    public func advancePreset() {
        selectPreset(activePreset.next)
    }

    public func setCustomMinutes(_ minutes: Int) {
        pause()
        let clamped = max(1, min(120, minutes))
        totalSeconds = clamped * 60
        remainingSeconds = totalSeconds
    }

    public func toggleRunning() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }

    public func start() {
        guard !isRunning else { return }
        if remainingSeconds <= 0 {
            remainingSeconds = totalSeconds
        }
        isRunning = true
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isRunning {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, self.isRunning else { break }
                if self.remainingSeconds > 0 {
                    self.remainingSeconds -= 1
                }
                if self.remainingSeconds == 0 {
                    self.isRunning = false
                    if self.activePreset == .focus {
                        self.completedSessions += 1
                    }
                    break
                }
            }
        }
    }

    public func pause() {
        isRunning = false
        tickTask?.cancel()
        tickTask = nil
    }

    public func reset() {
        pause()
        remainingSeconds = totalSeconds
    }
}

// MARK: - On-Canvas Circular Precision Dial Pomodoro Widget (WallsFlow Style)

struct WallsFlowPomodoroDial: View {
    let timer: WallsFlowFocusTimer
    let glassPalette: WallsFlowGlassPalette
    let compact: Bool

    private var dialSize: CGFloat { compact ? 96 : 116 }

    var body: some View {
        VStack(spacing: compact ? 8 : 10) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                Circle()
                    .fill(Color.black.opacity(0.46))
                Circle()
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)

                // Precision radial tick marks around the dial perimeter
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let outerR = min(size.width, size.height) * 0.455
                    let totalTicks = 48
                    let litTicks = Int((timer.progress * Double(totalTicks)).rounded())
                    for i in 0..<totalTicks {
                        let angle = (Double(i) / Double(totalTicks)) * .pi * 2 - .pi / 2
                        let isMajor = i % 12 == 0
                        let innerR = outerR - (isMajor ? 6.5 : 3.8)
                        var tick = Path()
                        tick.move(to: CGPoint(x: center.x + cos(angle) * innerR, y: center.y + sin(angle) * innerR))
                        tick.addLine(to: CGPoint(x: center.x + cos(angle) * outerR, y: center.y + sin(angle) * outerR))
                        let isLit = i < litTicks || (i == 0 && timer.isRunning)
                        let color: Color = isLit
                            ? glassPalette.accentColor
                            : Color.white.opacity(isMajor ? 0.55 : 0.24)
                        ctx.stroke(tick, with: .color(color), lineWidth: isMajor ? 1.5 : 1.0)
                    }
                }

                VStack(spacing: compact ? 2 : 3) {
                    // 4 Pomodoro round indicator dots
                    HStack(spacing: 4) {
                        ForEach(0..<4, id: \.self) { idx in
                            let filled = idx < (timer.completedSessions % 4)
                            Circle()
                                .fill(filled ? glassPalette.accentColor : Color.clear)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white.opacity(filled ? 0.9 : 0.42), lineWidth: 0.9)
                                )
                                .frame(width: 5.5, height: 5.5)
                        }
                    }

                    Text(timer.formattedTime)
                        .font(.system(size: compact ? 21 : 25, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)

                    Text(timer.activePreset.rawValue)
                        .font(.system(size: compact ? 9.5 : 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.70))
                }
            }
            .frame(width: dialSize, height: dialSize)
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)

            // 3 compact circular icon controls directly below dial
            HStack(spacing: 8) {
                dialControlButton(symbol: "arrow.counterclockwise", size: compact ? 26 : 30, help: "重置计时器") {
                    timer.reset()
                }
                dialControlButton(
                    symbol: timer.isRunning ? "pause.fill" : "play.fill",
                    size: compact ? 30 : 34,
                    highlighted: timer.isRunning,
                    help: timer.isRunning ? "暂停计时" : "开始专注"
                ) {
                    timer.toggleRunning()
                }
                dialControlButton(symbol: "forward.end.fill", size: compact ? 26 : 30, help: "切换专注 / 短休 / 长休") {
                    timer.advancePreset()
                }
            }
        }
    }

    private func dialControlButton(
        symbol: String,
        size: CGFloat,
        highlighted: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                    Circle()
                        .fill(highlighted ? glassPalette.tintColor.opacity(0.55) : Color.black.opacity(0.45))
                    Circle()
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8)
                }
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Ambient Soundscape Mixer Popover / Sheet

struct WallsFlowSoundPopover: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let audio: WallsFlowAmbientAudio
    let glassPalette: WallsFlowGlassPalette

    @State private var showAudioImporter = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("专注自然声", systemImage: "music.note")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button {
                        audio.togglePlay()
                    } label: {
                        Label(audio.isPlaying ? "停止" : "播放", systemImage: audio.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(audio.isPlaying ? .white : .primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(audio.isPlaying ? glassPalette.tintColor : Color.primary.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                }

                Text("精选真实自然实录，首次播放自动缓存到本地，可自由混音或导入本地音频。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                if let error = audio.lastError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }

                VStack(spacing: 12) {
                    ForEach(WallsFlowSoundChannel.builtInChannels) { channel in
                        channelRow(channel, title: channel.displayName)
                    }

                    if audio.hasCustomAudio {
                        Divider()
                        HStack(spacing: 6) {
                            channelRow(.custom, title: audio.customTrackName ?? "本地音频")
                            Button {
                                audio.removeCustomAudio()
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .help("移除自定义音频")
                        }
                    }
                }

                Divider()

                Button {
                    showAudioImporter = true
                } label: {
                    Label("导入本地音频（MP3 / M4A / WAV）", systemImage: "waveform.badge.plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(glassPalette.tintColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(glassPalette.tintColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(18)
        }
        .frame(width: horizontalSizeClass == .compact ? nil : 326)
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                audio.importCustomAudio(from: url)
            }
        }
    }

    private func channelRow(_ channel: WallsFlowSoundChannel, title: String) -> some View {
        let vol = Binding<Double>(
            get: { audio.volume(for: channel) },
            set: { audio.setVolume($0, for: channel) }
        )
        let downloading = audio.isDownloading(channel)
        let cached = audio.isCached(channel)
        return HStack(spacing: 8) {
            ZStack {
                if downloading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: channel.symbolName)
                        .font(.system(size: 13.5))
                        .foregroundStyle(vol.wrappedValue > 0.01 ? glassPalette.tintColor : .secondary)
                }
            }
            .frame(width: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                if downloading {
                    Text("下载缓存中…")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                } else if cached {
                    Text("已缓存")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary.opacity(0.7))
                }
            }
            .frame(width: 66, alignment: .leading)

            Slider(value: vol, in: 0...1)
                .tint(glassPalette.tintColor)

            Text("\(Int((vol.wrappedValue * 100).rounded()))%")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
    }
}

// MARK: - To-Do & Quick Notes Popover / Sheet

struct WallsFlowNotesPopover: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let store: WallsFlowStore
    let glassPalette: WallsFlowGlassPalette

    @State private var tab: Int = 0
    @State private var draftTodo: String = ""

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $tab) {
                Text("待办清单").tag(0)
                Text("快捷便签").tag(1)
            }
            .pickerStyle(.segmented)

            if tab == 0 {
                todoTab
            } else {
                noteTab
            }
        }
        .padding(16)
        .frame(
            width: horizontalSizeClass == .compact ? nil : 316,
            height: horizontalSizeClass == .compact ? nil : 350
        )
    }

    private var todoTab: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField("添加一条待办，回车保存…", text: $draftTodo)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onSubmit(submitTodo)

                Button(action: submitTodo) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(glassPalette.tintColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(draftTodo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if store.preferences.todos.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "checklist")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text("暂无待办事项")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(store.preferences.todos) { item in
                            HStack(spacing: 8) {
                                Button {
                                    store.toggleTodo(id: item.id)
                                } label: {
                                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 16))
                                        .foregroundStyle(item.isCompleted ? glassPalette.tintColor : .secondary)
                                }
                                .buttonStyle(.plain)

                                Text(item.text)
                                    .font(.system(size: 13))
                                    .strikethrough(item.isCompleted)
                                    .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button {
                                    store.removeTodo(id: item.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }

                if store.preferences.todos.contains(where: \.isCompleted) {
                    HStack {
                        Spacer()
                        Button("清除已完成") {
                            store.clearCompletedTodos()
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var noteTab: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(
                text: Binding(
                    get: { store.preferences.quickNote },
                    set: { store.preferences.quickNote = $0 }
                )
            )
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .padding(8)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text("内容自动保存在本地，重启浏览器不丢失。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func submitTodo() {
        store.addTodo(draftTodo)
        draftTodo = ""
    }
}

// MARK: - Right-Side Collapsible Settings Drawer (WallsFlow v14 Style)

struct WallsFlowRightDrawer: View {
    let store: WallsFlowStore
    let timer: WallsFlowFocusTimer
    let weather: WallsFlowWeatherService
    let onRequestFileImport: () -> Void
    let onNavigateURL: (URL) -> Void
    let onOpenBrowserAppearance: () -> Void
    let onClose: () -> Void

    @State private var selectedTab: Int = 0
    @State private var showMoreWallpaperOptions = false
    @State private var pickedPhotoItem: PhotosPickerItem? = nil
    @State private var isImportingPhoto = false
    @State private var draftCity: String = ""
    @State private var draftMantra: String = ""
    @State private var focusMinutes: Double = 25

    private var accent: Color { store.preferences.glassPalette.accentColor }
    private var tint: Color { store.preferences.glassPalette.tintColor }

    var body: some View {
        VStack(spacing: 0) {
            // Brand header matching WallsFlow v14
            VStack(spacing: 4) {
                HStack {
                    Spacer()
                    Text("WallsFlow")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                }
                HStack(spacing: 6) {
                    Text("Vela 动态主页")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                    Text("中文版")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
            }
            .padding(.top, 18)
            .padding(.bottom, 14)

            // 3 underline navigation tabs: 壁纸 · 小组件 · 设置
            HStack(spacing: 0) {
                drawerTabButton("壁纸", index: 0)
                drawerTabButton("小组件", index: 1)
                drawerTabButton("设置", index: 2)
            }
            .padding(.horizontal, 16)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 1)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTab {
                    case 0: wallpapersTab
                    case 1: widgetsTab
                    default: settingsTab
                    }
                }
                .padding(16)
            }
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.96))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 1)
        }
        .environment(\.colorScheme, .dark)
        .onAppear {
            draftCity = store.preferences.weatherCity
            draftMantra = store.preferences.dailyMessage
            focusMinutes = Double(max(5, min(90, timer.totalSeconds / 60)))
        }
        .onChange(of: pickedPhotoItem) { _, item in
            guard let item else { return }
            pickedPhotoItem = nil
            importFromPhotosPicker(item)
        }
    }

    private func drawerTabButton(_ title: String, index: Int) -> some View {
        let active = selectedTab == index
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                selectedTab = index
            }
        } label: {
            VStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? .white : .white.opacity(0.55))
                Rectangle()
                    .fill(active ? accent : Color.clear)
                    .frame(height: 2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: 壁纸

    private var wallpapersTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Upload / Import Wallpaper CTA
            HStack(spacing: 8) {
                PhotosPicker(
                    selection: $pickedPhotoItem,
                    matching: .any(of: [.images, .videos])
                ) {
                    HStack(spacing: 6) {
                        if isImportingPhoto {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "photo.on.rectangle.angled")
                        }
                        Text(isImportingPhoto ? "导入中…" : "相册导入")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isImportingPhoto)

                Button(action: onRequestFileImport) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.doc")
                        Text("上传本地文件")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }

            if let error = store.lastImportError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            // "显示方式" Card (matching WallsFlow v14 "How they show")
            drawerCard {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("显示方式")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("控制壁纸自动轮换、动态播放与柔化暗化程度")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.50))
                    }

                    // Auto rotation interval pills
                    HStack(spacing: 6) {
                        Text("自动切换")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.8))
                        Spacer(minLength: 4)
                        HStack(spacing: 4) {
                            ForEach(WallsFlowRotationInterval.allCases) { interval in
                                let active = store.preferences.rotationInterval == interval
                                Button {
                                    store.preferences.rotationInterval = interval
                                } label: {
                                    Text(interval.displayName)
                                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                                        .foregroundStyle(active ? .white : .white.opacity(0.65))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule()
                                                .fill(active ? tint : Color.white.opacity(0.07))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider().overlay(Color.white.opacity(0.08))

                    Toggle(
                        "动态壁纸动画",
                        isOn: Binding(
                            get: { !store.preferences.isAnimationPaused },
                            set: { store.preferences.isAnimationPaused = !$0 }
                        )
                    )
                    .font(.system(size: 13))
                    .tint(tint)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            showMoreWallpaperOptions.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("更多选项")
                                .font(.system(size: 12, weight: .medium))
                            Image(systemName: showMoreWallpaperOptions ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)

                    if showMoreWallpaperOptions {
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("暗化遮罩")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.75))
                                    Spacer()
                                    Text("\(Int((store.preferences.dimOpacity * 100).rounded()))%")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                Slider(
                                    value: Binding(
                                        get: { store.preferences.dimOpacity },
                                        set: { store.preferences.dimOpacity = $0 }
                                    ),
                                    in: 0...0.72
                                )
                                .tint(tint)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("背景模糊")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.75))
                                    Spacer()
                                    Text("\(Int(store.preferences.blurRadius.rounded())) pt")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                Slider(
                                    value: Binding(
                                        get: { store.preferences.blurRadius },
                                        set: { store.preferences.blurRadius = $0 }
                                    ),
                                    in: 0...24
                                )
                                .tint(tint)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }

            // Custom imported items (if any)
            if store.customVideoURL != nil {
                wallpaperRowCard(
                    title: "已导入本地视频",
                    subtitle: "循环静音动态背景",
                    colors: WallsFlowWallpaperKind.customVideo.previewColors,
                    isActive: store.preferences.wallpaper == .customVideo,
                    onSelect: { store.preferences.wallpaper = .customVideo },
                    onDelete: { store.removeCustomVideo() }
                )
            }
            if store.customImageURL != nil {
                wallpaperRowCard(
                    title: "已导入本地图片",
                    subtitle: "自定义高清壁纸",
                    colors: WallsFlowWallpaperKind.customImage.previewColors,
                    isActive: store.preferences.wallpaper == .customImage,
                    onSelect: { store.preferences.wallpaper = .customImage },
                    onDelete: { store.removeCustomImage() }
                )
            }

            // Built-in live scene list
            Text("内置动态场景")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 2)

            ForEach(WallsFlowWallpaperKind.builtInScenes) { scene in
                wallpaperRowCard(
                    title: scene.displayName,
                    subtitle: scene.subtitle,
                    colors: scene.previewColors,
                    isActive: store.preferences.wallpaper == scene,
                    onSelect: { store.preferences.wallpaper = scene },
                    onDelete: nil
                )
            }

            // "Download more live wallpapers" CTA button (WallsFlow gallery)
            Button {
                onClose()
                onNavigateURL(WallsFlowWallpaperKind.downloadMoreURL)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles.tv")
                        .font(.system(size: 13, weight: .semibold))
                    Text("下载更多动态壁纸")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .semibold))
                        .opacity(0.75)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(accent.opacity(0.35), lineWidth: 0.9)
                )
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            .help("前往 WallsFlow 官方壁纸库浏览并下载更多动态壁纸")
        }
    }

    private func wallpaperRowCard(
        title: String,
        subtitle: String,
        colors: [Color],
        isActive: Bool,
        onSelect: @escaping () -> Void,
        onDelete: (() -> Void)?
    ) -> some View {
        HStack(spacing: 12) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(width: 68, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }

            Spacer(minLength: 4)

            Button(action: onSelect) {
                Image(systemName: isActive ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isActive ? .white : .white.opacity(0.65))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isActive ? tint : Color.white.opacity(0.08))
                    )
            }
            .buttonStyle(.plain)
            .help(isActive ? "当前正在使用" : "设为当前壁纸")

            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .help("移除此本地壁纸")
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(isActive ? 0.08 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isActive ? accent.opacity(0.75) : Color.white.opacity(0.08), lineWidth: isActive ? 1.2 : 0.8)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }

    // MARK: - Tab 2: 小组件

    private var widgetsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    Text("时钟与天气")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))

                    Toggle("大时钟与日期", isOn: binding(\.showsClock))
                    if store.preferences.showsClock {
                        Toggle("24 小时制", isOn: binding(\.uses24HourClock))
                        Toggle("显示秒数", isOn: binding(\.showsSeconds))
                    }

                    Divider().overlay(Color.white.opacity(0.08))

                    Toggle("实时天气显示", isOn: binding(\.showsWeather))
                    if store.preferences.showsWeather {
                        HStack(spacing: 8) {
                            TextField("输入城市（如 武汉 / 北京）", text: $draftCity)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .onSubmit(applyCity)

                            Button(action: applyCity) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("更新城市天气")
                        }
                    }
                }
                .font(.system(size: 13))
                .tint(tint)
            }

            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    Text("主页模块")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))

                    Toggle("居中玻璃搜索栏", isOn: binding(\.showsSearchBar))
                    Toggle("快捷网站入口", isOn: binding(\.showsShortcuts))
                    Toggle("顶部快捷图标（音乐 / 便签 / 书签）", isOn: binding(\.showsTopCornerTools))
                    Toggle("左下角问候与每日一句", isOn: binding(\.showsGreeting))

                    if store.preferences.showsGreeting {
                        TextField("自定义每日一句（留空自动按时段问候）", text: $draftMantra)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .onSubmit {
                                store.preferences.dailyMessage = draftMantra.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                            .onChange(of: draftMantra) { _, val in
                                store.preferences.dailyMessage = val.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                    }
                }
                .font(.system(size: 13))
                .tint(tint)
            }

            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    Text("右下角圆形番茄钟表盘")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))

                    Toggle("显示圆形番茄钟表盘", isOn: binding(\.showsPomodoroDial))
                        .font(.system(size: 13))
                        .tint(tint)

                    if store.preferences.showsPomodoroDial {
                        HStack {
                            Text("自定义专注时长")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.75))
                            Spacer()
                            Text("\(Int(focusMinutes)) 分钟")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(accent)
                        }
                        Slider(value: $focusMinutes, in: 5...90, step: 5) { editing in
                            if !editing {
                                timer.setCustomMinutes(Int(focusMinutes))
                            }
                        }
                        .tint(tint)
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: 设置

    private var settingsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Physics Particle Accumulation Effects
            drawerCard {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("物理环境特效")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("飘雪与落樱会随时间逐渐累积，移动鼠标或滑动屏幕即可清扫积雪")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.52))
                    }

                    VStack(spacing: 6) {
                        ForEach(WallsFlowParticleEffect.allCases) { effect in
                            let active = store.preferences.particleEffect == effect
                            Button {
                                store.preferences.particleEffect = effect
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: effect.symbolName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(active ? accent : .white.opacity(0.65))
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(effect.displayName)
                                            .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                                            .foregroundStyle(.white)
                                        Text(effect.subtitle)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.white.opacity(0.5))
                                    }
                                    Spacer()
                                    if active {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(accent)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(active ? tint.opacity(0.24) : Color.white.opacity(0.05))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if store.preferences.particleEffect != .none {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("粒子密度")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.75))
                                Spacer()
                                Text("\(Int((store.preferences.particleIntensity * 100).rounded()))%")
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            Slider(
                                value: Binding(
                                    get: { store.preferences.particleIntensity },
                                    set: { store.preferences.particleIntensity = $0 }
                                ),
                                in: 0.2...1.0
                            )
                            .tint(tint)
                        }

                        if store.preferences.particleEffect == .snow || store.preferences.particleEffect == .petals {
                            Button {
                                store.clearAccumulation()
                            } label: {
                                Label("清扫当前积雪 / 堆积", systemImage: "wind")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Glass Palette
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("强调色与玻璃风格")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))

                    HStack(spacing: 8) {
                        ForEach(WallsFlowGlassPalette.allCases) { option in
                            let selected = store.preferences.glassPalette == option
                            Button {
                                store.preferences.glassPalette = option
                            } label: {
                                VStack(spacing: 5) {
                                    Circle()
                                        .fill(option.tintColor)
                                        .frame(width: 18, height: 18)
                                    Text(option.displayName.components(separatedBy: " ").first ?? option.displayName)
                                        .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected ? option.tintColor.opacity(0.28) : Color.white.opacity(0.05))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(selected ? option.accentColor : Color.clear, lineWidth: 1.2)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Classic mode & browser settings
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("启用 WallsFlow 动态主页", isOn: binding(\.useWallsFlowHome))
                        .font(.system(size: 13, weight: .medium))
                        .tint(tint)

                    Text("关闭后将切回 Vela 经典极简收藏主页，也可在「设置 ▸ 外观」中随时切换。")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))

                    Button {
                        onClose()
                        onOpenBrowserAppearance()
                    } label: {
                        HStack {
                            Text("打开浏览器外观设置")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(accent)
                        .padding(.top, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func drawerCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
            )
    }

    private func applyCity() {
        let trimmed = draftCity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.preferences.weatherCity = trimmed
        weather.refreshIfNeeded(city: trimmed, force: true)
    }

    private func importFromPhotosPicker(_ item: PhotosPickerItem) {
        isImportingPhoto = true
        Task {
            defer {
                Task { @MainActor in isImportingPhoto = false }
            }
            if let movie = try? await item.loadTransferable(type: WallsFlowPickedMovie.self) {
                await MainActor.run {
                    store.importMedia(from: movie.url)
                    try? FileManager.default.removeItem(at: movie.url)
                }
                return
            }
            if let data = try? await item.loadTransferable(type: Data.self) {
                await MainActor.run {
                    store.importImageData(data, fileExtension: "jpg")
                }
                return
            }
            await MainActor.run {
                store.lastImportError = "无法读取所选相册项目，请改选其他图片或视频。"
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<WallsFlowPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.preferences[keyPath: keyPath] },
            set: { store.preferences[keyPath: keyPath] = $0 }
        )
    }
}
