//
//  WallsFlowWidgets.swift
//  Vela
//
//  Polished WallsFlow panels and right-edge settings drawer across iPhone, iPad,
//  and macOS:
//  - Adaptive Light & Dark glass aesthetic
//  - Natural recorded Focus Soundscape mixer + local audio import
//  - To-Do & Quick Notes popover/sheet
//  - Refined Right Settings Drawer (Wallpapers with aspect ratio mode &
//    download-more CTA / Widgets with fast weather city chips & split top-icon
//    toggles / Settings with 4-season physics, light/dark mode & language picker)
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

// MARK: - Refined Light/Dark Right Settings Drawer

struct WallsFlowRightDrawer: View {
    let settings: SettingsService
    let store: WallsFlowStore
    let timer: WallsFlowFocusTimer
    let weather: WallsFlowWeatherService
    let isLightTheme: Bool
    let onRequestFileImport: () -> Void
    let onNavigateURL: (URL) -> Void
    let onOpenStudyHistory: () -> Void
    let onOpenBrowserAppearance: () -> Void
    let onClose: () -> Void

    @State private var selectedTab: Int = 0
    @State private var showMoreWallpaperOptions = false
    @State private var pickedPhotoItem: PhotosPickerItem? = nil
    @State private var isImportingPhoto = false
    @State private var draftCity: String = ""
    @State private var cityDebounceTask: Task<Void, Never>? = nil
    @State private var draftMantra: String = ""
    @State private var focusMinutes: Double = 25

    private var accent: Color { store.preferences.glassPalette.accentColor }
    private var tint: Color { store.preferences.glassPalette.tintColor }

    private var primaryInk: Color {
        isLightTheme ? Color(red: 0.11, green: 0.13, blue: 0.17) : .white
    }

    private var secondaryInk: Color {
        isLightTheme ? Color(red: 0.11, green: 0.13, blue: 0.17).opacity(0.58) : Color.white.opacity(0.58)
    }

    private var cardFill: Color {
        isLightTheme ? Color.white.opacity(0.72) : Color.white.opacity(0.06)
    }

    private var cardStroke: Color {
        isLightTheme ? Color.black.opacity(0.08) : Color.white.opacity(0.10)
    }

    private var subtleFill: Color {
        isLightTheme ? Color.black.opacity(0.05) : Color.white.opacity(0.08)
    }

    private var dividerColor: Color {
        isLightTheme ? Color.black.opacity(0.08) : Color.white.opacity(0.09)
    }

