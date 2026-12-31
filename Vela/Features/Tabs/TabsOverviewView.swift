//
//  TabsOverviewView.swift
//  Vela
//
//  Unified high-resolution snapshot App Switcher tab overview for iPhone & iPad:
//  - Silky horizontal card deck with peeking adjacent cards, centered snapping,
//    and subtle depth parallax via `.visualEffect`.
//  - All cards render crisp viewport-proportional snapshots via anti-crop
//    framing while live `WKWebView` instances remain undisturbed at fullscreen
//    dimensions behind the overview (eliminating WebKit remote tile clipping,
//    layout reflow, and handoff black-screen races).
//  - Minimal top header (favicon + title, no redundant `X` button) and unified
//    full-card gestures: tap anywhere to Hero-expand into the webpage, swipe up
//    anywhere to dismiss, swipe left/right at native 120 Hz, long-press for tab
//    actions.
//  - Adjacent-card focus progression on close: removing a card glides smoothly
//    to its right-hand neighbour (or left-hand neighbour when closing the last).
//

import SwiftUI
import UIKit

struct TabsOverviewView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.browserPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.browserReduceTransparency) private var reduceTransparency
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var homePreview: UIImage? = nil
    var homePreviewTabId: String? = nil
    var keyboardInset: CGFloat = 0
    var viewportSize: CGSize = .zero
    var hiddenHeroTabId: String? = nil
    var chromeOpacity: Double = 1.0
    var onCardFramesChanged: (([String: CGRect]) -> Void)? = nil
    var onActivateWithHero: ((TabOverviewActivationRequest) -> Void)? = nil
    var onOrientationSettled: (() -> Void)? = nil
    var hints: ContextualHintStore? = nil
    var onClose: () -> Void

    @State private var showPrivateTabs = false
    @State private var didSyncMode = false
    @State private var pendingPrivateUnlock = false
    @State private var isSearching = false
    @State private var searchQuery = ""
    @State private var centeredDeckTabID: String? = nil
    @State private var didScrollInitialDeck = false
    @State private var cardFrameBox = TabOverviewCardFrameBox()
    @State private var rotationSettleTask: Task<Void, Never>? = nil
    @Namespace private var modeAnimation
    @FocusState private var searchFieldFocused: Bool

    private static let cardHeaderAllowance: CGFloat = 0
    private static let compactLandscapeCardHeaderAllowance: CGFloat = 0

    @State private var overviewSize: CGSize = .zero
    @State private var canvasSize: CGSize = .zero

    // Long-press floating edit menu state
    @State private var menuTabID: String?

    private var tabManager: TabManager { env.tabManager }

    private var displaysPrivateTabs: Bool {
        didSyncMode ? showPrivateTabs : tabManager.activeTab?.privacyMode == .private
    }

    private var currentMode: BrowserSessionPrivacyMode {
        displaysPrivateTabs ? .private : .regular
    }

    private var chromeLayout: TabOverviewChromeLayout {
        let reference = (overviewSize.width > 1 && overviewSize.height > 1) ? overviewSize : viewportSize
        return TabOverviewChromeLayout.resolve(
            containerSize: reference,
            horizontalSizeClassIsRegular: horizontalSizeClass == .regular,
            isPadIdiom: UIDevice.current.userInterfaceIdiom == .pad || UIDevice.current.userInterfaceIdiom == .mac
        )
    }

    private var isRegularWidth: Bool {
        chromeLayout == .regular
    }

    private var isCompactLandscape: Bool {
        chromeLayout == .compactLandscape
    }

    private var cardCornerRadius: CGFloat {
        switch chromeLayout {
        case .regular: return 26
        case .compactLandscape: return 18
        case .compactPortrait: return 24
        }
    }

    private var effectiveCardHeaderAllowance: CGFloat {
        isCompactLandscape ? Self.compactLandscapeCardHeaderAllowance : Self.cardHeaderAllowance
    }

    private struct OrientationKey: Equatable {
        let widthBucket: Int
        let heightBucket: Int
        let layout: TabOverviewChromeLayout
    }

    private var orientationKey: OrientationKey {
        OrientationKey(
            widthBucket: Int((overviewSize.width / 24).rounded()),
            heightBucket: Int((overviewSize.height / 24).rounded()),
            layout: chromeLayout
        )
    }

    private var visibleTabs: [BrowserTabState] {
        let tabs = displaysPrivateTabs ? tabManager.privateTabs : tabManager.regularTabs
        let realTabs = tabs.filter { !$0.isHome }
        let listed: [BrowserTabState] = realTabs.isEmpty ? tabs : realTabs
        guard !searchQuery.isEmpty else { return listed }
        return listed.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(searchQuery)
                || $0.displayHost.localizedCaseInsensitiveContains(searchQuery)
        }
    }

    private func overviewTabCount(_ mode: BrowserSessionPrivacyMode) -> Int {
        let tabs = mode == .private ? tabManager.privateTabs : tabManager.regularTabs
        let realTabs = tabs.filter { !$0.isHome }
        return realTabs.isEmpty ? (tabs.isEmpty ? 0 : 1) : realTabs.count
    }

    private var pinnedTabs: [BrowserTabState] { visibleTabs.filter(\.pinned) }
    private var unpinnedTabs: [BrowserTabState] { visibleTabs.filter { !$0.pinned } }

    var body: some View {
        let _ = env.settings.appLanguage

        Group {
            if displaysPrivateTabs && isLocked {
                lockedState
            } else {
                contentStack
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { backgroundLayer }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: TabOverviewSizeKey.self,
                    value: proxy.size
                )
            }
        }
        .onPreferenceChange(TabOverviewSizeKey.self) { size in
            overviewSize = size
        }
        .overlay(alignment: .topLeading) {
            tabMenuLayer
        }
        .onChange(of: unpinnedTabs.map(\.id)) { oldIDs, newIDs in
            if let menuTabID, !newIDs.contains(menuTabID) {
                closeTabMenu()
            }
            if let centered = centeredDeckTabID, !newIDs.contains(centered) {
                if let candidate = TabOverviewMetrics.nextCenteredTabID(afterClosing: centered, in: oldIDs),
                   newIDs.contains(candidate) {
                    centeredDeckTabID = candidate
                } else {
                    centeredDeckTabID = newIDs.first
                }
            }
        }
        .task { await prepare() }
        .onDisappear {
            rotationSettleTask?.cancel()
            rotationSettleTask = nil
        }
        .sheet(isPresented: $pendingPrivateUnlock) {
            PrivateUnlockSheet(
                onUnlock: { pendingPrivateUnlock = false },
                onCancel: {
                    showPrivateTabs = false
                    pendingPrivateUnlock = false
                }
            )
            .environment(\.locale, env.settings.resolvedLocale)
            .environment(\.layoutDirection, env.settings.appLanguage.resolvedLayoutDirection())
        }
    }

    private var isLocked: Bool {
        env.requiresPrivateAuthentication
    }

    // MARK: - Background

    private var backgroundLayer: some View {
        ZStack {
            if reduceTransparency {
                palette.surface
            } else {
                Rectangle().fill(.ultraThinMaterial)
                palette.chromeBackground.opacity(0.16)
                palette.surface.opacity(0.14)
            }
        }
        .opacity(chromeOpacity)
        .ignoresSafeArea()
    }

    // MARK: - Content Shell

    private var contentStack: some View {
        VStack(spacing: 0) {
            switch chromeLayout {
            case .regular:
                regularHeader
                    .opacity(chromeOpacity)
            case .compactLandscape:
                compactLandscapeHeader
                    .opacity(chromeOpacity)
            case .compactPortrait:
                compactHeader
                    .opacity(chromeOpacity)
            }

            if isSearching {
                searchField
                    .opacity(chromeOpacity)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if !pinnedTabs.isEmpty {
                pinnedRail
                    .opacity(chromeOpacity)
            }

            if unpinnedTabs.isEmpty && pinnedTabs.isEmpty {
                emptyState
                    .opacity(chromeOpacity)
            } else if unpinnedTabs.isEmpty {
                pinnedOnlyHint
                    .opacity(chromeOpacity)
            } else {
                deckCarousel
            }

            if !unpinnedTabs.isEmpty, !isSearching, keyboardInset < 1,
               hints?.shouldShow(.tabDeckGestures) == true {
                ContextualHintCard(hint: .tabDeckGestures) {
                    withAnimation(BrowserMotion.notice(reduceMotion)) {
                        hints?.markSeen(.tabDeckGestures)
                    }
                }
                .padding(.horizontal, isRegularWidth ? 28 : 16)
                .padding(.bottom, chromeLayout == .compactPortrait ? 4 : 10)
                .opacity(chromeOpacity)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }

            if chromeLayout == .compactPortrait && keyboardInset < 1 {
                compactBottomDock
                    .opacity(chromeOpacity)
            }
        }
        .animation(BrowserMotion.layout(reduceMotion), value: isSearching)
    }

    // MARK: - Regular (iPad) Single-Row Header

    private var regularHeader: some View {
        ZStack {
            modePill

            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Text("标签页")
                        .font(.title2.bold())
                        .foregroundStyle(palette.primaryText)

                    Text(dockStatusLabel)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(palette.secondaryText)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .overviewGlass(Capsule())
                }

                Spacer(minLength: 16)

                HStack(spacing: 8) {
                    searchToggleButton
                    newTabHeaderButton
                    overflowMenu
                    doneButton
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // MARK: - Compact Landscape (iPhone Landscape) Slim Single-Row Header

    private var compactLandscapeHeader: some View {
        HStack(spacing: 8) {
            modePill

            Text(dockStatusLabel)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .overviewGlass(Capsule())

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                searchToggleButton
                newTabHeaderButton
                overflowMenu
                doneButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    // MARK: - Compact (iPhone) Header & Bottom Dock

    private var compactHeader: some View {
        HStack(spacing: 10) {
            modePill

            Spacer(minLength: 4)

            searchToggleButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var compactBottomDock: some View {
        HStack(spacing: 12) {
            Button(action: addTab) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .frame(width: 48, height: 48)
                    .browserFloatingChrome(
                        radius: 24,
                        material: .regularMaterial,
                        tintStrength: 0.32,
                        elevation: .card
                    )
            }
            .buttonStyle(JellyPressButtonStyle())
            .accessibilityLabel("新建标签页")

            Spacer(minLength: 8)

            Menu {
                overflowMenuContent
            } label: {
                HStack(spacing: 7) {
                    Text(dockStatusLabel)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(palette.primaryText)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.horizontal, 16)
                .frame(height: 44)
                .browserFloatingChrome(
                    radius: 22,
                    material: .regularMaterial,
                    tintStrength: 0.32,
                    elevation: .card
                )
            }
            .accessibilityLabel("标签页操作")

            Spacer(minLength: 8)

            Button(action: finishOverview) {
                Text("完成")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 20)
                    .frame(height: 48)
                    .background(palette.accent, in: Capsule())
                    .shadow(color: palette.accent.opacity(0.28), radius: 10, y: 4)
            }
            .buttonStyle(JellyPressButtonStyle())
            .accessibilityLabel("完成")
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var dockStatusLabel: String {
        guard !unpinnedTabs.isEmpty else {
            return String(
                localized: "\(overviewTabCount(currentMode)) 个标签页",
                bundle: AppLocalization.currentBundle,
                locale: AppLocalization.currentLocale
            )
        }
        if let centered = centeredDeckTabID,
           let idx = unpinnedTabs.firstIndex(where: { $0.id == centered }) {
            return "\(idx + 1) / \(unpinnedTabs.count)"
        }
        return "1 / \(unpinnedTabs.count)"
    }

    // MARK: - Shared Header Controls

    private var headerControlSize: CGFloat {
        isCompactLandscape ? 34 : 40
    }

    private var searchToggleButton: some View {
        Button {
            closeTabMenu()
            if isSearching {
                withAnimation(BrowserMotion.layout(reduceMotion)) {
                    isSearching = false
                }
                searchQuery = ""
            } else {
                withAnimation(BrowserMotion.layout(reduceMotion)) {
                    isSearching = true
                }
                DispatchQueue.main.async { searchFieldFocused = true }
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: isCompactLandscape ? 13.5 : 15, weight: .semibold))
                .foregroundStyle(isSearching ? palette.onAccent : palette.primaryText)
                .frame(width: headerControlSize, height: headerControlSize)
                .background {
                    if isSearching {
                        Circle().fill(palette.accent)
                    } else {
                        Circle().fill(Color.clear).overviewGlass(Circle())
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(JellyPressButtonStyle())
        .hoverEffect(.highlight)
        .accessibilityLabel("搜索标签页")
    }

    private var newTabHeaderButton: some View {
        Button(action: addTab) {
            Image(systemName: "plus")
                .font(.system(size: isCompactLandscape ? 14.5 : 16, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .frame(width: headerControlSize, height: headerControlSize)
                .overviewGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(JellyPressButtonStyle())
        .hoverEffect(.highlight)
        .accessibilityLabel("新建标签页")
    }

    private var doneButton: some View {
        Button(action: finishOverview) {
            Text("完成")
                .font(isCompactLandscape ? .footnote.weight(.semibold) : .subheadline.weight(.semibold))
                .foregroundStyle(palette.onAccent)
                .padding(.horizontal, isCompactLandscape ? 13 : 16)
                .frame(height: headerControlSize)
                .background(palette.accent, in: Capsule())
        }
        .buttonStyle(JellyPressButtonStyle())
        .hoverEffect(.highlight)
        .accessibilityLabel("完成")
    }

    @ViewBuilder
    private var overflowMenuContent: some View {
        Button {
            if tabManager.reopenLastClosedTab(privacyMode: currentMode) != nil {
                onClose()
            }
        } label: {
            Label("重新打开关闭的标签页", systemImage: "arrow.uturn.backward")
        }
        .disabled(tabManager.recentlyClosed.allSatisfy { $0.privacyMode != currentMode })

        Button(role: .destructive) {
            closeTabMenu()
            withAnimation(BrowserMotion.layout(reduceMotion)) {
                tabManager.closeAllTabs(privacyMode: currentMode)
            }
        } label: {
            Label("关闭全部标签页", systemImage: "trash")
        }
        .disabled(visibleTabs.isEmpty)
    }

    private var overflowMenu: some View {
        Menu {
            overflowMenuContent
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: isCompactLandscape ? 13.5 : 15, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .frame(width: headerControlSize, height: headerControlSize)
                .overviewGlass(Circle())
        }
        .hoverEffect(.highlight)
        .accessibilityLabel("标签页操作")
    }

    private var modePill: some View {
        HStack(spacing: 4) {
            modeSegment(
                title: String(localized: "普通", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale),
                count: overviewTabCount(.regular),
                isActive: !displaysPrivateTabs
            ) {
                switchMode(to: false)
            }
            modeSegment(
                title: String(localized: "无痕", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale),
                count: overviewTabCount(.private),
                isActive: displaysPrivateTabs
            ) {
                switchMode(to: true)
            }
        }
        .padding(3)
        .overviewGlass(Capsule())
    }

    private func modeSegment(
        title: String,
        count: Int,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                Text("\(count)")
                    .monospacedDigit()
                    .opacity(0.65)
            }
            .font(.footnote)
            .fontWeight(isActive ? .semibold : .regular)
            .foregroundStyle(isActive ? palette.primaryText : palette.secondaryText)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background {
                if isActive {
                    if reduceMotion {
                        Capsule().fill(palette.card)
                    } else {
                        Capsule().fill(palette.card).matchedGeometryEffect(id: "mode", in: modeAnimation)
                    }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)标签页，\(count) 个")
    }

    private func switchMode(to isPrivate: Bool) {
        guard isPrivate != displaysPrivateTabs else { return }
        closeTabMenu()
        withAnimation(BrowserMotion.layout(reduceMotion)) {
            showPrivateTabs = isPrivate
            searchQuery = ""
            isSearching = false
            didScrollInitialDeck = false
        }
        if isPrivate && isLocked {
            pendingPrivateUnlock = true
        }
    }

    private var searchField: some View {
        HStack(spacing: BrowserSpacing.compact) {
            HStack(spacing: BrowserSpacing.tight) {
                Image(systemName: "magnifyingglass")
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryText)
                TextField("搜索标签页", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .focused($searchFieldFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .overviewGlass(Capsule())

            Button {
                withAnimation(BrowserMotion.layout(reduceMotion)) {
                    isSearching = false
                    searchQuery = ""
                }
            } label: {
                Text("取消")
                    .font(.subheadline)
                    .foregroundStyle(palette.accent)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: isRegularWidth ? 520 : .infinity)
        .padding(.horizontal, isRegularWidth ? 28 : 16)
        .padding(.bottom, 8)
    }

    private var pinnedRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BrowserSpacing.tight) {
                ForEach(pinnedTabs) { tab in
                    Button {
                        activate(tab)
                    } label: {
                        HStack(spacing: BrowserSpacing.tight) {
                            if tab.privacyMode == .private {
                                Image(systemName: "eyeglasses")
                            } else if !tab.isHome {
                                SiteIconView(
                                    host: tab.displayHost,
                                    size: 16,
                                    faviconUrl: tab.faviconUrl.isEmpty ? nil : tab.faviconUrl,
                                    allowsThirdPartyLookup: tab.privacyMode != .private
                                )
                            }
                            Text(tab.privacyMode == .private
                                 ? String(localized: "无痕标签", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
                                 : (tab.displayHost.isEmpty ? tab.displayTitle : tab.displayHost))
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(.horizontal, BrowserSpacing.row)
                        .frame(minHeight: 36)
                        .overviewGlass(Capsule())
                    }
                    .buttonStyle(JellyPressButtonStyle())
                    .hoverEffect(.highlight)
                    .contextMenu {
                        Button("取消固定", systemImage: "pin.slash") {
                            tabManager.setPinned(false, id: tab.id)
                        }
                        Button("关闭标签页", systemImage: "xmark", role: .destructive) {
                            withAnimation(BrowserMotion.layout(reduceMotion)) {
                                tabManager.closeTab(id: tab.id, preferAdjacent: true)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, isRegularWidth ? 28 : 16)
        }
        .padding(.bottom, 6)
    }

    // MARK: - Horizontal App Switcher Card Deck

    private var deckCarousel: some View {
        GeometryReader { geo in
            let available = CGSize(
                width: geo.size.width,
                height: max(160, geo.size.height - keyboardInset)
            )
            let overviewHasSize = overviewSize.width > 1 && overviewSize.height > 1
            let viewportHasSize = viewportSize.width > 1 && viewportSize.height > 1
            let orientationsMatch = !overviewHasSize || !viewportHasSize
                || ((viewportSize.width > viewportSize.height) == (overviewSize.width > overviewSize.height))
            let effectiveContainerSize: CGSize = (viewportHasSize && orientationsMatch)
                ? viewportSize
                : (overviewHasSize ? overviewSize : available)

            let sizing = TabOverviewMetrics.deckCardSizing(
                availableSize: available,
                containerSize: effectiveContainerSize,
                isRegularWidth: isRegularWidth,
                headerAllowance: effectiveCardHeaderAllowance,
                chromeLayout: chromeLayout
            )
            let bucket = Int((sizing.aspect * 100).rounded())
            let isMotionReduced = reduceMotion
            let fallbackViewportWidth = available.width
            let heroSpread = CGFloat(max(0, min(1, 1.0 - chromeOpacity)))
            let activeCenteredID = centeredDeckTabID ?? unpinnedTabs.first?.id

            ScrollViewReader { scrollProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: sizing.cardSpacing) {
                        ForEach(unpinnedTabs) { tab in
                            let isCentered = tab.id == activeCenteredID
                            TabOverviewCardItem(
                                tab: tab,
                                cardWidth: sizing.cardWidth,
                                faceHeight: sizing.faceHeight,
                                cellHeight: sizing.cellHeight,
                                aspect: sizing.aspect,
                                aspectBucket: bucket,
                                cornerRadius: cardCornerRadius,
                                isCompactHeader: isCompactLandscape,
                                isActive: tab.id == tabManager.activeTabId,
                                isCentered: isCentered,
                                isHeroHidden: tab.id == hiddenHeroTabId,
                                chromeOpacity: chromeOpacity,
                                blurPreview: tab.privacyMode == .private && env.settings.preferences.blurPrivateTabPreviews,
                                homePreview: tab.id == homePreviewTabId ? homePreview : nil,
                                isSwipeUpEnabled: menuTabID == nil && hiddenHeroTabId == nil,
                                onActivate: { activateCard(tab) },
                                onCommitClose: { commitCloseTab(id: tab.id) },
                                onLongPressBegan: { showTabMenu(id: tab.id) }
                            )
                            .id(tab.id)
                            .visualEffect { content, proxy in
                                let frame = proxy.frame(in: .scrollView(axis: .horizontal))
                                let viewportWidth = proxy.bounds(of: .scrollView(axis: .horizontal))?.width ?? fallbackViewportWidth
                                let signedDistance = (frame.midX - viewportWidth / 2) / max(viewportWidth, 1)
                                let absDistance = abs(signedDistance)
                                let isAway = !isMotionReduced && absDistance >= 0.025
                                let depthScale: CGFloat = isAway ? max(0.89, 1.0 - absDistance * 0.14) : 1.0
                                let heroScale: CGFloat = isMotionReduced ? 1.0 : (1.0 - heroSpread * 0.06)
                                let yArc: CGFloat = isAway ? min(18, absDistance * 16) : 0
                                let xSpread: CGFloat = isMotionReduced ? 0 : (signedDistance * heroSpread * 42)
                                let yawDegrees: Double = isAway
                                    ? Double(max(-11, min(11, -signedDistance * 10.0)))
                                    : 0
                                let opacity: Double = isAway
                                    ? max(0.76, 1.0 - Double(absDistance) * 0.28)
                                    : 1.0
                                return content
                                    .scaleEffect(depthScale * heroScale, anchor: .center)
                                    .rotation3DEffect(
                                        .degrees(yawDegrees),
                                        axis: (x: 0, y: 1, z: 0),
                                        perspective: 0.45
                                    )
                                    .offset(x: xSpread, y: yArc)
                                    .opacity(opacity)
                            }
                        }
                    }
                    .scrollTargetLayout()
                    .frame(minHeight: available.height, alignment: .center)
                    .padding(.horizontal, sizing.horizontalInset)
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $centeredDeckTabID, anchor: .center)
                .scrollClipDisabled()
                .scrollDismissesKeyboard(.interactively)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    Color.clear.preference(key: TabGridAvailableSizeKey.self, value: available)
                }
                .onPreferenceChange(TabGridAvailableSizeKey.self) { size in
                    if abs(canvasSize.width - size.width) > 0.5 || abs(canvasSize.height - size.height) > 0.5 {
                        canvasSize = size
                    }
                }
                .onPreferenceChange(TabOverviewCardFramesKey.self) { frames in
                    cardFrameBox.frames = frames
                    // Only push frame updates into the parent shell when a Hero
                    // transition is waiting for the target rect, avoiding
                    // parent view invalidation on every scroll/drag frame.
                    if hiddenHeroTabId != nil {
                        onCardFramesChanged?(frames)
                    }
                }
                .onAppear {
                    scrollDeckToActiveTabIfNeeded()
                }
                .onChange(of: displaysPrivateTabs) { _, _ in
                    scrollDeckToActiveTabIfNeeded()
                }
                .onChange(of: orientationKey) { oldKey, newKey in
                    guard oldKey.widthBucket > 0, oldKey.heightBucket > 0, oldKey != newKey else { return }
                    closeTabMenu()
                    rotationSettleTask?.cancel()
                    let targetID = centeredDeckTabID ?? unpinnedTabs.first?.id
                    rotationSettleTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 60_000_000)
                        guard !Task.isCancelled else { return }
                        if let targetID {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                                scrollProxy.scrollTo(targetID, anchor: .center)
                            }
                        }
                        try? await Task.sleep(nanoseconds: 180_000_000)
                        guard !Task.isCancelled else { return }
                        onOrientationSettled?()
                    }
                }
            }
        }
        .padding(.bottom, keyboardInset)
    }

    private func scrollDeckToActiveTabIfNeeded() {
        guard !didScrollInitialDeck else { return }
        didScrollInitialDeck = true
        if unpinnedTabs.contains(where: { $0.id == tabManager.activeTabId }) {
            centeredDeckTabID = tabManager.activeTabId
        } else {
            centeredDeckTabID = unpinnedTabs.first?.id
        }
    }

    // MARK: - Edit Menu

    @ViewBuilder
    private var tabMenuLayer: some View {
        if let anchor = tabMenuAnchor {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { closeTabMenu() }

            TabActionMenu(
                tab: anchor.tab,
                onTogglePin: {
                    closeTabMenu()
                    withAnimation(BrowserMotion.layout(reduceMotion)) {
                        tabManager.setPinned(!anchor.tab.pinned, id: anchor.tab.id)
                    }
                },
                onCopyLink: anchor.tab.isHome || anchor.tab.url.isEmpty ? nil : {
                    UIPasteboard.general.string = anchor.tab.url
                    BrowserHaptics.lightImpact()
                    closeTabMenu()
                },
                onCloseTab: {
                    closeTabMenu()
                    commitCloseTab(id: anchor.tab.id)
                }
            )
            .position(x: anchor.position.x, y: anchor.position.y)
            .transition(.scale(scale: 0.88).combined(with: .opacity))
        }
    }

    private var tabMenuAnchor: (tab: BrowserTabState, position: CGPoint)? {
        guard let id = menuTabID,
              let tab = unpinnedTabs.first(where: { $0.id == id }) else { return nil }

        let rowCount = tab.isHome || tab.url.isEmpty ? 2 : 3
        let menuSize = CGSize(width: 186, height: CGFloat(rowCount) * 44 + CGFloat(rowCount - 1) * 0.5)
        let x = overviewSize.width / 2
        let minY = menuSize.height / 2 + (isCompactLandscape ? 54 : 76)
        let maxY = max(minY, overviewSize.height - menuSize.height / 2 - 20)
        let y = min(maxY, max(minY, overviewSize.height * 0.5))
        return (tab, CGPoint(x: x, y: y))
    }

    private func showTabMenu(id: String) {
        guard unpinnedTabs.contains(where: { $0.id == id }) else { return }
        hints?.markSeen(.tabDeckGestures)
        BrowserHaptics.lightImpact()
        withAnimation(BrowserMotion.jelly(reduceMotion)) {
            menuTabID = id
        }
    }

    private func closeTabMenu() {
        guard menuTabID != nil else { return }
        withAnimation(BrowserMotion.jelly(reduceMotion)) {
            menuTabID = nil
        }
    }

    // MARK: - Empty & Locked States

    private var emptyState: some View {
        VStack(spacing: BrowserSpacing.compact) {
            Spacer()
            if searchQuery.isEmpty {
                Image(systemName: "square.on.square")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(palette.secondaryText)
                Text("没有打开的标签页")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                Button("新建标签页") {
                    addTab()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.onAccent)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(palette.accent, in: Capsule())
                .padding(.top, 6)
            } else {
                Text("没有匹配“\(searchQuery)”的标签页")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, keyboardInset)
    }

    private var pinnedOnlyHint: some View {
        VStack(spacing: 8) {
            Spacer()
            Text("所有标签页已固定在上方")
                .font(.subheadline)
                .foregroundStyle(palette.secondaryText)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var lockedState: some View {
        ScrollView {
            VStack(spacing: BrowserSpacing.regular) {
                AccentGlyphBadge(systemImage: "lock.fill", size: 64, iconSize: 28)
                Text("无痕标签页已锁定")
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                Text("需要验证身份才能查看无痕标签页。")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
                Button("解锁") { pendingPrivateUnlock = true }
                    .buttonStyle(.borderedProminent)
            }
            .padding(40)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Actions

    private func activate(_ tab: BrowserTabState) {
        closeTabMenu()
        tabManager.activateTab(id: tab.id)
        onClose()
    }

    private func activateCard(_ tab: BrowserTabState) {
        closeTabMenu()
        if let onActivateWithHero,
           let frame = cardFrameBox.frames[tab.id],
           frame.width > 40,
           frame.height > 40 {
            let blur = tab.privacyMode == .private && env.settings.preferences.blurPrivateTabPreviews
            let preview: UIImage? = tab.isHome
                ? (tab.id == homePreviewTabId ? homePreview : nil)
                : tabManager.cachedPreview(for: tab.id)
            onActivateWithHero(
                TabOverviewActivationRequest(
                    tab: tab,
                    cardFrame: frame,
                    cornerRadius: cardCornerRadius,
                    previewImage: preview,
                    isBlurred: blur
                )
            )
        } else {
            tabManager.activateTab(id: tab.id)
            onClose()
        }
    }

    /// Tapping "完成" enters whichever tab card is currently centered using
    /// the same smooth Hero expansion as tapping the card directly.
    private func finishOverview() {
        closeTabMenu()
        if let centeredID = centeredDeckTabID,
           let centeredTab = unpinnedTabs.first(where: { $0.id == centeredID }) {
            activateCard(centeredTab)
        } else if let first = unpinnedTabs.first {
            activateCard(first)
        } else {
            onClose()
        }
    }

    /// Smoothly removes a tab and shifts focus to its right-hand adjacent card
    /// (falling back to left-hand neighbour when closing the rightmost card).
    private func commitCloseTab(id: String) {
        hints?.markSeen(.tabDeckGestures)
        let orderedIDs = unpinnedTabs.map(\.id)
        let shouldUpdateCenter = centeredDeckTabID == id
        let nextCentered = shouldUpdateCenter
            ? TabOverviewMetrics.nextCenteredTabID(afterClosing: id, in: orderedIDs)
            : centeredDeckTabID

        let animation: Animation? = BrowserMotion.overviewCardDismiss(reduceMotion)
        withAnimation(animation) {
            tabManager.closeTab(id: id, preferAdjacent: true, deferCleanup: true)
            if shouldUpdateCenter {
                centeredDeckTabID = nextCentered
            }
        }
    }

    private func addTab() {
        closeTabMenu()
        let tab = tabManager.createTab(
            privacyMode: currentMode,
            openSource: .user
        )
        tabManager.activateTab(id: tab.id)
        onClose()
    }

    private func prepare() async {
        if !didSyncMode {
            didSyncMode = true
            showPrivateTabs = tabManager.activeTab?.privacyMode == .private
        }
    }
}

// MARK: - Per-Card High-Res Snapshot Preview + Isolated Swipe-Up Dismiss

private struct TabOverviewCardItem: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.browserPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var tab: BrowserTabState
    var cardWidth: CGFloat
    var faceHeight: CGFloat
    var cellHeight: CGFloat
    var aspect: CGFloat
    var aspectBucket: Int
    var cornerRadius: CGFloat
    var isCompactHeader: Bool
    var isActive: Bool
    var isCentered: Bool
    var isHeroHidden: Bool
    var chromeOpacity: Double
    var blurPreview: Bool
    var homePreview: UIImage?
    var isSwipeUpEnabled: Bool
    var onActivate: () -> Void
    var onCommitClose: () -> Void
    var onLongPressBegan: () -> Void

    @State private var dragY: CGFloat = 0
    @State private var isDismissing = false
    @State private var isArmed = false
    @State private var snapshot: UIImage?
    @State private var dismissCommitTask: Task<Void, Never>?

    private struct SnapshotTaskKey: Equatable {
        var aspectBucket: Int
        var isLoading: Bool
        var url: String
    }

    private var resolvedSnapshot: UIImage? {
        if let snapshot { return snapshot }
        return env.tabManager.cachedPreview(for: tab.id)
    }

    private var pullFraction: Double {
        min(1.0, Double(max(0, -dragY)) / Double(max(faceHeight * 0.72, 160)))
    }

    private var dismissScale: CGFloat {
        guard !reduceMotion else { return 1 }
        if isDismissing { return 0.84 }
        return 1.0 - CGFloat(pullFraction) * 0.10
    }

    private var dismissRotation: Double {
        guard !reduceMotion else { return 0 }
        if isDismissing { return -6.5 }
        return -pullFraction * 3.6
    }

    private var dismissOpacity: Double {
        if isDismissing { return 0 }
        if pullFraction <= 0.28 { return 1.0 }
        let fade = (pullFraction - 0.28) / 0.72
        return max(0.22, 1.0 - fade * 0.78)
    }

    var body: some View {
        cardFace
            .opacity(isHeroHidden ? 0 : chromeOpacity)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                TabCardGestureBridge(
                    isSwipeUpEnabled: isSwipeUpEnabled && !isDismissing,
                    isReorderEnabled: !isDismissing,
                    onTap: {
                        guard !isDismissing else { return }
                        onActivate()
                    },
                    onUpwardChanged: handleUpwardChanged,
                    onUpwardEnded: handleUpwardEnded,
                    onUpwardCancelled: handleUpwardCancelled,
                    onLongPressBegan: onLongPressBegan,
                    onLongPressDragChanged: { _ in },
                    onLongPressEnded: {}
                )
            }
            .frame(width: cardWidth, height: cellHeight)
            .offset(y: dragY)
            .rotationEffect(.degrees(dismissRotation), anchor: .center)
            .scaleEffect(dismissScale, anchor: .center)
            .opacity(dismissOpacity)
            .zIndex((dragY < -2 || isDismissing) ? 20 : 0)
            .transition(isDismissing ? .identity : .opacity)
            .task(id: SnapshotTaskKey(aspectBucket: aspectBucket, isLoading: tab.isLoading, url: tab.url)) {
                guard !tab.isHome else { return }
                if snapshot == nil {
                    snapshot = await env.tabManager.previewImage(for: tab.id)
                }
            }
            .onDisappear {
                dismissCommitTask?.cancel()
                dismissCommitTask = nil
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tab.displayTitle)
            .accessibilityHint("左右滑动切换标签页，向上轻扫关闭标签页")
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .accessibilityAction { onActivate() }
            .accessibilityAction(named: Text("关闭标签页")) {
                dismissWithAnimation()
            }
    }

    // MARK: - Borderless Full-Bleed Glass Card Face (with Integrated Title Pill)

    private var cardFace: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isFocused = isCentered || isActive

        return Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .background {
                if !isDismissing && dragY == 0 {
                    GeometryReader { faceGeo in
                        Color.clear.preference(
                            key: TabOverviewCardFramesKey.self,
                            value: [tab.id: faceGeo.frame(in: .global)]
                        )
                    }
                }
            }
            .overlay {
                GeometryReader { geo in
                    ZStack(alignment: .bottom) {
                        ZStack(alignment: .top) {
                            staticThumbnail(size: geo.size)
                                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                                .clipped()

                            if tab.isLoading && !blurPreview {
                                loadingProgressHairline
                            }
                        }

                        // Soft bottom fade so the floating identity pill stays crisp on any page
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color.black.opacity(colorScheme == .dark ? 0.24 : 0.14)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: isCompactHeader ? 48 : 64)
                        .allowsHitTesting(false)

                        TabCardFloatingTitlePill(
                            title: tab.displayTitle,
                            host: tab.displayHost,
                            faviconUrl: tab.faviconUrl,
                            isHome: tab.isHome,
                            isPrivate: tab.privacyMode == .private,
                            isBlurred: blurPreview,
                            isActive: isActive,
                            compact: isCompactHeader
                        )
                        .padding(.horizontal, isCompactHeader ? 10 : 14)
                        .padding(.bottom, isCompactHeader ? 8 : 12)
                        .allowsHitTesting(false)
                    }
                }
            }
            .clipShape(shape)
            // Delicate luminous glass specular edge instead of a heavy solid border box
            .overlay {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(
                                    colorScheme == .dark
                                        ? (isFocused ? 0.34 : 0.16)
                                        : (isFocused ? 0.78 : 0.45)
                                ),
                                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.14)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
            .background {
                // Analytic layered depth shadow on a simple opaque rounded rect
                shape
                    .fill(palette.surface)
                    .shadow(
                        color: Color.black.opacity(
                            colorScheme == .dark
                                ? (isFocused ? 0.42 : 0.24)
                                : (isFocused ? 0.18 : 0.09)
                        ),
                        radius: isFocused ? 24 : 12,
                        y: isFocused ? 12 : 5
                    )
            }
    }

    @ViewBuilder
    private func staticThumbnail(size: CGSize) -> some View {
        let currentSnapshot = resolvedSnapshot
        let pageBackground = Color(cssColor: tab.pageBackground) ?? palette.surface
        ZStack(alignment: .top) {
            if !tab.isHome, let currentSnapshot {
                TabSnapshotImageView(
                    image: currentSnapshot,
                    cardSize: size,
                    pageBackground: pageBackground,
                    blurRadius: blurPreview ? Self.previewBlurRadius : (tab.isLoading ? 10 : 0)
                )
                .overlay {
                    if tab.isLoading && !blurPreview {
                        TabCardShimmerOverlay(reduceMotion: reduceMotion)
                    }
                }
                .transition(.opacity)
            } else if tab.isHome, let homePreview {
                TabSnapshotImageView(
                    image: homePreview,
                    cardSize: size,
                    pageBackground: palette.surface,
                    blurRadius: blurPreview ? Self.previewBlurRadius : 0
                )
            } else if tab.isHome {
                HomeTabPlaceholder(isPrivate: tab.privacyMode == .private)
                    .frame(width: size.width, height: size.height)
            } else {
                TabCardLoadingPlaceholder(reduceMotion: reduceMotion)
                    .frame(width: size.width, height: size.height)
                    .transition(.opacity)
            }

            if blurPreview {
                VStack(spacing: 8) {
                    Image(systemName: "eyeglasses")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(BrowserFeedbackStyle.privateBadge)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                    Text("无痕标签页")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                }
                .frame(width: size.width, height: size.height)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: currentSnapshot != nil)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: tab.isLoading)
    }

    private var loadingProgressHairline: some View {
        GeometryReader { geo in
            let clamped = max(0.06, min(1.0, tab.estimatedProgress))
            Rectangle()
                .fill(palette.accent)
                .frame(width: geo.size.width * clamped, height: 2.2)
                .animation(.easeOut(duration: 0.18), value: clamped)
        }
        .frame(height: 2.2)
        .allowsHitTesting(false)
    }

    // MARK: - Upward Swipe-to-Dismiss Physics

    private func handleUpwardChanged(_ translationY: CGFloat, _ velocityY: CGFloat) {
        guard !isDismissing else { return }
        if translationY <= 0 {
            dragY = translationY
        } else {
            dragY = translationY * 0.16
        }
        let armed = TabOverviewMetrics.shouldCommitUpwardDismiss(
            translationY: translationY,
            velocityY: velocityY,
            cardHeight: faceHeight
        )
        if armed != isArmed {
            isArmed = armed
            if armed {
                BrowserHaptics.lightImpact()
            }
        }
    }

    private func handleUpwardEnded(_ translationY: CGFloat, _ velocityY: CGFloat) {
        guard !isDismissing else { return }
        let shouldClose = TabOverviewMetrics.shouldCommitUpwardDismiss(
            translationY: translationY,
            velocityY: velocityY,
            cardHeight: faceHeight
        )
        if shouldClose {
            commitFlyOutDismiss(velocityY: velocityY)
        } else {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                dragY = 0
                isArmed = false
            }
        }
    }

    private func handleUpwardCancelled() {
        guard !isDismissing else { return }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
            dragY = 0
            isArmed = false
        }
    }

    private func commitFlyOutDismiss(velocityY: CGFloat) {
        guard !isDismissing else { return }
        BrowserHaptics.lightImpact()
        isDismissing = true
        isArmed = false

        if reduceMotion {
            onCommitClose()
            return
        }

        let duration = TabOverviewMetrics.dismissFlyOutDuration(velocityY: velocityY)
        let targetY = -(faceHeight + 300)
        withAnimation(.easeOut(duration: duration)) {
            dragY = targetY
        }
        let removeDelay = max(0.09, duration * 0.68)
        dismissCommitTask?.cancel()
        dismissCommitTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(removeDelay))
            guard !Task.isCancelled else { return }
            onCommitClose()
        }
    }

    private func dismissWithAnimation() {
        guard !isDismissing else { return }
        BrowserHaptics.lightImpact()
        isDismissing = true
        if reduceMotion {
            onCommitClose()
            return
        }
        withAnimation(.easeOut(duration: 0.17)) {
            dragY = -(faceHeight * 0.45 + 120)
        }
        dismissCommitTask?.cancel()
        dismissCommitTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.14))
            guard !Task.isCancelled else { return }
            onCommitClose()
        }
    }

    static let previewBlurRadius: CGFloat = 30
}

// MARK: - Blurred Shimmer Loading Placeholder

private struct TabCardLoadingPlaceholder: View {
    var reduceMotion: Bool
    @Environment(\.browserPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            palette.surface
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    Circle()
                        .fill(palette.secondaryText.opacity(colorScheme == .dark ? 0.16 : 0.12))
                        .frame(width: w * 0.92, height: w * 0.92)
                        .offset(x: -w * 0.22, y: -h * 0.18)
                    Circle()
                        .fill(palette.accent.opacity(colorScheme == .dark ? 0.14 : 0.10))
                        .frame(width: w * 0.88, height: w * 0.88)
                        .offset(x: w * 0.24, y: h * 0.20)
                }
                .frame(width: w, height: h)
                .blur(radius: 26)
            }
            Rectangle()
                .fill(.ultraThinMaterial)
                .opacity(0.65)
            TabCardShimmerOverlay(reduceMotion: reduceMotion)
        }
    }
}

private struct TabCardShimmerOverlay: View {
    var reduceMotion: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var phase: CGFloat = -1.0

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let bandWidth = width * 0.85
            LinearGradient(
                colors: [
                    Color.white.opacity(0),
                    Color.white.opacity(colorScheme == .dark ? 0.18 : 0.36),
                    Color.white.opacity(0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .frame(width: bandWidth)
            .offset(x: reduceMotion ? 0 : phase * (width + bandWidth))
            .onAppear {
                guard !reduceMotion else { return }
                phase = -1.0
                withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                    phase = 1.2
                }
            }
        }
        .allowsHitTesting(false)
        .clipped()
    }
}

// MARK: - Floating Tab Action Menu

private struct TabActionMenu: View {
    @Environment(\.browserPalette) private var palette

    var tab: BrowserTabState
    var onTogglePin: () -> Void
    var onCopyLink: (() -> Void)?
    var onCloseTab: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            row(
                tab.pinned
                    ? String(localized: "取消固定", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
                    : String(localized: "固定标签页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale),
                tab.pinned ? "pin.slash" : "pin",
                action: onTogglePin
            )
            if let onCopyLink {
                hairline
                row(String(localized: "复制链接", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale), "doc.on.doc", action: onCopyLink)
            }
            hairline
            row(String(localized: "关闭标签页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale), "trash", tint: .red, action: onCloseTab)
        }
        .frame(width: 186)
        .browserCard(radius: 14, elevation: .floating)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.displayTitle)
    }

    private var hairline: some View {
        Rectangle()
            .fill(palette.separator)
            .frame(height: 0.5)
            .padding(.leading, 38)
    }

    private func row(
        _ title: String,
        _ symbol: String,
        tint: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(tint ?? palette.primaryText)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(JellyPressButtonStyle(pressedScale: 0.98, pressedOpacity: 0.7))
    }
}

// MARK: - Preference Keys

private struct TabOverviewSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

private struct TabGridAvailableSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

private struct TabOverviewCardFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Non-observable reference box holding live card face frames so 120 Hz
/// horizontal deck scrolling updates geometry with zero SwiftUI re-renders.
@MainActor
private final class TabOverviewCardFrameBox {
    var frames: [String: CGRect] = [:]
}

// MARK: - Private Unlock Sheet

private struct PrivateUnlockSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.browserPalette) private var palette

    var onUnlock: () -> Void
    var onCancel: () -> Void

    @State private var errorMessage: String?
    @State private var isVerifying = false

    var body: some View {
        ScrollView {
            VStack(spacing: BrowserSpacing.group) {
                AccentGlyphBadge(systemImage: "lock.shield")
                Text("验证身份")
                    .font(BrowserTypography.title)
                    .foregroundStyle(palette.primaryText)
                    .accessibilityAddTraits(.isHeader)
                Text(errorMessage ?? String(localized: "验证后可查看无痕标签页。", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale))
                    .font(BrowserTypography.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)

                Button {
                    Task { await authenticate() }
                } label: {
                    HStack(spacing: BrowserSpacing.inline) {
                        if isVerifying {
                            ProgressView().tint(palette.onAccent)
                                .accessibilityHidden(true)
                        }
                        Text(isVerifying
                             ? String(localized: "验证中…", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
                             : String(localized: "解锁", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale))
                    }
                    .frame(maxWidth: .infinity, minHeight: BrowserControlSize.touchTarget)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .disabled(isVerifying)

                Button(action: onCancel) {
                    Text("取消")
                        .frame(maxWidth: .infinity, minHeight: BrowserControlSize.touchTarget)
                }
            }
            .padding(BrowserSpacing.loose)
            .frame(maxWidth: BrowserMetrics.dialogMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(palette.surface)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await authenticate() }
    }

    private func authenticate() async {
        guard !isVerifying else { return }
        isVerifying = true
        defer { isVerifying = false }

        switch await env.requestPrivateAccess(reason: String(localized: "查看无痕标签页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)) {
        case .granted:
            errorMessage = nil
            onUnlock()
        case .unavailable:
            errorMessage = String(localized: "此设备未设置密码或生物识别，无法验证身份。", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .cancelled:
            errorMessage = String(localized: "验证已取消。可以重试，或退出无痕标签页。", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .failed:
            errorMessage = String(localized: "验证未通过。", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        }
    }
}

// MARK: - Overview Glass

private struct OverviewGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.browserReduceTransparency) private var reduceTransparency
    @Environment(\.browserPalette) private var palette

    var shape: S

    func body(content: Content) -> some View {
        content
            .background {
                if reduceTransparency || palette.visualStyle.surface == .paper {
                    shape.fill(palette.card)
                } else {
                    shape.fill(palette.visualStyle.cardMaterial)
                }
            }
            .overlay {
                shape.strokeBorder(
                    palette.cardStroke,
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
            }
    }
}

private extension View {
    func overviewGlass<S: InsettableShape>(_ shape: S) -> some View {
        modifier(OverviewGlass(shape: shape))
    }
}

private struct HomeTabPlaceholder: View {
    var isPrivate: Bool
    @Environment(\.browserPalette) private var palette

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    palette.surface,
                    palette.accent.opacity(isPrivate ? 0.14 : 0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 10) {
                Image(systemName: isPrivate ? "eyeglasses" : "house.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(isPrivate ? BrowserFeedbackStyle.privateBadge : palette.accent)
                    .frame(width: 52, height: 52)
                    .background(
                        (isPrivate ? BrowserFeedbackStyle.privateBadge : palette.accent).opacity(0.14),
                        in: Circle()
                    )
                Text(isPrivate
                     ? String(localized: "无痕主页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
                     : String(localized: "主页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }
}
