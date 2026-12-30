//
//  WallsFlowHomeView.swift
//  Vela
//
//  WallsFlow New Tab-inspired homepage across iPhone, iPad, and macOS:
//  - Full-bleed live/animated/video/image wallpaper (edge-to-edge behind glass chrome)
//  - Responsive centered minimalist clock, Chinese date, and editable daily mantra
//  - Floating glass search bar with live search engine switcher
//  - Centered quick-access website grid synced with HomeFavoritesService
//  - Adaptive bottom floating bar (compact icon pills + bottom sheets on iPhone;
//    labeled pills + popovers on iPad and macOS) for Pomodoro, ambient soundscape
//    mixer, to-do/notes, pause animation, and glass customizer drawer
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct WallsFlowHomeView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let settings: SettingsService
    let favoritesService: HomeFavoritesService
    let tabManager: TabManager
    let isPrivate: Bool
    let onNavigate: (URL) -> Void
    var onChromeSwipe: ((CGFloat) -> Void)? = nil
    let onOpenAppearanceSettings: () -> Void

    @State private var store = WallsFlowStore.shared
    @State private var timer = WallsFlowFocusTimer.shared
    @State private var audio = WallsFlowAmbientAudio.shared

    @State private var searchQuery: String = ""
    @State private var isEditingMessage: Bool = false
    @State private var draftMessage: String = ""
    @State private var isDropTargeted: Bool = false

    @State private var showTimerPopover = false
    @State private var showSoundPopover = false
    @State private var showNotesPopover = false
    @State private var showCustomizePopover = false
    @State private var showMediaImporter = false

    @State private var editingFavorite: HomeFavorite? = nil
    @State private var showingNewFavorite = false
    @State private var iconRefreshTokens: [String: Int] = [:]

    private var isCompact: Bool { horizontalSizeClass == .compact }
    private var prefs: WallsFlowPreferences { store.preferences }
    private var glassPalette: WallsFlowGlassPalette { prefs.glassPalette }

    private var uncompletedTodoCount: Int {
        prefs.todos.filter { !$0.isCompleted }.count
    }

    var body: some View {
        ZStack {
            WallsFlowWallpaperLayer(
                wallpaper: prefs.wallpaper,
                customVideoURL: store.customVideoURL,
                customImageURL: store.customImageURL,
                mediaRevision: store.mediaRevision,
                isPaused: prefs.isAnimationPaused,
                blurRadius: prefs.blurRadius,
                dimOpacity: prefs.dimOpacity,
                particleEffect: prefs.particleEffect,
                isPrivate: isPrivate
            )

            VStack(spacing: 0) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: isCompact ? 18 : 26) {
                        Spacer(minLength: isCompact ? 18 : 40)

                        if isPrivate {
                            privateBadge
                        }

                        if prefs.showsClock {
                            clockSection
                        }

                        if prefs.showsGreeting && !isPrivate {
                            greetingSection
                        }

                        if prefs.showsSearchBar {
                            searchBarSection
                        }

                        if !isPrivate && prefs.showsShortcuts {
                            shortcutsSection
                        } else if isPrivate {
                            privateNoticeCard
                        }

                        Spacer(minLength: isCompact ? 20 : 44)
                    }
                    .frame(maxWidth: 820)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, isCompact ? 16 : 36)
                }
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24)
                        .onEnded { value in
                            guard let onChromeSwipe else { return }
                            if abs(value.translation.height) > abs(value.translation.width) * 1.4 {
                                onChromeSwipe(value.translation.height)
                            }
                        }
                )

                if !isPrivate {
                    bottomUtilityBar
                }
            }

            if isDropTargeted {
                dropOverlay
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleMediaDrop)
        .fileImporter(
            isPresented: $showMediaImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie, .image],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                store.importMedia(from: url)
            }
        }
        .sheet(item: $editingFavorite) { favorite in
            HomeFavoriteEditSheet(settings: settings, favorite: favorite) { title, url, showsTitle in
                favoritesService.update(
                    id: favorite.id,
                    title: title,
                    url: url,
                    showsTitle: showsTitle
                )
            }
            .browserAmbientSheet()
            .presentationSizing(.page)
        }
        .sheet(isPresented: $showingNewFavorite) {
            HomeFavoriteEditSheet(settings: settings, favorite: nil) { title, url, showsTitle in
                _ = favoritesService.add(url: url, title: title, showsTitle: showsTitle)
            }
            .browserAmbientSheet()
            .presentationSizing(.page)
        }
    }

    // MARK: - Clock & Date

    private var clockSection: some View {
        TimelineView(.periodic(from: .now, by: prefs.showsSeconds ? 1 : 15)) { context in
            let now = context.date
            VStack(spacing: isCompact ? 4 : 6) {
                Text(formattedClock(now))
                    .font(.system(size: isCompact ? 54 : 78, weight: .ultraLight, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.32), radius: 14, y: 4)

                Text(formattedChineseDate(now))
                    .font(.system(size: isCompact ? 13 : 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
            }
        }
    }

    private func formattedClock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        if prefs.uses24HourClock {
            formatter.dateFormat = prefs.showsSeconds ? "HH:mm:ss" : "HH:mm"
        } else {
            formatter.dateFormat = prefs.showsSeconds ? "a h:mm:ss" : "a h:mm"
        }
        return formatter.string(from: date)
    }

    private func formattedChineseDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: date)
    }

    // MARK: - Greeting / Daily Message

    private var greetingSection: some View {
        Group {
            if isEditingMessage {
                HStack(spacing: 8) {
                    TextField("写下今天的专注目标或每日一句…", text: $draftMessage)
                        .textFieldStyle(.plain)
                        .font(.system(size: isCompact ? 14 : 16, weight: .medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: isCompact ? .infinity : 420)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(glassBackground(cornerRadius: 12))
                        .onSubmit {
                            store.preferences.dailyMessage = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                            isEditingMessage = false
                        }

                    Button("完成") {
                        store.preferences.dailyMessage = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                        isEditingMessage = false
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(glassPalette.tintColor.opacity(0.78), in: Capsule())
                    .buttonStyle(.plain)
                }
            } else {
                let text = prefs.dailyMessage.isEmpty ? defaultChineseGreeting() : prefs.dailyMessage
                Button {
                    draftMessage = prefs.dailyMessage
                    isEditingMessage = true
                } label: {
                    HStack(spacing: 6) {
                        Text(text)
                            .font(.system(size: isCompact ? 15 : 18, weight: .medium))
                            .foregroundStyle(.white.opacity(0.94))
                            .multilineTextAlignment(.center)
                            .shadow(color: .black.opacity(0.30), radius: 8, y: 2)
                        Image(systemName: "pencil")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.58))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .help("点击自定义每日一句")
            }
        }
    }

    private func defaultChineseGreeting() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "早上好，愿今天步履从容、专注高效。"
        case 11..<14: return "中午好，适时小憩片刻再继续出发。"
        case 14..<18: return "下午好，保持心流，把重要的事一件件做好。"
        case 18..<23: return "晚上好，静享片刻属于自己的阅读与探索时光。"
        default: return "夜深了，记得早点休息。"
        }
    }

    // MARK: - Centered Glass Search Bar

    private var searchBarSection: some View {
        let activeEngine = settings.preferences.searchEngine.activeEngine
        let selectable = settings.preferences.searchEngine.selectableEngines
        let barHeight: CGFloat = isCompact ? 46 : 50

        return HStack(spacing: isCompact ? 8 : 10) {
            Menu {
                ForEach(selectable) { engine in
                    Button {
                        settings.setDefaultSearchEngine(id: engine.id)
                    } label: {
                        HStack {
                            Text(engine.name)
                            if engine.id == activeEngine.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: isCompact ? 13 : 14, weight: .semibold))
                    Text(activeEngine.name)
                        .font(.system(size: isCompact ? 12 : 13, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .opacity(0.75)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, isCompact ? 9 : 11)
                .padding(.vertical, isCompact ? 6 : 7)
                .background(Color.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .help("切换默认搜索引擎")

            TextField(
                "",
                text: $searchQuery,
                prompt: Text(isCompact ? "搜索或输入网址…" : "在 \(activeEngine.name) 中搜索或输入网址…")
                    .foregroundStyle(.white.opacity(0.64))
            )
            .textFieldStyle(.plain)
            .font(.system(size: isCompact ? 14 : 15))
            .foregroundStyle(.white)
            .tint(glassPalette.accentColor)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .onSubmit(submitSearch)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }

            Button(action: submitSearch) {
                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: isCompact ? 30 : 32, height: isCompact ? 30 : 32)
                    .background(glassPalette.tintColor.opacity(0.85), in: Circle())
            }
            .buttonStyle(.plain)
            .help("搜索或前往")
        }
        .padding(.leading, isCompact ? 8 : 10)
        .padding(.trailing, 7)
        .frame(maxWidth: 620)
        .frame(height: barHeight)
        .background(glassBackground(cornerRadius: barHeight / 2))
        .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
    }

    private func submitSearch() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let direct = BrowserUrlResolver.resolveDirectUrl(trimmed) {
            searchQuery = ""
            onNavigate(direct)
            return
        }
        if let searchUrl = settings.preferences.searchEngine.activeEngine.searchUrl(for: trimmed) {
            searchQuery = ""
            onNavigate(searchUrl)
        }
    }

    // MARK: - Centered Shortcuts Dock / Grid

    private var shortcutsSection: some View {
        let favorites = favoritesService.favorites
        let columns = isCompact
            ? [GridItem(.adaptive(minimum: 72, maximum: 86), spacing: 10)]
            : [GridItem(.adaptive(minimum: 84, maximum: 102), spacing: 14)]
        let cardWidth: CGFloat = isCompact ? 76 : 88
        let cardHeight: CGFloat = isCompact ? 84 : 92
        let iconSize: CGFloat = isCompact ? 38 : 44

        return LazyVGrid(columns: columns, spacing: isCompact ? 12 : 16) {
            ForEach(favorites) { favorite in
                WallsFlowShortcutCard(
                    favorite: favorite,
                    glassPalette: glassPalette,
                    cardWidth: cardWidth,
                    cardHeight: cardHeight,
                    iconSize: iconSize,
                    refreshToken: iconRefreshTokens[favorite.id] ?? 0,
                    onOpen: {
                        if let url = BrowserUrlResolver.storedUrl(favorite.url) {
                            onNavigate(url)
                        }
                    },
                    onOpenInNewTab: {
                        if let url = BrowserUrlResolver.storedUrl(favorite.url) {
                            tabManager.openTab(
                                url: url,
                                privacyMode: .regular,
                                openSource: .shortcut,
                                activate: false
                            )
                        }
                    },
                    onEdit: { editingFavorite = favorite },
                    onRefreshIcon: {
                        HomeFavoriteIconStore.shared.remove(forKey: favorite.id)
                        iconRefreshTokens[favorite.id, default: 0] &+= 1
                    },
                    onRemove: {
                        favoritesService.remove(id: favorite.id)
                    }
                )
            }

            // Add shortcut card
            Button {
                showingNewFavorite = true
            } label: {
                VStack(spacing: isCompact ? 6 : 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.14))
                            .frame(width: iconSize + 4, height: iconSize + 4)
                        Image(systemName: "plus")
                            .font(.system(size: isCompact ? 16 : 18, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    Text("添加网站")
                        .font(.system(size: isCompact ? 11 : 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .frame(width: cardWidth, height: cardHeight)
                .background(glassBackground(cornerRadius: 16, extraOpacity: -0.04))
            }
            .buttonStyle(WallsFlowHoverCardStyle())
            .help("添加快捷网站到主页")
        }
        .frame(maxWidth: 740)
        .padding(.top, 2)
    }

    // MARK: - Private Mode Elements

    private var privateBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: "eyeglasses")
                .font(.system(size: 15, weight: .semibold))
            Text("无痕浏览模式")
                .font(.system(size: 14, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.indigo.opacity(0.65), in: Capsule())
    }

    private var privateNoticeCard: some View {
        VStack(spacing: 8) {
            Text("本会话使用完全隔离的网站数据存储")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Text("浏览历史、搜索记录、Cookie 与缓存均不会写入常规记录，离开无痕会话后自动清空。")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.76))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
        .frame(maxWidth: 520)
        .background(glassBackground(cornerRadius: 16))
    }

    // MARK: - Bottom Floating Utility Bar

    private var bottomUtilityBar: some View {
        HStack(spacing: isCompact ? 8 : 10) {
            if prefs.showsWidgets {
                // Pomodoro pill
                Button {
                    showTimerPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "timer")
                            .font(.system(size: 13, weight: .semibold))
                        if !isCompact || timer.isRunning {
                            Text(timer.isRunning ? timer.formattedTime : "番茄钟")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, isCompact && !timer.isRunning ? 0 : 12)
                    .frame(minWidth: 36, minHeight: 36, maxHeight: 36)
                    .background(glassBackground(cornerRadius: 18, highlighted: timer.isRunning))
                }
                .buttonStyle(.plain)
                .wallsFlowPanel(isPresented: $showTimerPopover, arrowEdge: .bottom, detents: [.medium]) {
                    WallsFlowTimerPopover(timer: timer, glassPalette: glassPalette)
                }
                .help("番茄钟专注计时器")

                // Ambient soundscape pill
                Button {
                    showSoundPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: audio.isPlaying ? "waveform.circle.fill" : "waveform")
                            .font(.system(size: 13, weight: .semibold))
                        if !isCompact {
                            Text(audio.isPlaying ? "白噪音播放中" : "白噪音")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, isCompact ? 0 : 12)
                    .frame(minWidth: 36, minHeight: 36, maxHeight: 36)
                    .background(glassBackground(cornerRadius: 18, highlighted: audio.isPlaying))
                }
                .buttonStyle(.plain)
                .wallsFlowPanel(isPresented: $showSoundPopover, arrowEdge: .bottom, detents: [.medium]) {
                    WallsFlowSoundPopover(audio: audio, glassPalette: glassPalette)
                }
                .help("离线专注白噪音混音器")

                // To-Do & Notes pill
                Button {
                    showNotesPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "checklist")
                            .font(.system(size: 13, weight: .semibold))
                        if !isCompact {
                            Text(uncompletedTodoCount > 0 ? "待办（\(uncompletedTodoCount)）" : "待办与便签")
                                .font(.system(size: 12, weight: .semibold))
                        } else if uncompletedTodoCount > 0 {
                            Text("\(uncompletedTodoCount)")
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, isCompact && uncompletedTodoCount == 0 ? 0 : 12)
                    .frame(minWidth: 36, minHeight: 36, maxHeight: 36)
                    .background(glassBackground(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .wallsFlowPanel(isPresented: $showNotesPopover, arrowEdge: .bottom, detents: [.medium, .large]) {
                    WallsFlowNotesPopover(store: store, glassPalette: glassPalette)
                }
                .help("待办清单与快捷便签")
            }

            Spacer(minLength: 4)

            // Quick pause / play wallpaper animation
            Button {
                store.preferences.isAnimationPaused.toggle()
            } label: {
                Image(systemName: prefs.isAnimationPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(glassBackground(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .help(prefs.isAnimationPaused ? "恢复动态壁纸动画" : "暂停动态壁纸动画（省电）")

            // Customize wallpaper & dashboard pill
            Button {
                showCustomizePopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                    Text(isCompact ? "自定义" : "自定义主页")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, isCompact ? 11 : 14)
                .frame(height: 36)
                .background(glassBackground(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .wallsFlowPanel(isPresented: $showCustomizePopover, arrowEdge: .bottom, detents: [.medium, .large]) {
                WallsFlowCustomizePopover(
                    store: store,
                    onRequestMediaImport: {
                        showCustomizePopover = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            showMediaImporter = true
                        }
                    },
                    onOpenBrowserAppearance: {
                        showCustomizePopover = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            onOpenAppearanceSettings()
                        }
                    }
                )
            }
            .help("切换壁纸、调整模糊与暗化、管理主页模块")
        }
        .padding(.horizontal, isCompact ? 14 : 22)
        .padding(.bottom, isCompact ? 10 : 18)
        .padding(.top, 6)
    }

    // MARK: - Drag & Drop Overlay

    private var dropOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.white)
                Text("松开以设为动态视频或高清图片壁纸")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text("支持 MP4 / MOV / M4V / JPG / PNG / HEIC / WebP")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(32)
            .background(glassBackground(cornerRadius: 22, highlighted: true))
        }
    }

    private func handleMediaDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let resolvedURL: URL?
            if let data = item as? Data {
                resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                resolvedURL = url
            } else if let str = item as? String {
                resolvedURL = URL(string: str)
            } else {
                resolvedURL = nil
            }
            guard let url = resolvedURL else { return }
            Task { @MainActor in
                WallsFlowStore.shared.importMedia(from: url)
            }
        }
        return true
    }

    // MARK: - Glass Surface Styling

    private func glassBackground(
        cornerRadius: CGFloat,
        highlighted: Bool = false,
        extraOpacity: Double = 0
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(
                highlighted
                    ? glassPalette.tintColor.opacity(0.42)
                    : glassPalette.tintColor.opacity(max(0.06, glassPalette.surfaceTintOpacity + extraOpacity))
            )
            shape.fill(Color.black.opacity(0.18))
            shape.strokeBorder(
                Color.white.opacity(highlighted ? 0.42 : 0.22),
                lineWidth: 0.9
            )
        }
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Shortcut Card

private struct WallsFlowShortcutCard: View {
    let favorite: HomeFavorite
    let glassPalette: WallsFlowGlassPalette
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let iconSize: CGFloat
    let refreshToken: Int
    let onOpen: () -> Void
    let onOpenInNewTab: () -> Void
    let onEdit: () -> Void
    let onRefreshIcon: () -> Void
    let onRemove: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 7) {
                HomeFavoriteTile(
                    isPrivate: false,
                    favorite: favorite,
                    showsTitle: false,
                    iconSize: iconSize,
                    cornerRadius: 12,
                    titleColor: .white,
                    fillsWidth: false,
                    iconRefreshToken: refreshToken
                )
                .frame(width: iconSize + 4, height: iconSize + 4)

                Text(favorite.displayTitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
            }
            .padding(.horizontal, 5)
            .frame(width: cardWidth, height: cardHeight)
            .background {
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(glassPalette.tintColor.opacity(max(0.08, glassPalette.surfaceTintOpacity - 0.04)))
                    shape.fill(Color.black.opacity(0.16))
                    shape.strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8)
                }
                .environment(\.colorScheme, .dark)
            }
        }
        .buttonStyle(WallsFlowHoverCardStyle())
        .contextMenu {
            Button("在新标签页打开", systemImage: "plus.square.on.square", action: onOpenInNewTab)
            Button("编辑快捷方式", systemImage: "pencil", action: onEdit)
            Button("刷新图标", systemImage: "arrow.clockwise", action: onRefreshIcon)
            Divider()
            Button("从主页移除", systemImage: "trash", role: .destructive, action: onRemove)
        }
        .help(favorite.url)
    }
}

private struct WallsFlowHoverCardStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : (isHovered ? 1.04 : 1.0))
            .shadow(color: .black.opacity(isHovered ? 0.30 : 0.16), radius: isHovered ? 14 : 8, y: isHovered ? 6 : 3)
            .animation(.easeOut(duration: 0.16), value: isHovered)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