    var body: some View {
        let _ = settings.appLanguage

        VStack(spacing: 0) {
            // Refined Header with Close button
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("WallsFlow")
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(primaryInk)
                        Text(isLightTheme ? "浅色" : "深色")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.14), in: Capsule())
                    }
                    Text("Vela 动态主页控制台")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(secondaryInk)
                }

                Spacer()

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)
                        .frame(width: 28, height: 28)
                        .background(subtleFill, in: Circle())
                }
                .buttonStyle(.plain)
                .help("收起设置面板")
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // Segmented glass pill tab switcher
            HStack(spacing: 4) {
                drawerTabPill("壁纸", symbol: "photo.fill", index: 0)
                drawerTabPill("小组件", symbol: "square.grid.2x2.fill", index: 1)
                drawerTabPill("设置", symbol: "slider.horizontal.3", index: 2)
            }
            .padding(4)
            .background(subtleFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Rectangle()
                .fill(dividerColor)
                .frame(height: 0.7)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    switch selectedTab {
                    case 0: wallpapersTab
                    case 1: widgetsTab
                    default: settingsTab
                    }
                }
                .padding(16)
            }
        }
        .background {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                Rectangle()
                    .fill(isLightTheme
                        ? Color(red: 0.95, green: 0.96, blue: 0.98).opacity(0.84)
                        : Color(red: 0.08, green: 0.09, blue: 0.12).opacity(0.90))
            }
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(dividerColor)
                .frame(width: 0.8)
        }
        .environment(\.colorScheme, isLightTheme ? .light : .dark)
        .onAppear {
            draftCity = store.preferences.weatherCity
            draftMantra = store.preferences.dailyMessage
            focusMinutes = Double(max(5, min(90, timer.totalSeconds / 60)))
        }
        .onDisappear {
            cityDebounceTask?.cancel()
        }
        .onChange(of: pickedPhotoItem) { _, item in
            guard let item else { return }
            pickedPhotoItem = nil
            importFromPhotosPicker(item)
        }
    }

    private func drawerTabPill(_ title: String, symbol: String, index: Int) -> some View {
        let active = selectedTab == index
        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                selectedTab = index
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
            }
            .foregroundStyle(active ? .white : secondaryInk)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? tint : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: 壁纸

    private var wallpapersTab: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                    .foregroundStyle(primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(cardStroke, lineWidth: 0.8)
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
                    .foregroundStyle(primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(cardStroke, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }

            if let error = store.lastImportError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            // Aspect-ratio & scaling mode card (fixes cropped live wallpapers!)
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("动态壁纸画面比例")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryInk)
                        Text(store.preferences.wallpaperScaleMode.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryInk)
                    }

                    HStack(spacing: 6) {
                        ForEach(WallsFlowWallpaperScaleMode.allCases) { mode in
                            let active = store.preferences.wallpaperScaleMode == mode
                            Button {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    store.preferences.wallpaperScaleMode = mode
                                }
                            } label: {
                                Text(mode.displayName)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? .white : primaryInk.opacity(0.8))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(active ? tint : subtleFill)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Display & motion tuning card
            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    Toggle(
                        "动态壁纸动画",
                        isOn: Binding(
                            get: { !store.preferences.isAnimationPaused },
                            set: { store.preferences.isAnimationPaused = !$0 }
                        )
                    )
                    .font(.system(size: 13, weight: .medium))
                    .tint(tint)

                    Divider().overlay(dividerColor)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            showMoreWallpaperOptions.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("遮罩与模糊微调")
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Image(systemName: showMoreWallpaperOptions ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(tint)
                    }
                    .buttonStyle(.plain)

                    if showMoreWallpaperOptions {
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("亮度遮罩")
                                        .font(.system(size: 11))
                                        .foregroundStyle(secondaryInk)
                                    Spacer()
                                    Text("\(Int((store.preferences.dimOpacity * 100).rounded()))%")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(secondaryInk)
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
                                        .foregroundStyle(secondaryInk)
                                    Spacer()
                                    Text("\(Int(store.preferences.blurRadius.rounded())) pt")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(secondaryInk)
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

            Text("内置动态场景")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(secondaryInk)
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
                        .fill(tint)
                )
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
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
                .frame(width: 64, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(cardStroke, lineWidth: 0.7)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryInk)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryInk)
            }

            Spacer(minLength: 4)

            Button(action: onSelect) {
                Image(systemName: isActive ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isActive ? .white : secondaryInk)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isActive ? tint : subtleFill)
                    )
            }
            .buttonStyle(.plain)

            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(secondaryInk)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(subtleFill)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isActive ? tint.opacity(0.85) : cardStroke, lineWidth: isActive ? 1.3 : 0.8)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }

    // MARK: - Tab 2: 小组件

    private var widgetsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Clock & Responsive Weather
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("时钟与天气")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    Toggle("大时钟与日期", isOn: binding(\.showsClock))
                    if store.preferences.showsClock {
                        Toggle("24 小时制", isOn: binding(\.uses24HourClock))
                        Toggle("显示秒数", isOn: binding(\.showsSeconds))
                    }

                    Divider().overlay(dividerColor)

                    Toggle("实时天气显示", isOn: binding(\.showsWeather))
                    if store.preferences.showsWeather {
                        HStack(spacing: 8) {
                            TextField("输入城市（即时搜索，如 武汉 / 北京）", text: $draftCity)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .onSubmit { applyCity(draftCity, immediate: true) }
                                .onChange(of: draftCity) { _, newValue in
                                    scheduleCityDebounce(newValue)
                                }

                            Button {
                                applyCity(draftCity, immediate: true)
                            } label: {
                                Group {
                                    if weather.isLoading {
                                        ProgressView().controlSize(.mini).tint(.white)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 30, height: 30)
                                .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("立即更新城市天气")
                        }

                        // Quick one-tap city chips for instant switching
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(WallsFlowWeatherService.quickCities, id: \.self) { city in
                                    let selected = store.preferences.weatherCity == city
                                    Button {
                                        draftCity = city
                                        applyCity(city, immediate: true)
                                    } label: {
                                        Text(city)
                                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                            .foregroundStyle(selected ? .white : primaryInk.opacity(0.8))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule()
                                                    .fill(selected ? tint : subtleFill)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if let err = weather.lastError, !err.isEmpty {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                        } else if let snap = weather.snapshot {
                            Text("当前已同步：\(snap.cityDisplayName) · \(snap.temperatureCelsius)°C \(snap.conditionText)")
                                .font(.system(size: 11))
                                .foregroundStyle(secondaryInk)
                        }
                    }
                }
                .font(.system(size: 13))
                .tint(tint)
            }

            // Independent Top Corner Tool Buttons
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("顶部快捷功能按钮（独立显隐）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    Toggle(isOn: binding(\.showsMusicButton)) {
                        Label("专注自然声（音乐）", systemImage: "music.note")
                    }
                    Toggle(isOn: binding(\.showsNotesButton)) {
                        Label("待办与快捷便签", systemImage: "doc.text")
                    }
                    Toggle(isOn: binding(\.showsBookmarkButton)) {
                        Label("书签快捷入口", systemImage: "bookmark.fill")
                    }
                }
                .font(.system(size: 13))
                .tint(tint)
            }

            // Main Homepage Modules
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("主页核心模块")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    Toggle("居中玻璃搜索栏", isOn: binding(\.showsSearchBar))
                    Toggle("快捷网站入口", isOn: binding(\.showsShortcuts))
                    Toggle("左下角问候与每日一句", isOn: binding(\.showsGreeting))

                    if store.preferences.showsGreeting {
                        TextField("自定义每日一句（留空自动按时段问候）", text: $draftMantra)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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

            // Redesigned Pomodoro Pill & Study Log Card
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("番茄钟与学习记录")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(secondaryInk)
                        Spacer()
                        Text("今日 \(store.todayFocusMinutes) 分钟")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(tint)
                    }

                    Toggle("显示液态玻璃番茄钟", isOn: binding(\.showsPomodoroDial))
                        .font(.system(size: 13))
                        .tint(tint)

                    if store.preferences.showsPomodoroDial {
                        HStack {
                            Text("专注时长")
                                .font(.system(size: 12))
                                .foregroundStyle(secondaryInk)
                            Spacer()
                            Text("\(Int(focusMinutes)) 分钟")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(tint)
                        }
                        Slider(value: $focusMinutes, in: 5...90, step: 5) { editing in
                            if !editing {
                                timer.setCustomMinutes(Int(focusMinutes))
                            }
                        }
                        .tint(tint)
                    }

                    Button {
                        onOpenStudyHistory()
                    } label: {
                        HStack {
                            Label("查看学习记录详情与趋势", systemImage: "chart.bar.xaxis")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 3: 设置

    private var settingsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Four-Season Realistic Physics Effects
            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("四季物理环境特效")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryInk)
                        Text("贴合数字与图标真实轮廓，移动鼠标或滑动可交互清扫")
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryInk)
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
                                        .foregroundStyle(active ? tint : secondaryInk)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(effect.displayName)
                                            .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                                            .foregroundStyle(primaryInk)
                                        Text(effect.subtitle)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(secondaryInk)
                                            .lineLimit(2)
                                    }
                                    Spacer()
                                    if active {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(tint)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(active ? tint.opacity(0.16) : subtleFill)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if store.preferences.particleEffect != .none {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("环境强度")
                                    .font(.system(size: 12))
                                    .foregroundStyle(secondaryInk)
                                Spacer()
                                Text("\(Int((store.preferences.particleIntensity * 100).rounded()))%")
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(secondaryInk)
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

                        if store.preferences.particleEffect.supportsManualClear {
                            Button {
                                store.clearAccumulation()
                            } label: {
                                Label(store.preferences.particleEffect.clearActionLabel, systemImage: "wind")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(primaryInk)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Light / Dark Appearance & Accent Glass Palette
            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    Text("深色 / 浅色外观")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    HStack(spacing: 6) {
                        ForEach(WallsFlowAppearanceMode.allCases) { mode in
                            let selected = store.preferences.appearanceMode == mode
                            Button {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    store.preferences.appearanceMode = mode
                                }
                            } label: {
                                Text(mode.displayName)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? .white : primaryInk.opacity(0.82))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selected ? tint : subtleFill)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider().overlay(dividerColor)

                    Text("强调色与玻璃质感")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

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
                                        .foregroundStyle(primaryInk)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected ? option.tintColor.opacity(0.18) : subtleFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(selected ? option.tintColor : Color.clear, lineWidth: 1.2)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // In-Drawer Language Switcher synced immediately with Vela AppLanguage
            drawerCard {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Label("语言切换", systemImage: "globe")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryInk)
                        Spacer()
                        Picker(
                            "语言",
                            selection: Binding<AppLanguage>(
                                get: { settings.appLanguage },
                                set: { settings.setAppLanguage($0) }
                            )
                        ) {
                            Text("跟随系统").tag(AppLanguage.system)
                            ForEach(AppLanguage.bundledLanguages) { lang in
                                Text(lang.nativeName).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .tint(tint)
                    }

                    Text("切换后立即同步至整个 Vela 浏览器与 WallsFlow 界面，无需重启。")
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryInk)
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
                        .foregroundStyle(secondaryInk)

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
                        .foregroundStyle(tint)
                        .padding(.top, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func drawerCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(cardStroke, lineWidth: 0.8)
            )
    }

    private func scheduleCityDebounce(_ raw: String) {
        cityDebounceTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != store.preferences.weatherCity else { return }
        cityDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            applyCity(trimmed, immediate: false)
        }
    }

    private func applyCity(_ raw: String, immediate: Bool) {
        cityDebounceTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.preferences.weatherCity = trimmed
        weather.refreshIfNeeded(city: trimmed, force: immediate)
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
