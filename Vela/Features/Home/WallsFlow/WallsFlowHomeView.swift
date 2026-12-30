//
//  WallsFlowHomeView.swift
//  Vela
//
//  Authentic WallsFlow New Tab homepage across iPhone, iPad, and macOS:
//  - Top-left icon-only circles (Focus Soundscape & Notes/To-Do)
//  - Top-right icon-only circle (Bookmarks)
//  - Bold centered clock, Chinese date, and keyless live weather
//  - Minimalist frosted search bar with clean search engine menu
//  - Horizontally centered shortcut rows + centered "+" add card underneath
//  - Bottom-left bold greeting & editable italic daily mantra
//  - Bottom-right circular watch-dial Pomodoro timer + collapsible right drawer (|<- / ->|)
//  - Real physics particle overlay (snowdrift & UI element snow caps, petals, rain splashes)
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
    let onOpenBookmarks: () -> Void
    let onOpenAppearanceSettings: () -> Void

    @State private var store = WallsFlowStore.shared
    @State private var timer = WallsFlowFocusTimer.shared
    @State private var audio = WallsFlowAmbientAudio.shared
    @State private var weather = WallsFlowWeatherService.shared

    @State private var searchQuery: String = ""
    @State private var isEditingMessage: Bool = false
    @State private var draftMessage: String = ""
    @State private var isDropTargeted: Bool = false
    @State private var isDrawerOpen: Bool = false

    @State private var showSoundPopover = false
    @State private var showNotesPopover = false
    @State private var showMediaImporter = false

    @State private var editingFavorite: HomeFavorite? = nil
    @State private var showingNewFavorite = false
    @State private var iconRefreshTokens: [String: Int] = [:]
    @State private var snowColliders: [WallsFlowColliderSurface] = []
    @State private var physicsController = WallsFlowPhysicsController()
    @State private var lastHoverPoint: CGPoint? = nil
    @State private var lastHoverTime: TimeInterval = 0
    @State private var lastDragPoint: CGPoint? = nil
    @State private var lastDragTime: TimeInterval = 0
    @FocusState private var isSearchFocused: Bool

    private let canvasCoordinateSpace = "vela.wallsflow.canvas"
    private var isCompact: Bool { horizontalSizeClass == .compact }
    private var prefs: WallsFlowPreferences { store.preferences }
    private var glassPalette: WallsFlowGlassPalette { prefs.glassPalette }

    private var uncompletedTodoCount: Int {
        prefs.todos.filter { !$0.isCompleted }.count
    }

    var body: some View {
        GeometryReader { viewport in
            let drawerWidth: CGFloat = isCompact
                ? min(330, viewport.size.width * 0.86)
                : 326

            ZStack {
                // Layer 1: Full-bleed live / video / static wallpaper
                WallsFlowWallpaperLayer(
                    wallpaper: prefs.wallpaper,
                    customVideoURL: store.customVideoURL,
                    customImageURL: store.customImageURL,
                    mediaRevision: store.mediaRevision,
                    isPaused: prefs.isAnimationPaused,
                    blurRadius: prefs.blurRadius,
                    dimOpacity: prefs.dimOpacity,
                    isPrivate: isPrivate
                )

                // Layer 2: Main interactive WallsFlow dashboard
                HStack(spacing: 0) {
                    ZStack {
                        mainCanvasContent

                        // Layer 3: Real physics particle & gradual snow accumulation overlay
                        // (hit-testing disabled; cursor hover & finger swipe feed brush events)
                        if !isPrivate, prefs.particleEffect != .none {
                            WallsFlowPhysicsOverlay(
                                effect: prefs.particleEffect,
                                intensity: prefs.particleIntensity,
                                isPaused: prefs.isAnimationPaused,
                                colliders: snowColliders,
                                resetToken: store.accumulationResetToken,
                                controller: physicsController
                            )
                            .ignoresSafeArea(edges: .bottom)
                        }

                        // Compact backdrop tap target when drawer is open on iPhone
                        if isDrawerOpen && isCompact {
                            Color.black.opacity(0.35)
                                .ignoresSafeArea()
                                .onTapGesture {
                                    dismissSearchFocus()
                                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                        isDrawerOpen = false
                                    }
                                }
                                .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .coordinateSpace(name: canvasCoordinateSpace)
                    .onContinuousHover(coordinateSpace: .named(canvasCoordinateSpace)) { phase in
                        guard !isPrivate, prefs.particleEffect != .none else { return }
                        switch phase {
                        case let .active(location):
                            let now = ProcessInfo.processInfo.systemUptime
                            let velocity: CGVector
                            if let prev = lastHoverPoint {
                                let dt = max(0.008, now - lastHoverTime)
                                velocity = CGVector(
                                    dx: (location.x - prev.x) / dt,
                                    dy: (location.y - prev.y) / dt
                                )
                            } else {
                                velocity = .zero
                            }
                            lastHoverPoint = location
                            lastHoverTime = now
                            physicsController.enqueueBrush(at: location, velocity: velocity)
                        case .ended:
                            lastHoverPoint = nil
                        }
                    }
                    .onPreferenceChange(WallsFlowColliderPreferenceKey.self) { next in
                        if next != snowColliders {
                            snowColliders = next
                        }
                    }

                    // Desktop/iPad side-by-side right settings drawer (matches WallsFlow v14)
                    if isDrawerOpen && !isCompact && !isPrivate {
                        WallsFlowRightDrawer(
                            store: store,
                            timer: timer,
                            weather: weather,
                            onRequestFileImport: { showMediaImporter = true },
                            onNavigateURL: { url in
                                dismissSearchFocus()
                                onNavigate(url)
                            },
                            onOpenBrowserAppearance: onOpenAppearanceSettings,
                            onClose: {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                    isDrawerOpen = false
                                }
                            }
                        )
                        .frame(width: drawerWidth)
                        .transition(.move(edge: .trailing))
                    }
                }

                // iPhone overlay sliding right drawer
                if isDrawerOpen && isCompact && !isPrivate {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        WallsFlowRightDrawer(
                            store: store,
                            timer: timer,
                            weather: weather,
                            onRequestFileImport: { showMediaImporter = true },
                            onNavigateURL: { url in
                                dismissSearchFocus()
                                onNavigate(url)
                            },
                            onOpenBrowserAppearance: onOpenAppearanceSettings,
                            onClose: {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                    isDrawerOpen = false
                                }
                            }
                        )
                        .frame(width: drawerWidth)
                    }
                    .transition(.move(edge: .trailing))
                    .zIndex(12)
                }

                // Drag & drop wallpaper overlay
                if isDropTargeted {
                    dropOverlay
                        .zIndex(20)
                }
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
        .task(id: "\(prefs.showsWeather)-\(prefs.weatherCity)") {
            if prefs.showsWeather && !isPrivate {
                weather.refreshIfNeeded(city: prefs.weatherCity)
            }
        }
        .task(id: prefs.rotationInterval) {
            guard !isPrivate, let interval = prefs.rotationInterval.seconds else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { break }
                if !store.preferences.isAnimationPaused {
                    store.advanceWallpaperIfRotating()
                }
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

    // MARK: - Main Canvas Composition

    private var mainCanvasContent: some View {
        ZStack {
            // Non-blocking background tap target so tapping empty space dismisses
            // search focus immediately without trapping clicks on other controls.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    dismissSearchFocus()
                }

            // Centered scrollable hero (clock, weather, search bar, centered shortcuts + "+")
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: isCompact ? 18 : 22) {
                    Spacer(minLength: isCompact ? 54 : 68)

                    if isPrivate {
                        privateBadge
                    }

                    if prefs.showsClock {
                        clockSection
                    }

                    if !isPrivate && prefs.showsWeather {
                        weatherSection
                    }

                    if prefs.showsSearchBar {
                        searchBarSection
                            .padding(.top, isCompact ? 6 : 12)
                    }

                    if !isPrivate && prefs.showsShortcuts {
                        shortcutsSection
                            .padding(.top, 4)
                    } else if isPrivate {
                        privateNoticeCard
                    }

                    // Bottom clearance so scrolled content stays clear of greeting & dial
                    Spacer(minLength: isCompact ? 120 : 155)
                }
                .frame(maxWidth: 880)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, isCompact ? 16 : 36)
                .contentShape(Rectangle())
                .onTapGesture {
                    dismissSearchFocus()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .named(canvasCoordinateSpace))
                    .onChanged { value in
                        guard !isPrivate, prefs.particleEffect != .none else { return }
                        let now = ProcessInfo.processInfo.systemUptime
                        let location = value.location
                        let velocity: CGVector
                        if let prev = lastDragPoint {
                            let dt = max(0.008, now - lastDragTime)
                            velocity = CGVector(
                                dx: (location.x - prev.x) / dt,
                                dy: (location.y - prev.y) / dt
                            )
                        } else {
                            velocity = .zero
                        }
                        lastDragPoint = location
                        lastDragTime = now
                        physicsController.enqueueBrush(at: location, velocity: velocity)
                    }
                    .onEnded { value in
                        lastDragPoint = nil
                        guard let onChromeSwipe else { return }
                        if abs(value.translation.height) > 24,
                           abs(value.translation.height) > abs(value.translation.width) * 1.4 {
                            onChromeSwipe(value.translation.height)
                        }
                    }
            )

            // Top-left & Top-right minimalist circular icon-only buttons
            if !isPrivate && prefs.showsTopCornerTools {
                VStack {
                    HStack {
                        HStack(spacing: 10) {
                            // Ambient Focus Soundscape circle icon
                            Button {
                                dismissSearchFocus()
                                showSoundPopover.toggle()
                            } label: {
                                topCornerCircleIcon(
                                    symbol: audio.isPlaying ? "waveform" : "music.note",
                                    highlighted: audio.isPlaying
                                )
                            }
                            .buttonStyle(.plain)
                            .wallsFlowSnowCollider(
                                id: "top-music",
                                coordinateSpaceName: canvasCoordinateSpace,
                                maxCapHeight: 5.5,
                                insetX: 4
                            )
                            .wallsFlowPanel(isPresented: $showSoundPopover, arrowEdge: .top, detents: [.medium]) {
                                WallsFlowSoundPopover(audio: audio, glassPalette: glassPalette)
                            }
                            .help("专注环境音与白噪音")

                            // Notes & To-Do circle icon
                            Button {
                                dismissSearchFocus()
                                showNotesPopover.toggle()
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    topCornerCircleIcon(
                                        symbol: "doc.text",
                                        highlighted: false
                                    )
                                    if uncompletedTodoCount > 0 {
                                        Circle()
                                            .fill(glassPalette.accentColor)
                                            .frame(width: 7, height: 7)
                                            .offset(x: -1, y: 1)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .wallsFlowSnowCollider(
                                id: "top-notes",
                                coordinateSpaceName: canvasCoordinateSpace,
                                maxCapHeight: 5.5,
                                insetX: 4
                            )
                            .wallsFlowPanel(isPresented: $showNotesPopover, arrowEdge: .top, detents: [.medium, .large]) {
                                WallsFlowNotesPopover(store: store, glassPalette: glassPalette)
                            }
                            .help("待办清单与快捷便签")
                        }

                        Spacer()

                        // Top-right Bookmarks circle icon
                        Button {
                            dismissSearchFocus()
                            onOpenBookmarks()
                        } label: {
                            topCornerCircleIcon(symbol: "bookmark.fill", highlighted: false)
                        }
                        .buttonStyle(.plain)
                        .wallsFlowSnowCollider(
                            id: "top-bookmark",
                            coordinateSpaceName: canvasCoordinateSpace,
                            maxCapHeight: 5.5,
                            insetX: 4
                        )
                        .help("打开书签")
                    }
                    .padding(.horizontal, isCompact ? 16 : 22)
                    .padding(.top, isCompact ? 12 : 18)

                    Spacer()
                }
            }

            // Bottom-left Editorial Greeting + Bottom-right Circular Pomodoro Dial & Drawer Handle
            if !isPrivate {
                VStack {
                    Spacer()

                    HStack(alignment: .bottom, spacing: 12) {
                        if prefs.showsGreeting {
                            bottomLeftGreeting
                        }

                        Spacer(minLength: 8)

                        HStack(alignment: .bottom, spacing: 10) {
                            if prefs.showsPomodoroDial && (!isCompact || !isDrawerOpen) {
                                WallsFlowPomodoroDial(
                                    timer: timer,
                                    glassPalette: glassPalette,
                                    compact: isCompact
                                )
                                .padding(.bottom, isCompact ? 8 : 16)
                                .padding(.trailing, isCompact ? 0 : 12)
                            }

                            // Right-edge collapsible drawer tab handle (|<- / ->|)
                            Button {
                                dismissSearchFocus()
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                    isDrawerOpen.toggle()
                                }
                            } label: {
                                Image(systemName: isDrawerOpen ? "arrow.right.to.line" : "arrow.left.to.line")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .frame(width: 34, height: 34)
                                    .background {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(.ultraThinMaterial)
                                            .environment(\.colorScheme, .dark)
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.black.opacity(0.42))
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                                    }
                            }
                            .buttonStyle(.plain)
                            .wallsFlowSnowCollider(
                                id: "drawer-handle",
                                coordinateSpaceName: canvasCoordinateSpace,
                                maxCapHeight: 5.5,
                                insetX: 3
                            )
                            .help(isDrawerOpen ? "收起 WallsFlow 设置面板" : "展开 WallsFlow 设置面板")
                        }
                    }
                    .padding(.leading, isCompact ? 16 : 26)
                    .padding(.trailing, isCompact ? 12 : 12)
                    .padding(.bottom, isCompact ? 14 : 22)
                }
            }
        }
    }

    private func topCornerCircleIcon(symbol: String, highlighted: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(highlighted ? glassPalette.accentColor : .white.opacity(0.88))
            .frame(width: 36, height: 36)
            .background {
                Circle()
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                Circle()
                    .fill(highlighted ? glassPalette.tintColor.opacity(0.32) : Color.black.opacity(0.42))
                Circle()
                    .strokeBorder(
                        highlighted ? glassPalette.accentColor.opacity(0.55) : Color.white.opacity(0.15),
                        lineWidth: 0.8
                    )
            }
            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
    }

    // MARK: - Bold Iconic Clock & Date

    private var clockSection: some View {
        TimelineView(.periodic(from: .now, by: prefs.showsSeconds ? 1 : 15)) { context in
            let now = context.date
            VStack(spacing: isCompact ? 4 : 6) {
                Text(formattedClock(now))
                    .font(.system(size: isCompact ? 62 : 88, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 5)
                    .padding(.horizontal, 8)

                Text(formattedChineseDate(now))
                    .font(.system(size: isCompact ? 14 : 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.90))
                    .shadow(color: .black.opacity(0.32), radius: 6, y: 2)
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
        formatter.dateFormat = "M月d日EEEE"
        return formatter.string(from: date)
    }

    // MARK: - Compact Weather Row

    @ViewBuilder
    private var weatherSection: some View {
        if let snap = weather.snapshot {
            Button {
                weather.refreshIfNeeded(city: prefs.weatherCity, force: true)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: snap.symbolName)
                        .font(.system(size: isCompact ? 22 : 26, weight: .medium))
                        .foregroundStyle(snap.isSunnyTint ? Color(red: 1.0, green: 0.78, blue: 0.24) : .white.opacity(0.92))
                        .shadow(color: .black.opacity(0.28), radius: 6, y: 2)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(snap.temperatureCelsius)°C")
                            .font(.system(size: isCompact ? 17 : 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                        Text("\(snap.conditionText) · \(snap.cityDisplayName)")
                            .font(.system(size: isCompact ? 11.5 : 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                }
                .shadow(color: .black.opacity(0.32), radius: 8, y: 2)
            }
            .buttonStyle(.plain)
            .help("点击刷新天气（可在右侧面板小组件中修改城市）")
        }
    }

    // MARK: - Minimalist Frosted Search Bar

    private var searchBarSection: some View {
        let activeEngine = settings.preferences.searchEngine.activeEngine
        let selectable = settings.preferences.searchEngine.selectableEngines
        let barHeight: CGFloat = isCompact ? 42 : 44

        return HStack(spacing: 10) {
            TextField(
                "",
                text: $searchQuery,
                prompt: Text("搜索网页或输入网址…")
                    .foregroundStyle(.white.opacity(0.72))
            )
            .focused($isSearchFocused)
            .textFieldStyle(.plain)
            .font(.system(size: isCompact ? 14 : 15, weight: .regular))
            .foregroundStyle(.white)
            .tint(glassPalette.accentColor)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .onSubmit(submitSearch)
            .onKeyPress(.escape) {
                dismissSearchFocus()
                return .handled
            }

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }

            // Subtle search engine switcher + search action on trailing side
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
                Text(activeEngine.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.10), in: Capsule())
            }
            .buttonStyle(.plain)
            .help("切换搜索引擎")

            Button(action: submitSearch) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("使用 \(activeEngine.name) 搜索")
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .frame(maxWidth: 520)
        .frame(height: barHeight)
        .background {
            let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color.white.opacity(0.08))
                shape.strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
            }
            .environment(\.colorScheme, .dark)
        }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .wallsFlowSnowCollider(
            id: "search-bar",
            coordinateSpaceName: canvasCoordinateSpace,
            maxCapHeight: 7.5,
            insetX: 12
        )
    }

    private func dismissSearchFocus() {
        if isSearchFocused {
            isSearchFocused = false
        }
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }

    private func submitSearch() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            dismissSearchFocus()
            return
        }
        dismissSearchFocus()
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

    // MARK: - Centered Shortcuts Row + Centered "+" Button Underneath

    private var shortcutsSection: some View {
        let favorites = favoritesService.favorites
        let cardSize: CGFloat = isCompact ? 68 : 74
        let iconSize: CGFloat = isCompact ? 30 : 34

        return VStack(spacing: isCompact ? 12 : 14) {
            if !favorites.isEmpty {
                CenteredWrapLayout(horizontalSpacing: isCompact ? 10 : 12, verticalSpacing: isCompact ? 10 : 12) {
                    ForEach(favorites) { favorite in
                        WallsFlowShortcutCard(
                            favorite: favorite,
                            cardSize: cardSize,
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
                }
                .frame(maxWidth: 780)
            }

            // Centered subtle "+" add tile directly beneath shortcuts (WallsFlow signature)
            Button {
                dismissSearchFocus()
                showingNewFavorite = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: isCompact ? 18 : 20, weight: .light))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: isCompact ? 48 : 54, height: isCompact ? 48 : 54)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                        ZStack {
                            shape.fill(.ultraThinMaterial)
                            shape.fill(glassPalette.tintColor.opacity(0.22))
                            shape.fill(Color.black.opacity(0.28))
                            shape.strokeBorder(glassPalette.accentColor.opacity(0.32), lineWidth: 0.9)
                        }
                        .environment(\.colorScheme, .dark)
                    }
            }
            .buttonStyle(WallsFlowHoverCardStyle())
            .help("添加快捷网站")
        }
    }

    // MARK: - Bottom-Left Editorial Greeting & Daily Mantra

    private var bottomLeftGreeting: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(timeOfDayTitle())
                .font(.system(size: isCompact ? 22 : 30, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.38), radius: 10, y: 3)

            if isEditingMessage {
                HStack(spacing: 6) {
                    TextField("写下今日寄语…", text: $draftMessage)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .frame(maxWidth: isCompact ? 180 : 260)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .onSubmit {
                            store.preferences.dailyMessage = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                            isEditingMessage = false
                        }

                    Button("完成") {
                        store.preferences.dailyMessage = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                        isEditingMessage = false
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(glassPalette.tintColor, in: Capsule())
                    .buttonStyle(.plain)
                }
            } else {
                let subtitle = prefs.dailyMessage.isEmpty ? defaultMantra() : prefs.dailyMessage
                Button {
                    draftMessage = prefs.dailyMessage
                    isEditingMessage = true
                } label: {
                    Text(subtitle)
                        .font(.system(size: isCompact ? 12 : 13.5, weight: .regular).italic())
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .help("点击自定义每日一句")
            }
        }
        .padding(.bottom, isCompact ? 6 : 12)
    }

    private func timeOfDayTitle() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "早上好"
        case 11..<14: return "中午好"
        case 14..<18: return "下午好"
        case 18..<23: return "晚上好"
        default: return "夜深了"
        }
    }

    private func defaultMantra() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "晨光微启，愿今日专注从容。"
        case 11..<14: return "午间小憩，积蓄灵感再出发。"
        case 14..<18: return "保持心流，把重要的事一一落地。"
        case 18..<23: return "暮色渐浓，享受属于自己的静谧时光。"
        default: return "万籁俱寂，记得早点休息。"
        }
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
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
        }
    }

    // MARK: - Drag & Drop Overlay

    private var dropOverlay: some View {
        ZStack {
            Color.black.opacity(0.48)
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
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
            }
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
}

