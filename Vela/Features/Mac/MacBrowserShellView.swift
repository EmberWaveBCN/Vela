//
//  MacBrowserShellView.swift
//  Vela
//
//  Native macOS desktop browser chrome for Mac Catalyst (Optimize for Mac):
//  - Row 1: Horizontal tab strip cleanly below/integrated with macOS titlebar
//  - Row 2: Compact desktop navigation & centered address bar
//  - Row 3: Optional bookmarks bar
//  - Collapsible left sidebar + full-bleed content workspace underneath
//

#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit
import WebKit

extension BrowserShellView {
    /// Dedicated desktop browser layout for macOS.
    ///
    /// Unlike iPhone/iPad where floating glass chrome sits over the web view,
    /// the Mac layout stacks the tab strip, navigation bar, and bookmarks bar
    /// cleanly above the content column so websites and sticky page headers
    /// render at native 1:1 desktop proportions with zero top overlap.
    var macRoot: some View {
        VStack(spacing: 0) {
            if novelSession == nil {
                VStack(spacing: 0) {
                    macTabStrip
                    macNavigationBar
                    BookmarksBarView(
                        onNavigate: { url in
                            navigate(to: url, in: submissionTab)
                        },
                        onOpenManager: { showBookmarks = true },
                        isHidden: isShowingWallsFlowHome
                    )
                }
                .background {
                    macChromeBackdrop
                        .ignoresSafeArea(edges: .top)
                }
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(palette.separator.opacity(0.65))
                        .frame(height: 0.5)
                }
                .zIndex(2)
            }

            HStack(spacing: 0) {
                if showPadSidebar, novelSession == nil {
                    BrowserSidebarView(onClose: {
                        withAnimation(BrowserMotion.chrome(reduceMotion)) {
                            showPadSidebar = false
                        }
                    })
                    .frame(width: 264)
                    .background(palette.surface.opacity(0.96))
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(palette.separator.opacity(0.6))
                            .frame(width: 0.5)
                    }
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }

                contentSurface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        MacActionHUDOverlay(feedback: MacDesktopFeedbackStore.shared)
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay {
            if MacDesktopFeedbackStore.shared.isShortcutsOverlayVisible {
                MacShortcutsOverlay(feedback: MacDesktopFeedbackStore.shared)
                    .zIndex(50)
            }
        }
        .animation(BrowserMotion.chrome(reduceMotion), value: showPadSidebar)
        .animation(BrowserMotion.chrome(reduceMotion), value: isShowingWallsFlowHome)
        .onChange(of: showMenu) { wasOpen, isOpen in
            if wasOpen && !isOpen {
                DispatchQueue.main.async {
                    shell.performPendingMenuPresentation()
                }
            }
        }
    }

    private var macIsPrivate: Bool {
        activeTab?.privacyMode == .private
    }

    @ViewBuilder
    private var macChromeBackdrop: some View {
        if macIsPrivate {
            Color(red: 0.11, green: 0.11, blue: 0.14)
        } else {
            Rectangle()
                .fill(.bar)
        }
    }

    private var macTabsForCurrentMode: [BrowserTabState] {
        macIsPrivate ? tabManager.privateTabs : tabManager.regularTabs
    }

    // MARK: - Row 1: Horizontal Tab Strip

    private var macTabStrip: some View {
        MacTabStripHost(
            tabs: macTabsForCurrentMode,
            activeTabId: activeTab?.id,
            isPrivate: macIsPrivate,
            primaryInk: macChromePrimaryInk,
            secondaryInk: macChromeSecondaryInk,
            onSelect: { tab in tabManager.activateTab(id: tab.id) },
            onClose: { tab in tabManager.closeTab(id: tab.id, preferAdjacent: true) },
            onNewTab: { mode in tabManager.createTab(privacyMode: mode, openSource: .user) },
            onDuplicate: { tab in _ = tabManager.duplicateTab(id: tab.id) },
            onTogglePin: { tab in tabManager.setPinned(!tab.pinned, id: tab.id) },
            onCloseOthers: { tab in tabManager.closeOtherTabs(except: tab.id) },
            onReopenClosed: { mode in _ = tabManager.reopenLastClosedTab(privacyMode: mode) },
            onTogglePrivate: { Task { await env.requestPrivateBrowsingToggle() } },
            onShowOverview: { presentTabsOverview() }
        )
    }

    // MARK: - Row 2: Compact Desktop Navigation & Address Bar

