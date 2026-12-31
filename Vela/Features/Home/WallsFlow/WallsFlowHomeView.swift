//
//  WallsFlowHomeView.swift
//  Vela
//
//  WallsFlow New Tab homepage across iPhone, iPad, and macOS:
//  - Adaptive Light & Dark glass theming
//  - Independently toggleable top corner icons (Focus Soundscape, Notes, Bookmarks)
//  - Bold centered clock with exact typographic cap-height physics collider,
//    Chinese date, and instant keyless Open-Meteo weather
//  - Minimalist frosted search bar with clean focus dismissal (tap outside / Esc)
//  - Unified single-layer glass shortcut cards + centered "+" tile underneath
//  - Bottom-left editorial greeting & daily mantra
//  - Redesigned Liquid Glass Pomodoro pill (expandable focus mode + study log)
//  - Flush right-edge wall-hugging settings drawer handle & sliding drawer
//  - Four-season realistic physics overlay with full cursor/touch interaction
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct WallsFlowHomeView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var systemColorScheme

    let settings: SettingsService
    let favoritesService: HomeFavoritesService
    let tabManager: TabManager
    let isPrivate: Bool
    var isObscured: Bool = false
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
    @State private var isDrawerMounted: Bool = false
    @State private var drawerProgress: CGFloat = 0

    @State private var showSoundPopover = false
    @State private var showNotesPopover = false
    @State private var showMediaImporter = false
    @State private var showExpandedPomodoro = false
    @State private var showStudyHistory = false

    @State private var editingFavorite: HomeFavorite? = nil
    @State private var showingNewFavorite = false
    @State private var iconRefreshTokens: [String: Int] = [:]
    @State private var snowColliders: [WallsFlowColliderSurface] = []
    @State private var physicsController = WallsFlowPhysicsController()
    @State private var lastHoverPoint: CGPoint? = nil
    @State private var lastHoverTime: TimeInterval = 0
    @State private var lastDragPoint: CGPoint? = nil
    @State private var lastDragTime: TimeInterval = 0
    @State private var dragMaxHorizontalDrift: CGFloat = 0
    @State private var dragStartedInLeftEdge: Bool = false
    @FocusState private var isSearchFocused: Bool

    private static let clock24Formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let clock24SecondsFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let clock12Formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "a h:mm"
        return f
    }()

    private static let clock12SecondsFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "a h:mm:ss"
        return f
    }()

    private static let chineseDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日EEEE"
        return f
    }()

    private var effectiveAnimationsPaused: Bool {
        prefs.isAnimationPaused || isObscured
    }

    private let canvasCoordinateSpace = "vela.wallsflow.canvas"
    private var isCompact: Bool { horizontalSizeClass == .compact }
    private var prefs: WallsFlowPreferences { store.preferences }
    private var glassPalette: WallsFlowGlassPalette { prefs.glassPalette }

    /// Resolves whether the WallsFlow homepage currently renders in Light or Dark
    /// glass mode (private tabs always keep a focused dark tone).
    private var isLightTheme: Bool {
        guard !isPrivate else { return false }
        switch prefs.appearanceMode {
        case .light:
            return true
        case .dark:
            return false
        case .followApp:
            switch settings.appearanceMode {
            case .light: return true
            case .dark: return false
            case .system: return systemColorScheme == .light
            }
        }
    }

    private var heroInk: Color {
        if isLightTheme && prefs.wallpaper == .mistyForest {
            return Color(red: 0.08, green: 0.14, blue: 0.16)
        }
        return .white
    }

    private var heroSecondaryInk: Color {
        heroInk.opacity(isLightTheme && prefs.wallpaper == .mistyForest ? 0.78 : 0.86)
    }

    private var glassPrimaryInk: Color {
        isLightTheme ? Color(red: 0.10, green: 0.13, blue: 0.17) : .white
    }

    private var glassSecondaryInk: Color {
        glassPrimaryInk.opacity(isLightTheme ? 0.68 : 0.74)
    }

    private var glassFillColor: Color {
        isLightTheme ? Color.white.opacity(0.22) : Color.black.opacity(0.20)
    }

    private var glassBorderColor: Color {
        isLightTheme ? Color.white.opacity(0.68) : Color.white.opacity(0.22)
    }

    private var uncompletedTodoCount: Int {
        prefs.todos.filter { !$0.isCompleted }.count
    }

    private func setDrawerOpen(_ open: Bool) {
        dismissSearchFocus()
        isDrawerOpen = open
        if open {
            if !isDrawerMounted {
                isDrawerMounted = true
                DispatchQueue.main.async {
                    guard isDrawerOpen else { return }
                    withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
                        drawerProgress = 1
                    }
                }
            } else {
                withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
                    drawerProgress = 1
                }
            }
        } else {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                drawerProgress = 0
            } completion: {
                if !isDrawerOpen {
                    isDrawerMounted = false
                    physicsController.updateSidebarObstacle(nil)
                }
            }
        }
    }

    var body: some View {
        let _ = settings.appLanguage

        GeometryReader { viewport in
            let drawerInset: CGFloat = isCompact ? 10 : 12
            let drawerWidth: CGFloat = isCompact
                ? min(326, max(260, viewport.size.width - drawerInset * 2 - 20))
                : min(344, max(300, viewport.size.width * 0.34))

            ZStack {
                // Layer 1: Viewport-clamped full-bleed / smart-fit wallpaper
                WallsFlowWallpaperLayer(
                    wallpaper: prefs.wallpaper,
                    scaleMode: prefs.wallpaperScaleMode,
                    customVideoURL: store.customVideoURL,
                    customImageURL: store.customImageURL,
                    mediaRevision: store.mediaRevision,
                    isPaused: effectiveAnimationsPaused,
                    blurRadius: prefs.blurRadius,
                    dimOpacity: prefs.dimOpacity,
                    isLightTheme: isLightTheme,
                    isPrivate: isPrivate
                )

                // Layer 2 & 3: Full-viewport interactive dashboard + non-resizing four-season physics
                // Keeping the canvas full-viewport when the floating sidebar slides out ensures
                // existing snow/leaves on the clock, search bar, dock, and floor NEVER reset;
                // instead the sidebar's leading edge drives a real-time snowplow sweep!
                ZStack {
                    mainCanvasContent

                    if !isPrivate, prefs.particleEffect != .none {
                        WallsFlowPhysicsOverlay(
                            effect: prefs.particleEffect,
                            intensity: prefs.particleIntensity,
                            isPaused: effectiveAnimationsPaused,
                            isLightTheme: isLightTheme,
                            colliders: snowColliders,
                            resetToken: store.accumulationResetToken,
                            controller: physicsController
                        )
                        .ignoresSafeArea(edges: .bottom)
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
                .modifier(
                    SidebarSnowplowReporter(
                        progress: drawerProgress,
                        drawerWidth: drawerWidth,
                        inset: drawerInset,
                        canvasSize: viewport.size,
                        controller: physicsController
                    )
                )

                // Layer 4: Tap-outside dismiss scrim for floating drawer
                if isDrawerMounted && !isPrivate {
                    Color.black
                        .opacity(Double(drawerProgress) * (isCompact ? 0.26 : 0.08))
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            setDrawerOpen(false)
                        }
                        .allowsHitTesting(isDrawerOpen)
                        .zIndex(10)
                }

                // Layer 5: Floating rounded Liquid Glass right settings sidebar (unified across iPhone/iPad/Mac)
                if !isPrivate && isDrawerMounted {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        WallsFlowRightDrawer(
                            settings: settings,
                            store: store,
                            timer: timer,
                            weather: weather,
                            isLightTheme: isLightTheme,
                            onRequestFileImport: { showMediaImporter = true },
                            onNavigateURL: { url in
                                dismissSearchFocus()
                                onNavigate(url)
                            },
                            onOpenStudyHistory: { showStudyHistory = true },
                            onOpenBrowserAppearance: onOpenAppearanceSettings,
                            onClose: { setDrawerOpen(false) }
                        )
                        .frame(width: drawerWidth)
                        .frame(maxHeight: .infinity)
                        .padding(.vertical, drawerInset)
                        .padding(.trailing, drawerInset)
                        .offset(x: (1 - drawerProgress) * (drawerWidth + drawerInset))
                        .opacity(min(1, Double(drawerProgress) * 1.6))
                        .allowsHitTesting(isDrawerOpen)
                    }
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
        .onDisappear {
            physicsController.updateSidebarObstacle(nil)
        }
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
        .sheet(isPresented: $showExpandedPomodoro) {
            WallsFlowPomodoroExpandedSheet(
                timer: timer,
                store: store,
                glassPalette: glassPalette,
                isLightTheme: isLightTheme
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showStudyHistory) {
            WallsFlowStudyHistorySheet(
                store: store,
                glassPalette: glassPalette,
                isLightTheme: isLightTheme
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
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

            // Centered scrollable hero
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
                        // Yield the left 32pt edge cleanly to the system/app edge-swipe-back recognizer
                        if lastDragPoint == nil {
                            dragStartedInLeftEdge = value.startLocation.x < 32
                            dragMaxHorizontalDrift = 0
                        }
                        dragMaxHorizontalDrift = max(dragMaxHorizontalDrift, abs(value.translation.width))
                        guard !dragStartedInLeftEdge else { return }
                        guard !isPrivate, prefs.particleEffect != .none, !effectiveAnimationsPaused else { return }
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
                        let startedInEdge = dragStartedInLeftEdge
                        let maxHorizontal = dragMaxHorizontalDrift
                        lastDragPoint = nil
                        dragStartedInLeftEdge = false
                        dragMaxHorizontalDrift = 0
                        guard !startedInEdge, let onChromeSwipe else { return }
                        // Strict gesture intent arbitration: only toggle bottom chrome on a
                        // deliberate vertical-dominant swipe (> 64pt, minimal horizontal sweep)
                        // so snow brushing and shortcut scrolling never hide the bar accidentally.
                        let dy = abs(value.translation.height)
                        let dx = abs(value.translation.width)
                        if dy > 64, dy > dx * 2.0, maxHorizontal < 28 {
                            onChromeSwipe(value.translation.height)
                        }
                    }
            )

            // Independently toggleable top corner circular buttons (with TRUE .circle dome colliders!)
            if !isPrivate && (prefs.showsMusicButton || prefs.showsNotesButton || prefs.showsBookmarkButton) {
                VStack {
                    HStack {
                        HStack(spacing: 10) {
                            if prefs.showsMusicButton {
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
                                    shape: .circle,
                                    maxCapHeight: 5.5,
                                    insetX: 2
                                )
                                .wallsFlowPanel(isPresented: $showSoundPopover, arrowEdge: .top, detents: [.medium, .large]) {
                                    WallsFlowSoundPopover(
                                        audio: audio,
                                        glassPalette: glassPalette,
                                        isLightTheme: isLightTheme
                                    )
                                }
                                .help("专注自然声与白噪音")
                            }

                            if prefs.showsNotesButton {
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
                                                .fill(glassPalette.tintColor)
                                                .frame(width: 7, height: 7)
                                                .offset(x: -1, y: 1)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .wallsFlowSnowCollider(
                                    id: "top-notes",
                                    coordinateSpaceName: canvasCoordinateSpace,
                                    shape: .circle,
                                    maxCapHeight: 5.5,
                                    insetX: 2
                                )
                                .wallsFlowPanel(isPresented: $showNotesPopover, arrowEdge: .top, detents: [.medium, .large]) {
                                    WallsFlowNotesPopover(
                                        store: store,
                                        glassPalette: glassPalette,
                                        isLightTheme: isLightTheme
                                    )
                                }
                                .help("待办清单与快捷便签")
                            }
                        }

                        Spacer()

                        if prefs.showsBookmarkButton {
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
                                shape: .circle,
                                maxCapHeight: 5.5,
                                insetX: 2
                            )
                            .help("打开书签")
                        }
                    }
                    .padding(.horizontal, isCompact ? 16 : 22)
                    .padding(.top, isCompact ? 12 : 18)

                    Spacer()
                }
            }

            // Bottom-left Greeting + Bottom-right Redesigned Pomodoro Glass Pill
            if !isPrivate {
                VStack {
                    Spacer()

                    HStack(alignment: .bottom, spacing: 12) {
                        if prefs.showsGreeting {
                            bottomLeftGreeting
                        }

                        Spacer(minLength: 8)

                        if prefs.showsPomodoroDial && (!isCompact || !isDrawerOpen) {
                            WallsFlowPomodoroOrb(
                                timer: timer,
                                glassPalette: glassPalette,
                                isLightTheme: isLightTheme,
                                compact: isCompact,
                                onExpand: {
                                    dismissSearchFocus()
                                    showExpandedPomodoro = true
                                },
                                onOpenHistory: {
                                    dismissSearchFocus()
                                    showStudyHistory = true
                                }
                            )
                            .wallsFlowSnowCollider(
                                id: "pomodoro-orb",
                                coordinateSpaceName: canvasCoordinateSpace,
                                shape: .circle,
                                maxCapHeight: 5.5,
                                insetX: 2
                            )
                            .padding(.trailing, isCompact ? 38 : 48)
                            .padding(.bottom, isCompact ? 4 : 8)
                        }
                    }
                    .padding(.leading, isCompact ? 16 : 26)
                    .padding(.trailing, 8)
                    .padding(.bottom, isCompact ? 14 : 20)
                }

                // Flush right-edge wall-hugging drawer handle (贴壁展开按钮, trailing = 0!)
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        flushDrawerToggleHandle
                    }
                    .padding(.bottom, isCompact ? 20 : 28)
                }
            }
        }
    }

    private var flushDrawerToggleHandle: some View {
        let tabShape = UnevenRoundedRectangle(
            topLeadingRadius: 12,
            bottomLeadingRadius: 12,
            bottomTrailingRadius: 0,
            topTrailingRadius: 0,
            style: .continuous
        )
        return Button {
            setDrawerOpen(!isDrawerOpen)
        } label: {
            Image(systemName: isDrawerOpen ? "chevron.right" : "slider.horizontal.3")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(glassPrimaryInk.opacity(0.90))
                .frame(width: 34, height: 42)
                .background {
                    tabShape
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, isLightTheme ? .light : .dark)
                    tabShape
                        .fill(glassFillColor)
                    tabShape
                        .strokeBorder(glassBorderColor, lineWidth: 0.85)
                }
                .shadow(color: Color.black.opacity(isLightTheme ? 0.10 : 0.28), radius: 8, x: -2, y: 2)
        }
        .buttonStyle(.plain)
        .wallsFlowSnowCollider(
            id: "drawer-handle",
            coordinateSpaceName: canvasCoordinateSpace,
            shape: .roundedRect(cornerRadius: 12),
            maxCapHeight: 5.0,
            insetX: 2
        )
        .help(isDrawerOpen ? "收起 WallsFlow 设置面板" : "展开 WallsFlow 设置面板")
    }

    private func topCornerCircleIcon(symbol: String, highlighted: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(highlighted ? .white : glassPrimaryInk.opacity(0.90))
            .frame(width: 36, height: 36)
            .background {
                Circle()
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, isLightTheme ? .light : .dark)
                Circle()
                    .fill(highlighted ? glassPalette.tintColor.opacity(0.85) : glassFillColor)
                Circle()
                    .strokeBorder(
                        highlighted ? glassPalette.accentColor.opacity(0.65) : glassBorderColor,
                        lineWidth: 0.85
                    )
            }
            .shadow(color: Color.black.opacity(isLightTheme ? 0.10 : 0.26), radius: 8, y: 3)
    }

    // MARK: - Bold Iconic Clock & Date (with Exact Cap-Height Digit Collider)

    private var clockSection: some View {
        TimelineView(.periodic(from: .now, by: prefs.showsSeconds ? 1 : 15)) { context in
            let now = context.date
            let clockText = formattedClock(now)
            let clockFontSize: CGFloat = isCompact ? 62 : 88
            let sampledOffsets = WallsFlowColliderSurface.sampledClockContour(
                for: clockText,
                fontSize: clockFontSize,
                samples: 96
            )
            VStack(spacing: isCompact ? 4 : 6) {
                Text(clockText)
                    .font(.system(size: clockFontSize, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(heroInk)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .shadow(color: Color.black.opacity(isLightTheme ? 0.12 : 0.34), radius: 14, y: 4)
                    .padding(.horizontal, 6)
                    .wallsFlowSnowCollider(
                        id: "clock-digits",
                        coordinateSpaceName: canvasCoordinateSpace,
                        shape: .sampledContour(topOffsets: sampledOffsets),
                        maxCapHeight: 5.5,
                        insetX: 6
                    )

                Text(formattedChineseDate(now))
                    .font(.system(size: isCompact ? 14 : 16, weight: .medium))
                    .foregroundStyle(heroSecondaryInk)
                    .shadow(color: Color.black.opacity(isLightTheme ? 0.08 : 0.30), radius: 6, y: 2)
            }
        }
    }

    private func formattedClock(_ date: Date) -> String {
        if prefs.uses24HourClock {
            return (prefs.showsSeconds ? Self.clock24SecondsFormatter : Self.clock24Formatter).string(from: date)
        } else {
            return (prefs.showsSeconds ? Self.clock12SecondsFormatter : Self.clock12Formatter).string(from: date)
        }
    }

    private func formattedChineseDate(_ date: Date) -> String {
        Self.chineseDateFormatter.string(from: date)
    }

    // MARK: - Responsive Weather Row

    @ViewBuilder
    private var weatherSection: some View {
        if weather.isLoading && weather.snapshot == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(heroInk)
                Text("正在获取 \(prefs.weatherCity) 天气…")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(heroSecondaryInk)
            }
        } else if let snap = weather.snapshot {
            Button {
                weather.refreshIfNeeded(city: prefs.weatherCity, force: true)
            } label: {
                HStack(spacing: 10) {
                    if weather.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(heroInk)
                            .frame(width: 24, height: 24)
                    } else {
                        Image(systemName: snap.symbolName)
                            .font(.system(size: isCompact ? 22 : 26, weight: .medium))
                            .foregroundStyle(snap.isSunnyTint ? Color(red: 1.0, green: 0.76, blue: 0.18) : heroInk.opacity(0.92))
                            .shadow(color: Color.black.opacity(isLightTheme ? 0.10 : 0.28), radius: 6, y: 2)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(snap.temperatureCelsius)°C")
                            .font(.system(size: isCompact ? 17 : 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(heroInk)
                        Text("\(snap.conditionText) · \(snap.cityDisplayName)")
                            .font(.system(size: isCompact ? 11.5 : 12.5, weight: .medium))
                            .foregroundStyle(heroSecondaryInk)
                    }
                }
                .shadow(color: Color.black.opacity(isLightTheme ? 0.08 : 0.30), radius: 8, y: 2)
            }
            .buttonStyle(.plain)
            .help("点击立即刷新天气（可在右侧小组件面板即时切换城市）")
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
                    .foregroundStyle(glassSecondaryInk)
            )
            .focused($isSearchFocused)
            .textFieldStyle(.plain)
            .font(.system(size: isCompact ? 14 : 15, weight: .regular))
            .foregroundStyle(glassPrimaryInk)
            .tint(glassPalette.tintColor)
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
                        .foregroundStyle(glassSecondaryInk)
                }
                .buttonStyle(.plain)
            }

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
                    .foregroundStyle(glassSecondaryInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(glassPrimaryInk.opacity(0.09), in: Capsule())
            }
            .buttonStyle(.plain)
            .help("切换搜索引擎")

            Button(action: submitSearch) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(glassPrimaryInk.opacity(0.84))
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
            let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(isLightTheme ? Color.white.opacity(0.24) : Color.black.opacity(0.18))
                shape.strokeBorder(glassBorderColor, lineWidth: 0.85)
            }
            .environment(\.colorScheme, isLightTheme ? .light : .dark)
        }
        .shadow(color: Color.black.opacity(isLightTheme ? 0.10 : 0.24), radius: 14, y: 6)
        .wallsFlowSnowCollider(
            id: "search-bar",
            coordinateSpaceName: canvasCoordinateSpace,
            shape: .roundedRect(cornerRadius: 15),
            maxCapHeight: 7.5,
            insetX: 6
        )
    }

    private func dismissSearchFocus() {
        guard isSearchFocused else { return }
        isSearchFocused = false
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

    // MARK: - Independent Floating Frosted Glass Shortcut Icons + Equal-Size "+" Tile

    private var shortcutsSection: some View {
        let favorites = favoritesService.favorites
        let tileWidth: CGFloat = isCompact ? 68 : 76
        let plateSize: CGFloat = isCompact ? 50 : 56
        let plateCornerRadius: CGFloat = isCompact ? 14 : 16
        let iconArtworkSize: CGFloat = isCompact ? 28 : 32

        return CenteredWrapLayout(
            horizontalSpacing: isCompact ? 12 : 18,
            verticalSpacing: isCompact ? 14 : 18
        ) {
            ForEach(favorites) { favorite in
                WallsFlowShortcutCard(
                    favorite: favorite,
                    tileWidth: tileWidth,
                    plateSize: plateSize,
                    plateCornerRadius: plateCornerRadius,
                    iconSize: iconArtworkSize,
                    isLightTheme: isLightTheme,
                    coordinateSpaceName: canvasCoordinateSpace,
                    refreshToken: iconRefreshTokens[favorite.id] ?? 0,
                    onOpen: {
                        dismissSearchFocus()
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
                        let host = favorite.displayHost
                        let favId = favorite.id
                        HomeFavoriteIconStore.shared.remove(forKey: favId)
                        SiteIconView.clearMemoryCache()
                        Task {
                            await SiteIconDiscovery.shared.clear(forHost: host)
                            await SiteIconLoader.shared.clearFailures(forHost: host)
                            await MainActor.run {
                                iconRefreshTokens[favId, default: 0] &+= 1
                            }
                        }
                    },
                    onRemove: {
                        favoritesService.remove(id: favorite.id)
                    }
                )
            }

            // Inline "+" tile matching exact shortcut icon plate size, glass material & snow collider
            WallsFlowAddShortcutTile(
                tileWidth: tileWidth,
                plateSize: plateSize,
                plateCornerRadius: plateCornerRadius,
                isLightTheme: isLightTheme,
                coordinateSpaceName: canvasCoordinateSpace,
                action: {
                    dismissSearchFocus()
                    showingNewFavorite = true
                }
            )
        }
        .padding(.top, isCompact ? 4 : 6)
        .frame(maxWidth: 740)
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
                        .foregroundStyle(.white.opacity(0.80))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .help("点击自定义每日一句")
            }
        }
        .padding(.bottom, isCompact ? 6 : 10)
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

