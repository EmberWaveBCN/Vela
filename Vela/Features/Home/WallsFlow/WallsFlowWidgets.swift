//
//  WallsFlowWidgets.swift
//  Vela
//
//  WallsFlow-inspired floating glass widgets for iPhone, iPad, and macOS:
//  - Pomodoro Focus Timer (with live MM:SS readout & custom presets)
//  - Ambient Soundscape Mixer
//  - To-Do List & Scratchpad Notes
//  - Appearance & Wallpaper Customizer (Wallpapers + Photos/Files import,
//    Atmosphere, Modules, Tide/Ember/Frost Theme)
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
        arrowEdge: Edge = .bottom,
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
        case focus = "专注"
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

// MARK: - Pomodoro Timer Popover / Sheet

struct WallsFlowTimerPopover: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let timer: WallsFlowFocusTimer
    let glassPalette: WallsFlowGlassPalette

    @State private var customMinutes: Double = 25

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Label("番茄专注", systemImage: "timer")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if timer.completedSessions > 0 {
                        Text("已完成 \(timer.completedSessions) 轮")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(glassPalette.tintColor.opacity(0.16), in: Capsule())
                    }
                }

                // Preset selector
                HStack(spacing: 6) {
                    ForEach(WallsFlowFocusTimer.Preset.allCases) { preset in
                        let selected = timer.activePreset == preset && timer.totalSeconds == preset.minutes * 60
                        Button {
                            timer.selectPreset(preset)
                            customMinutes = Double(preset.minutes)
                        } label: {
                            Text("\(preset.rawValue) \(preset.minutes)分")
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? glassPalette.tintColor.opacity(0.24) : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Ring + countdown
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.1), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: max(0.001, timer.progress))
                        .stroke(glassPalette.tintColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.35), value: timer.progress)

                    VStack(spacing: 4) {
                        Text(timer.formattedTime)
                            .font(.system(size: 36, weight: .light, design: .rounded).monospacedDigit())
                        Text(timer.isRunning ? "专注进行中" : (timer.remainingSeconds == 0 ? "本轮已完成" : "准备开始"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 152, height: 152)

                // Custom minutes slider
                VStack(spacing: 4) {
                    HStack {
                        Text("自定义时长")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(customMinutes)) 分钟")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $customMinutes, in: 5...90, step: 5) { editing in
                        if !editing {
                            timer.setCustomMinutes(Int(customMinutes))
                        }
                    }
                    .tint(glassPalette.tintColor)
                }

                // Action buttons
                HStack(spacing: 10) {
                    Button {
                        timer.toggleRunning()
                    } label: {
                        Label(timer.isRunning ? "暂停" : "开始专注", systemImage: timer.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(glassPalette.tintColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        timer.reset()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 40, height: 38)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("重置计时器")
                }
            }
            .padding(18)
        }
        .frame(width: horizontalSizeClass == .compact ? nil : 292)
        .onAppear {
            customMinutes = Double(max(5, min(90, timer.totalSeconds / 60)))
        }
    }
}

// MARK: - Ambient Soundscape Mixer Popover / Sheet

struct WallsFlowSoundPopover: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let audio: WallsFlowAmbientAudio
    let glassPalette: WallsFlowGlassPalette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("专注白噪音", systemImage: "waveform")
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

                Text("原生离线合成，可自由混合多种环境声帮助进入心流。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                VStack(spacing: 12) {
                    ForEach(WallsFlowSoundChannel.allCases) { channel in
                        let vol = Binding<Double>(
                            get: { audio.volume(for: channel) },
                            set: { audio.setVolume($0, for: channel) }
                        )
                        HStack(spacing: 10) {
                            Image(systemName: channel.symbolName)
                                .font(.system(size: 14))
                                .foregroundStyle(vol.wrappedValue > 0.01 ? glassPalette.tintColor : .secondary)
                                .frame(width: 22)
                            Text(channel.displayName)
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 58, alignment: .leading)
                            Slider(value: vol, in: 0...1)
                                .tint(glassPalette.tintColor)
                            Text("\(Int((vol.wrappedValue * 100).rounded()))%")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 34, alignment: .trailing)
                        }
                    }
                }
            }
            .padding(18)
        }
        .frame(width: horizontalSizeClass == .compact ? nil : 308)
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

// MARK: - WallsFlow Customize Popover / Sheet