// MARK: - Centered Multi-Row Flow Layout (Fixes Left-Aligned Grid)

private struct CenteredWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 12
    var verticalSpacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 760
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        let totalHeight = rows.reduce(CGFloat(0)) { $0 + $1.height }
            + CGFloat(max(0, rows.count - 1)) * verticalSpacing
        let usedWidth = rows.map(\.width).max() ?? 0
        return CGSize(width: min(maxWidth, usedWidth), height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX + max(0, (bounds.width - row.width) * 0.5)
            for item in row.items {
                subviews[item.index].place(
                    at: CGPoint(x: x + item.size.width * 0.5, y: y + row.height * 0.5),
                    anchor: .center,
                    proposal: ProposedViewSize(item.size)
                )
                x += item.size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private struct Row {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for idx in subviews.indices {
            let size = subviews[idx].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            if !current.items.isEmpty && needed > maxWidth {
                rows.append(current)
                current = Row(items: [(idx, size)], width: size.width, height: size.height)
            } else {
                current.items.append((idx, size))
                current.width = needed
                current.height = max(current.height, size.height)
            }
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

// MARK: - Translucent WallsFlow Shortcut Card

private struct WallsFlowShortcutCard: View {
    let favorite: HomeFavorite
    let cardSize: CGFloat
    let iconSize: CGFloat
    let refreshToken: Int
    let onOpen: () -> Void
    let onOpenInNewTab: () -> Void
    let onEdit: () -> Void
    let onRefreshIcon: () -> Void
    let onRemove: () -> Void

    private var favoriteHost: String {
        URL(string: favorite.url)?.host ?? favorite.url
    }

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 6) {
                // Integrated borderless site icon sitting cleanly on the
                // single unified translucent glass tile (no outer double ring).
                SiteIconView(
                    host: favoriteHost,
                    size: iconSize,
                    faviconUrl: favorite.faviconUrl,
                    allowsThirdPartyLookup: true,
                    cornerRadius: 8,
                    allowsPageDiscovery: true,
                    persistentCacheKey: favorite.id,
                    refreshToken: refreshToken,
                    showsBackgroundPlate: false
                )

                Text(favorite.displayTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 6)
            .frame(width: cardSize, height: cardSize)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Color.black.opacity(0.30))
                    shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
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
            .scaleEffect(configuration.isPressed ? 0.94 : (isHovered ? 1.05 : 1.0))
            .shadow(color: .black.opacity(isHovered ? 0.36 : 0.18), radius: isHovered ? 14 : 8, y: isHovered ? 6 : 3)
            .animation(.easeOut(duration: 0.16), value: isHovered)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