// MARK: - Centered Multi-Row Flow Layout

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

// MARK: - Frame-Accurate Sidebar Snowplow Reporter

/// Animates alongside the floating right sidebar so the physics engine receives
/// the drawer's exact screen-space rect on every frame of the slide animation,
/// plowing snowdrifts, autumn leaves, and summer droplets smoothly leftward.
private struct SidebarSnowplowReporter: ViewModifier, Animatable {
    var progress: CGFloat
    let drawerWidth: CGFloat
    let inset: CGFloat
    let canvasSize: CGSize
    let controller: WallsFlowPhysicsController

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let clamped = max(0, min(1, progress))
        if clamped > 0.008 && canvasSize.width > 40 && canvasSize.height > 60 {
            let totalTravel = drawerWidth + inset
            let leadingX = canvasSize.width - clamped * totalTravel
            let rect = CGRect(
                x: leadingX,
                y: inset,
                width: drawerWidth,
                height: max(60, canvasSize.height - inset * 2)
            )
            controller.updateSidebarObstacle(rect)
        } else {
            controller.updateSidebarObstacle(nil)
        }
        return content
    }
}

// MARK: - Independent Floating Translucent Frosted Shortcut Icon Tiles

/// Airy, ultra-thin frosted glass squircle plate shared by website shortcuts and
/// the inline "+" button so wallpaper color breathes cleanly around and through
/// every icon without a bulky outer glass slab.
private struct WallsFlowShortcutIconPlate<Content: View>: View {
    let plateSize: CGFloat
    let cornerRadius: CGFloat
    let isLightTheme: Bool
    let isHovered: Bool
    let colliderId: String
    let coordinateSpaceName: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            ZStack {
                shape
                    .fill(.ultraThinMaterial)
                    .opacity(isLightTheme ? (isHovered ? 0.72 : 0.60) : (isHovered ? 0.64 : 0.52))
                shape
                    .fill(
                        LinearGradient(
                            colors: isLightTheme
                                ? [
                                    Color.white.opacity(isHovered ? 0.36 : 0.24),
                                    Color.white.opacity(isHovered ? 0.14 : 0.07)
                                ]
                                : [
                                    Color.white.opacity(isHovered ? 0.18 : 0.10),
                                    Color.white.opacity(isHovered ? 0.05 : 0.02)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: isLightTheme
                                ? [
                                    Color.white.opacity(isHovered ? 0.86 : 0.70),
                                    Color.white.opacity(isHovered ? 0.32 : 0.20)
                                ]
                                : [
                                    Color.white.opacity(isHovered ? 0.44 : 0.28),
                                    Color.white.opacity(isHovered ? 0.12 : 0.06)
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            }
            .environment(\.colorScheme, isLightTheme ? .light : .dark)

            content()
        }
        .frame(width: plateSize, height: plateSize)
        .wallsFlowSnowCollider(
            id: colliderId,
            coordinateSpaceName: coordinateSpaceName,
            shape: .roundedRect(cornerRadius: cornerRadius),
            maxCapHeight: 4.8,
            insetX: 3
        )
        .shadow(
            color: Color.black.opacity(isLightTheme ? (isHovered ? 0.15 : 0.09) : (isHovered ? 0.34 : 0.22)),
            radius: isHovered ? 13 : 9,
            y: isHovered ? 6 : 4
        )
        .scaleEffect(isHovered ? 1.05 : 1.0)
        .offset(y: isHovered ? -2 : 0)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isHovered)
    }
}

private struct WallsFlowShortcutCard: View {
    let favorite: HomeFavorite
    let tileWidth: CGFloat
    let plateSize: CGFloat
    let plateCornerRadius: CGFloat
    let iconSize: CGFloat
    let isLightTheme: Bool
    let coordinateSpaceName: String
    let refreshToken: Int
    let onOpen: () -> Void
    let onOpenInNewTab: () -> Void
    let onEdit: () -> Void
    let onRefreshIcon: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 7) {
                WallsFlowShortcutIconPlate(
                    plateSize: plateSize,
                    cornerRadius: plateCornerRadius,
                    isLightTheme: isLightTheme,
                    isHovered: isHovered,
                    colliderId: "shortcut-\(favorite.id)",
                    coordinateSpaceName: coordinateSpaceName
                ) {
                    SiteIconView(
                        host: favorite.displayHost,
                        size: iconSize,
                        allowsThirdPartyLookup: true,
                        cornerRadius: iconSize * 0.26,
                        allowsPageDiscovery: true,
                        persistentCacheKey: favorite.id,
                        refreshToken: refreshToken,
                        showsBackgroundPlate: false
                    )
                    .frame(width: iconSize, height: iconSize)
                }

                Text(favorite.displayTitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isLightTheme ? Color(red: 0.09, green: 0.12, blue: 0.17).opacity(0.92) : .white.opacity(0.94))
                    .shadow(color: Color.black.opacity(isLightTheme ? 0.10 : 0.48), radius: 4, y: 1.5)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: tileWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(WallsFlowShortcutPressStyle())
        .onHover { isHovered = $0 }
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

private struct WallsFlowAddShortcutTile: View {
    let tileWidth: CGFloat
    let plateSize: CGFloat
    let plateCornerRadius: CGFloat
    let isLightTheme: Bool
    let coordinateSpaceName: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                WallsFlowShortcutIconPlate(
                    plateSize: plateSize,
                    cornerRadius: plateCornerRadius,
                    isLightTheme: isLightTheme,
                    isHovered: isHovered,
                    colliderId: "shortcut-add",
                    coordinateSpaceName: coordinateSpaceName
                ) {
                    Image(systemName: "plus")
                        .font(.system(size: plateSize * 0.36, weight: .medium))
                        .foregroundStyle(
                            isLightTheme
                                ? Color(red: 0.10, green: 0.13, blue: 0.18).opacity(isHovered ? 0.94 : 0.78)
                                : .white.opacity(isHovered ? 0.98 : 0.86)
                        )
                }

                Text("添加")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isLightTheme ? Color(red: 0.09, green: 0.12, blue: 0.17).opacity(0.84) : .white.opacity(0.86))
                    .shadow(color: Color.black.opacity(isLightTheme ? 0.10 : 0.45), radius: 4, y: 1.5)
                    .lineLimit(1)
            }
            .frame(width: tileWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(WallsFlowShortcutPressStyle())
        .onHover { isHovered = $0 }
        .help("添加快捷网站")
    }
}

private struct WallsFlowShortcutPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(.easeOut(duration: 0.11), value: configuration.isPressed)
    }
}