struct WallsFlowCustomizePopover: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let store: WallsFlowStore
    let onRequestMediaImport: () -> Void
    let onOpenBrowserAppearance: () -> Void

    @State private var selectedTab: Int = 0
    @State private var pickedPhotoItem: PhotosPickerItem? = nil
    @State private var isImportingPhoto: Bool = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("自定义动态主页", systemImage: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }

            Picker("", selection: $selectedTab) {
                Text("壁纸").tag(0)
                Text("氛围").tag(1)
                Text("模块").tag(2)
                Text("主题").tag(3)
            }
            .pickerStyle(.segmented)

            ScrollView {
                switch selectedTab {
                case 0: wallpaperTab
                case 1: atmosphereTab
                case 2: modulesTab
                default: themeTab
                }
            }
        }
        .padding(16)
        .frame(
            width: horizontalSizeClass == .compact ? nil : 348,
            height: horizontalSizeClass == .compact ? nil : 450
        )
        .onChange(of: pickedPhotoItem) { _, item in
            guard let item else { return }
            pickedPhotoItem = nil
            importFromPhotosPicker(item)
        }
    }

    private var wallpaperTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("内置实时动态场景")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(WallsFlowWallpaperKind.builtInScenes) { scene in
                    let isSelected = store.preferences.wallpaper == scene
                    Button {
                        store.preferences.wallpaper = scene
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(
                                colors: scene.previewColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 1) {
                                Text(scene.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(scene.subtitle)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .padding(8)
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isSelected ? store.preferences.glassPalette.tintColor : Color.clear, lineWidth: 2.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Text("自定义本地视频或高清图片")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            PhotosPicker(
                selection: $pickedPhotoItem,
                matching: .any(of: [.images, .videos])
            ) {
                HStack(spacing: 6) {
                    if isImportingPhoto {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "photo.on.rectangle.angled")
                    }
                    Text(isImportingPhoto ? "正在导入相册壁纸…" : "从相册选择照片或视频")
                }
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(store.preferences.glassPalette.tintColor.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isImportingPhoto)

            Button(action: onRequestMediaImport) {
                Label("从文件选择视频（MP4/MOV）或图片…", systemImage: "film.stack")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)

            #if targetEnvironment(macCatalyst)
            Text("也可以直接把本地视频或图片拖放到主页任意位置。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            #else
            Text("支持从系统相册或「文件」App 导入视频循环壁纸与高清静态图。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            #endif

            if store.customVideoURL != nil || store.customImageURL != nil {
                HStack(spacing: 8) {
                    if store.customVideoURL != nil {
                        Button("使用已导入视频") {
                            store.preferences.wallpaper = .customVideo
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            (store.preferences.wallpaper == .customVideo ? store.preferences.glassPalette.tintColor.opacity(0.24) : Color.primary.opacity(0.06)),
                            in: Capsule()
                        )
                        .buttonStyle(.plain)
                    }
                    if store.customImageURL != nil {
                        Button("使用已导入图片") {
                            store.preferences.wallpaper = .customImage
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            (store.preferences.wallpaper == .customImage ? store.preferences.glassPalette.tintColor.opacity(0.24) : Color.primary.opacity(0.06)),
                            in: Capsule()
                        )
                        .buttonStyle(.plain)
                    }
                }
            }

            if let error = store.lastImportError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
        }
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

    private var atmosphereTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("背景暗化遮罩")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text("\(Int((store.preferences.dimOpacity * 100).rounded()))%")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { store.preferences.dimOpacity },
                        set: { store.preferences.dimOpacity = $0 }
                    ),
                    in: 0...0.72
                )
                .tint(store.preferences.glassPalette.tintColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("背景柔化模糊")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text("\(Int(store.preferences.blurRadius.rounded())) pt")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { store.preferences.blurRadius },
                        set: { store.preferences.blurRadius = $0 }
                    ),
                    in: 0...24
                )
                .tint(store.preferences.glassPalette.tintColor)
            }

            Toggle(
                "暂停动态壁纸动画（省电模式）",
                isOn: Binding(
                    get: { store.preferences.isAnimationPaused },
                    set: { store.preferences.isAnimationPaused = $0 }
                )
            )
            .font(.system(size: 13))

            Divider()

            Text("季节与氛围微粒")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(WallsFlowParticleEffect.allCases) { effect in
                    let active = store.preferences.particleEffect == effect
                    Button {
                        store.preferences.particleEffect = effect
                    } label: {
                        Label(effect.displayName, systemImage: effect.symbolName)
                            .font(.system(size: 12, weight: active ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(active ? store.preferences.glassPalette.tintColor.opacity(0.24) : Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var modulesTab: some View {
        VStack(alignment: .leading, spacing: 11) {
            Toggle("显示时钟与日期", isOn: binding(\.showsClock))
            if store.preferences.showsClock {
                Toggle("使用 24 小时制", isOn: binding(\.uses24HourClock))
                Toggle("显示秒数", isOn: binding(\.showsSeconds))
            }
            Toggle("显示问候与每日一句", isOn: binding(\.showsGreeting))
            Toggle("显示居中玻璃搜索栏", isOn: binding(\.showsSearchBar))
            Toggle("显示快捷网站网格", isOn: binding(\.showsShortcuts))
            Toggle("显示底部专注小组件（番茄钟/白噪音/待办）", isOn: binding(\.showsWidgets))
        }
        .font(.system(size: 13))
    }

    private var themeTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("玻璃面板配色")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            ForEach(WallsFlowGlassPalette.allCases) { option in
                let selected = store.preferences.glassPalette == option
                Button {
                    store.preferences.glassPalette = option
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(option.tintColor)
                            .frame(width: 18, height: 18)
                        Text(option.displayName)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(option.tintColor)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(selected ? option.tintColor.opacity(0.18) : Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
            }

            Divider()

            Toggle("启用 WallsFlow 动态主页", isOn: binding(\.useWallsFlowHome))
                .font(.system(size: 13, weight: .medium))

            Text("关闭后可切回 Vela 经典极简收藏主页，也可随时在「设置 ▸ 外观」重新开启。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Button("前往浏览器外观设置…", action: onOpenBrowserAppearance)
                .font(.system(size: 13, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(store.preferences.glassPalette.tintColor)
        }
    }

    private func binding(_ keyPath: WritableKeyPath<WallsFlowPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.preferences[keyPath: keyPath] },
            set: { store.preferences[keyPath: keyPath] = $0 }
        )
    }
}