    private var macNavigationBar: some View {
        let currentZoom: Int = {
            guard let tab = activeTab, !tab.isHome else { return 100 }
            return tabManager.pageZoomPercentage(for: tab.id)
        }()

        return HStack(spacing: 8) {
            // Left navigation cluster
            HStack(spacing: 2) {
                macToolbarIconButton(
                    symbol: "sidebar.left",
                    help: "显示或隐藏侧边栏 (⌃⌘S)",
                    isActive: showPadSidebar
                ) {
                    togglePadSidebar()
                }

                macToolbarIconButton(
                    symbol: "chevron.left",
                    help: "后退 (⌘[)",
                    isEnabled: canGoBackFromCurrentSurface
                ) {
                    goBack()
                }
                .contextMenu { backHistoryMenu }

                macToolbarIconButton(
                    symbol: "chevron.right",
                    help: "前进 (⌘])",
                    isEnabled: activeTab?.canGoForward ?? false
                ) {
                    env.webCoordinator.goForward()
                }

                macToolbarIconButton(
                    symbol: (activeTab?.isLoading ?? false) ? "xmark" : "arrow.clockwise",
                    help: (activeTab?.isLoading ?? false) ? "停止载入" : "重新载入 (⌘R)",
                    isEnabled: activeTab != nil && !(activeTab?.isHome ?? true)
                ) {
                    guard let tab = activeTab else { return }
                    if tab.isLoading {
                        tabManager.stopLoading(tab: tab)
                    } else {
                        reloadActiveTab()
                    }
                }

                macToolbarIconButton(
                    symbol: "house",
                    help: "主页 (⇧⌘H)",
                    isActive: activeTab?.isHome ?? false
                ) {
                    if let tab = activeTab {
                        if tab.isHome {
                            openHomeTab()
                        } else {
                            goHome(tab)
                        }
                    } else {
                        openHomeTab()
                    }
                }
            }

            Spacer(minLength: 4)

            // Centered desktop address bar
            macAddressBar(currentZoom: currentZoom)
                .frame(maxWidth: 760)

            Spacer(minLength: 4)

            // Right utility cluster
            HStack(spacing: 2) {
                macToolbarIconButton(
                    symbol: "star",
                    help: "添加到书签或主页",
                    isEnabled: canActOnPage
                ) {
                    shell.present(.addBookmarkChoice)
                }

                macToolbarIconButton(
                    symbol: "arrow.down.circle",
                    help: "下载管理 (⇧⌘J)",
                    badgeCount: activeWindowDownloads.count
                ) {
                    showDownloads = true
                }

                macToolbarIconButton(
                    symbol: "book",
                    help: "书签 (⌥⌘B)"
                ) {
                    showBookmarks = true
                }

                macToolbarIconButton(
                    symbol: "square.and.arrow.up",
                    help: "分享当前网页",
                    isEnabled: canActOnPage
                ) {
                    showShareSheet = true
                }

                macToolbarIconButton(
                    symbol: "ellipsis.circle",
                    help: "浏览器菜单",
                    isActive: showMenu
                ) {
                    showMenu.toggle()
                }
                .popover(isPresented: shell.menuBinding, arrowEdge: .top) {
                    MacBrowserMenuPopover(
                        settings: env.settings,
                        canActOnPage: canActOnPage,
                        isPrivateMode: macIsPrivate,
                        isPrivateBrowsingOn: env.settings.preferences.privateBrowsingMode ?? false,
                        isDesktopSiteOn: activeTab.flatMap { tab -> Bool? in
                            guard let host = URL(string: tab.url)?.host else { return nil }
                            return env.settings.siteDisplayMode(forPageHost: host) == .desktop
                        } ?? false,
                        zoomPercentage: currentZoom,
                        activeDownloadCount: activeWindowDownloads.count,
                        onZoomIn: {
                            if let tab = activeTab, !tab.isHome {
                                _ = tabManager.zoomIn(tabId: tab.id)
                            }
                        },
                        onZoomOut: {
                            if let tab = activeTab, !tab.isHome {
                                _ = tabManager.zoomOut(tabId: tab.id)
                            }
                        },
                        onZoomReset: {
                            if let tab = activeTab, !tab.isHome {
                                _ = tabManager.resetZoom(tabId: tab.id)
                            }
                        },
                        onNewTab: {
                            showMenu = false
                            tabManager.createTab(privacyMode: macIsPrivate ? .private : .regular, openSource: .user)
                        },
                        onPerform: handleMenuAction,
                        onOpenSettings: handleMenuSettingsDestination
                    )
                    .environment(env)
                    .environment(\.locale, env.settings.resolvedLocale)
                    .environment(\.layoutDirection, env.settings.appLanguage.resolvedLayoutDirection())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .frame(height: 44)
    }

    private func macAddressBar(currentZoom: Int) -> some View {
        let tab = activeTab
        let isHome = tab?.isHome ?? true
        let isSecure = tab.flatMap { URL(string: $0.url)?.scheme?.lowercased() } == "https"
        let displayAddress: String = {
            guard let tab, !tab.isHome else { return "" }
            if !tab.url.isEmpty {
                return tab.url
                    .replacingOccurrences(of: "https://", with: "")
                    .replacingOccurrences(of: "http://", with: "")
            }
            return tab.title
        }()

        return HStack(spacing: 8) {
            if !isHome {
                Button {
                    showSiteCapabilities = true
                } label: {
                    Image(systemName: isSecure ? "lock.fill" : "info.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSecure ? Color.green : macChromeSecondaryInk)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("网站安全与权限信息")
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(macChromeSecondaryInk)
                    .frame(width: 24, height: 24)
            }

            Button {
                omnibox.beginEditing()
            } label: {
                HStack(spacing: 6) {
                    if displayAddress.isEmpty {
                        Text(omniboxPlaceholder)
                            .font(.system(size: 13))
                            .foregroundStyle(macChromeSecondaryInk)
                            .lineLimit(1)
                    } else {
                        Text(displayAddress)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(macChromePrimaryInk)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("输入网址或搜索内容 (⌘L)")

            if currentZoom != 100, let tab, !tab.isHome {
                Button {
                    _ = tabManager.resetZoom(tabId: tab.id)
                } label: {
                    Text("\(currentZoom)%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.accent.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("点击重置网页缩放为 100% (⌘0)")
            }

            if env.settings.contentBlocker.enabled, !isHome {
                Button {
                    showSiteCapabilities = true
                } label: {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(macChromeSecondaryInk)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("广告拦截与站点防护")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(macIsPrivate ? Color.white.opacity(0.1) : palette.primaryText.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(macIsPrivate ? Color.white.opacity(0.12) : palette.separator.opacity(0.5), lineWidth: 0.75)
        )
        .overlay(alignment: .bottomLeading) {
            if let tab, tab.isLoading, tab.estimatedProgress > 0.01, tab.estimatedProgress < 0.99 {
                GeometryReader { geo in
                    Capsule()
                        .fill(palette.accent)
                        .frame(width: max(12, geo.size.width * tab.estimatedProgress), height: 2)
                }
                .frame(height: 2)
                .padding(.horizontal, 6)
            }
        }
    }

    private var macChromePrimaryInk: Color {
        macIsPrivate ? .white : palette.primaryText
    }

    private var macChromeSecondaryInk: Color {
        macIsPrivate ? Color.white.opacity(0.72) : palette.secondaryText
    }

    private var canGoBackFromCurrentSurface: Bool {
        guard let tab = activeTab else { return false }
        if tab.isHome {
            return tabManager.webView(for: tab.id) != nil
        }
        return tab.canGoBack || !tab.openerTabId.isEmpty || !tab.url.isEmpty
    }

    private func macToolbarIconButton(
        symbol: String,
        help: String,
        isEnabled: Bool = true,
        isActive: Bool = false,
        badgeCount: Int = 0,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(
                        isActive ? palette.accent : (isEnabled ? macChromePrimaryInk : macChromeSecondaryInk.opacity(0.38))
                    )
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isActive ? palette.accent.opacity(0.14) : Color.clear)
                    )

                if badgeCount > 0 {
                    Text("\(min(badgeCount, 99))")
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 14, minHeight: 14)
                        .background(palette.accent, in: Capsule())
                        .offset(x: 2, y: -1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MacHoverToolbarButtonStyle(accent: palette.accent))
        .disabled(!isEnabled)
        .help(help)
    }
}

// MARK: - Horizontal Tab Strip Host (with Traffic-Light & Fullscreen Awareness)

private struct MacTabStripHost: View {
    @Environment(\.browserPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFullScreen = false
    @Namespace private var activeTabIndicator

    let tabs: [BrowserTabState]
    let activeTabId: String?
    let isPrivate: Bool
    let primaryInk: Color
    let secondaryInk: Color
    let onSelect: (BrowserTabState) -> Void
    let onClose: (BrowserTabState) -> Void
    let onNewTab: (BrowserSessionPrivacyMode) -> Void
    let onDuplicate: (BrowserTabState) -> Void
    let onTogglePin: (BrowserTabState) -> Void
    let onCloseOthers: (BrowserTabState) -> Void
    let onReopenClosed: (BrowserSessionPrivacyMode) -> Void
    let onTogglePrivate: () -> Void
    let onShowOverview: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(tabs) { tab in
                            MacTabStripItem(
                                tab: tab,
                                isActive: tab.id == activeTabId,
                                isPrivate: isPrivate,
                                canClose: tabs.count > 1 || !tab.isHome,
                                activeIndicatorNamespace: activeTabIndicator,
                                onSelect: {
                                    withAnimation(BrowserMotion.tabStripGlide(reduceMotion)) {
                                        onSelect(tab)
                                    }
                                },
                                onClose: {
                                    withAnimation(BrowserMotion.tabStripGlide(reduceMotion)) {
                                        onClose(tab)
                                    }
                                },
                                onNewTab: {
                                    withAnimation(BrowserMotion.tabStripGlide(reduceMotion)) {
                                        onNewTab(tab.privacyMode)
                                    }
                                },
                                onDuplicate: {
                                    withAnimation(BrowserMotion.tabStripGlide(reduceMotion)) {
                                        onDuplicate(tab)
                                    }
                                },
                                onTogglePin: {
                                    withAnimation(BrowserMotion.tabStripGlide(reduceMotion)) {
                                        onTogglePin(tab)
                                    }
                                },
                                onCloseOthers: {
                                    withAnimation(BrowserMotion.tabStripGlide(reduceMotion)) {
                                        onCloseOthers(tab)
                                    }
                                },
                                onReopenClosed: {
                                    withAnimation(BrowserMotion.tabStripGlide(reduceMotion)) {
                                        onReopenClosed(tab.privacyMode)
                                    }
                                }
                            )
                            .id(tab.id)
                            .transition(
                                .asymmetric(
                                    insertion: .scale(scale: 0.88, anchor: .leading).combined(with: .opacity),
                                    removal: .scale(scale: 0.86, anchor: .center).combined(with: .opacity)
                                )
                            )
                        }

                        Button {
                            withAnimation(BrowserMotion.tabStripGlide(reduceMotion)) {
                                onNewTab(isPrivate ? .private : .regular)
                            }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(secondaryInk)
                                .frame(width: 28, height: 28)
                                .background(
                                    Circle()
                                        .fill(palette.primaryText.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                        .help("新建标签页 (⌘T)")
                    }
                    .padding(.vertical, 4)
                    .animation(BrowserMotion.tabStripGlide(reduceMotion), value: tabs.map(\.id))
                    .animation(BrowserMotion.tabStripGlide(reduceMotion), value: activeTabId)
                }
                .onChange(of: activeTabId) { _, newId in
                    if let newId {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(newId, anchor: .center)
                        }
                    }
                }
            }

            Spacer(minLength: 8)

            // Private browsing toggle pill
            Button(action: onTogglePrivate) {
                HStack(spacing: 5) {
                    Image(systemName: "eyeglasses")
                        .font(.system(size: 12, weight: .semibold))
                    Text(isPrivate ? "无痕模式" : "无痕")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(isPrivate ? Color.white : secondaryInk)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(
                    Capsule()
                        .fill(isPrivate ? Color.indigo.opacity(0.85) : palette.primaryText.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .help("切换无痕模式 (⇧⌘N)")

            // Tab overview button
            Button(action: onShowOverview) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(secondaryInk)
                    .frame(width: 28, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(palette.primaryText.opacity(0.05))
                    )
            }
            .buttonStyle(.plain)
            .help("标签页总览")
        }
        // Reserve leading clearance for macOS window traffic-light buttons in windowed mode.
        .padding(.leading, isFullScreen ? 12 : 80)
        .padding(.trailing, 12)
        .frame(height: 38)
        .background(MacFullScreenProbe(isFullScreen: $isFullScreen))
    }
}

private struct MacFullScreenProbe: UIViewRepresentable {
    @Binding var isFullScreen: Bool

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onChange = { full in
            DispatchQueue.main.async {
                if isFullScreen != full {
                    isFullScreen = full
                }
            }
        }
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.reportState()
    }

    final class ProbeView: UIView {
        var onChange: ((Bool) -> Void)?
        private var lastReported: Bool?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            reportState()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            reportState()
        }

        func reportState() {
            guard let scene = window?.windowScene else { return }
            let full = scene.isFullScreen
            if lastReported != full {
                lastReported = full
                onChange?(full)
            }
        }
    }
}

// MARK: - Horizontal Tab Strip Item

private struct MacTabStripItem: View {
    @Environment(\.browserPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let tab: BrowserTabState
    let isActive: Bool
    let isPrivate: Bool
    let canClose: Bool
    let activeIndicatorNamespace: Namespace.ID
    let onSelect: () -> Void
    let onClose: () -> Void
    let onNewTab: () -> Void
    let onDuplicate: () -> Void
    let onTogglePin: () -> Void
    let onCloseOthers: () -> Void
    let onReopenClosed: () -> Void

    private var tabLabel: String {
        if tab.isHome {
            return isPrivate ? "无痕新标签页" : "新标签页"
        }
        return tab.displayTitle
    }

    private var tabHost: String {
        URL(string: tab.url)?.host ?? ""
    }

    var body: some View {
        HStack(spacing: 6) {
            if tab.isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 14, height: 14)
            } else if tab.isHome {
                Image(systemName: isPrivate ? "eyeglasses" : "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isActive ? palette.accent : (isPrivate ? .white.opacity(0.75) : palette.secondaryText))
                    .frame(width: 14, height: 14)
            } else if !tabHost.isEmpty {
                SiteIconView(
                    host: tabHost,
                    size: 14,
                    faviconUrl: tab.faviconUrl.isEmpty ? nil : tab.faviconUrl,
                    allowsThirdPartyLookup: !isPrivate
                )
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            } else {
                Image(systemName: "globe")
                    .font(.system(size: 11))
                    .foregroundStyle(isPrivate ? .white.opacity(0.75) : palette.secondaryText)
                    .frame(width: 14, height: 14)
            }

            if !tab.pinned {
                Text(tabLabel)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(
                        isPrivate
                            ? (isActive ? Color.white : Color.white.opacity(0.72))
                            : (isActive ? palette.primaryText : palette.secondaryText)
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if tab.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(palette.accent)
            } else if canClose && (isActive || isHovered) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(isPrivate ? .white.opacity(0.75) : palette.secondaryText)
                        .frame(width: 16, height: 16)
                        .background(
                            Circle()
                                .fill((isPrivate ? Color.white : palette.primaryText).opacity(isHovered ? 0.12 : 0.06))
                        )
                }
                .buttonStyle(.plain)
                .help("关闭标签页 (⌘W)")
            }
        }
        .padding(.horizontal, tab.pinned ? 8 : 10)
        .frame(minWidth: tab.pinned ? 42 : 120, maxWidth: tab.pinned ? 54 : 210, minHeight: 28, maxHeight: 28)
        .background {
            let pill = Capsule(style: .continuous)
            if isActive {
                pill
                    .fill(isPrivate ? Color.white.opacity(0.18) : palette.card.opacity(colorScheme == .dark ? 0.85 : 0.96))
                    .overlay {
                        pill.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isPrivate || colorScheme == .dark ? 0.28 : 0.82),
                                    (isPrivate ? Color.white : palette.separator).opacity(0.24)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                    }
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.08), radius: 5, y: 2)
                    .matchedGeometryEffect(id: "mac-active-tab", in: activeIndicatorNamespace)
            } else if isHovered {
                pill
                    .fill(isPrivate ? Color.white.opacity(0.09) : palette.primaryText.opacity(0.06))
                    .transition(.opacity)
            }
        }
        .contentShape(Capsule(style: .continuous))
        .onTapGesture(perform: onSelect)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button("新建标签页", systemImage: "plus", action: onNewTab)
            Button("复制标签页", systemImage: "plus.square.on.square", action: onDuplicate)
            Button(
                tab.pinned ? "取消固定标签页" : "固定标签页",
                systemImage: tab.pinned ? "pin.slash" : "pin",
                action: onTogglePin
            )
            Divider()
            Button("重新打开关闭的标签页", systemImage: "arrow.uturn.backward", action: onReopenClosed)
            Divider()
            if canClose {
                Button("关闭标签页", systemImage: "xmark", role: .destructive, action: onClose)
            }
            Button("关闭其他标签页", systemImage: "xmark.circle", action: onCloseOthers)
        }
    }
}
#endif
