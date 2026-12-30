//
//  AppearanceSettingsView.swift
//  Vela
//
//  Refined iOS-craft appearance studio: docked real-time browser preview that
//  faithfully mirrors appearance mode, palette & material character, live
//  AmbientBackgroundView / custom wallpaper luminance, custom homepage mode &
//  transparency, and exact home tile shape/size/spacing/title geometry.
//

import SwiftUI
import UIKit
import PhotosUI

// MARK: - Appearance

struct AppearanceSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.browserPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showPhotoPicker = false

    private var backgroundImageStamp: Double? {
        env.settings.preferences.backgroundImageStamp
    }

    private var activeAppearanceMode: AppearanceMode {
        env.settings.appearanceMode
    }

    private var activeBackgroundName: String {
        if backgroundImageStamp != nil {
            return String(localized: "自定义壁纸", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        }
        return env.settings.backgroundStyle.displayName
    }

    private var surfaceCharacterName: String {
        switch palette.visualStyle.surface {
        case .glass: return String(localized: "通透玻璃", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .soft: return String(localized: "柔光材质", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .paper: return String(localized: "温润纸感", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        }
    }

    private var usesDockedPreview: Bool {
        verticalSizeClass != .compact && !dynamicTypeSize.isAccessibilitySize
    }

    private var isNativeHome: Bool {
        env.settings.customHome.mode == .native
    }

    var body: some View {
        VStack(spacing: 0) {
            if usesDockedPreview {
                dockedStudioPreviewHeader
            }

            List {
                // MARK: 1. 预览（横屏或大字号回退内联）与外观模式
                Section {
                    if !usesDockedPreview {
                        previewCardBlock
                            .listRowInsets(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                    }

                    Picker("外观模式", selection: Binding(
                        get: { env.settings.appearanceMode },
                        set: { newMode in
                            guard newMode != env.settings.appearanceMode else { return }
                            BrowserHaptics.selection()
                            env.settings.setAppearanceMode(newMode)
                        }
                    )) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                } header: {
                    if usesDockedPreview {
                        Text("外观模式")
                            .font(.footnote.weight(.medium))
                            .textCase(nil)
                    }
                }

                // MARK: 2. 主题配色
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(BrowserPalette.all) { candidate in
                                let selected = env.settings.preferences.themePaletteId == candidate.id
                                PaletteTokenButton(
                                    palette: candidate,
                                    isSelected: selected
                                ) {
                                    BrowserHaptics.selection()
                                    withAnimation(BrowserMotion.press(reduceMotion)) {
                                        env.settings.update { $0.themePaletteId = candidate.id }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                    .listRowInsets(EdgeInsets())
                } header: {
                    HStack {
                        Text("主题配色")
                        Spacer()
                        Text("\(palette.displayName) · \(surfaceCharacterName)")
                            .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    }
                    .font(.footnote.weight(.medium))
                    .textCase(nil)
                }

                // MARK: 3. 全局背景
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 11) {
                            if let customImage = BackgroundImageStore.load(stamp: backgroundImageStamp) {
                                WallpaperThumbButton(
                                    title: String(localized: "自定义", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale),
                                    isSelected: true,
                                    accent: palette.accent
                                ) {
                                    showPhotoPicker = true
                                } artwork: {
                                    Image(uiImage: customImage)
                                        .resizable()
                                        .scaledToFill()
                                }
                            }

                            ForEach(BrowserBackgroundStyle.allCases) { style in
                                let selected = backgroundImageStamp == nil && env.settings.backgroundStyle == style
                                WallpaperThumbButton(
                                    title: style.displayName,
                                    isSelected: selected,
                                    accent: palette.accent
                                ) {
                                    BrowserHaptics.selection()
                                    withAnimation(BrowserMotion.press(reduceMotion)) {
                                        if backgroundImageStamp != nil {
                                            BackgroundImageStore.clear()
                                            env.settings.update { $0.backgroundImageStamp = nil }
                                        }
                                        env.settings.backgroundStyle = style
                                    }
                                } artwork: {
                                    BackgroundSwatchFill(
                                        style: style,
                                        forceDark: resolvedPreviewIsDark,
                                        palette: palette
                                    )
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                    .listRowInsets(EdgeInsets())

                    Button {
                        showPhotoPicker = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.accent)
                                .frame(width: 24)
                            Text(backgroundImageStamp == nil ? String(localized: "从相册选择壁纸", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale) : String(localized: "更换自定义壁纸", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale))
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        }
                    }

                    if backgroundImageStamp != nil {
                        Button(role: .destructive) {
                            BrowserHaptics.selection()
                            withAnimation(BrowserMotion.press(reduceMotion)) {
                                BackgroundImageStore.clear()
                                env.settings.update { $0.backgroundImageStamp = nil }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "trash")
                                    .font(.system(size: 15, weight: .medium))
                                    .frame(width: 24)
                                Text("移除自定义壁纸")
                            }
                        }
                    } else if env.settings.backgroundStyle != palette.visualStyle.recommendedBackground {
                        let recommended = palette.visualStyle.recommendedBackground
                        Button {
                            BrowserHaptics.selection()
                            withAnimation(BrowserMotion.press(reduceMotion)) {
                                env.settings.backgroundStyle = recommended
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 24)
                                Text("应用「\(palette.displayName)」配套背景")
                                    .foregroundStyle(palette.primaryText)
                                Spacer()
                                Text(recommended.displayName)
                                    .font(.subheadline)
                                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("全局背景")
                        Spacer()
                        Text(activeBackgroundName)
                            .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    }
                    .font(.footnote.weight(.medium))
                    .textCase(nil)
                }

                // MARK: 4. 主页与图标
                Section {
                    #if targetEnvironment(macCatalyst)
                    Toggle(isOn: Binding(
                        get: { WallsFlowStore.shared.preferences.useWallsFlowHome },
                        set: { WallsFlowStore.shared.preferences.useWallsFlowHome = $0 }
                    )) {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles.tv")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.accent)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("WallsFlow 动态主页")
                                    .foregroundStyle(palette.primaryText)
                                Text("开启沉浸式动态壁纸、居中时钟与专注组件；关闭后使用经典极简主页")
                                    .font(.caption)
                                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                            }
                        }
                    }
                    #endif

                    NavigationLink {
                        CustomHomeSettingsView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: env.settings.customHome.mode.symbolName)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.accent)
                                .frame(width: 24)
                            Text("主页样式")
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(env.settings.customHome.mode.displayName)
                                .font(.subheadline)
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                        }
                    }

                    HStack(spacing: 12) {
                        Text("图标形状")
                            .font(.body)
                            .foregroundStyle(palette.primaryText)
                        Spacer(minLength: 12)
                        Picker("图标形状", selection: Binding(
                            get: { env.settings.preferences.homeTileShape ?? "rounded" },
                            set: { value in
                                BrowserHaptics.selection()
                                withAnimation(BrowserMotion.press(reduceMotion)) {
                                    env.settings.update { $0.homeTileShape = value }
                                }
                            }
                        )) {
                            Text("圆角").tag("rounded")
                            Text("圆形").tag("circle")
                            Text("方角").tag("square")
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 196)
                    }
                    .opacity(isNativeHome ? 1 : 0.48)
                    .disabled(!isNativeHome)

                    Toggle(isOn: Binding(
                        get: { env.settings.preferences.homeTileShowsTitle ?? false },
                        set: { value in
                            BrowserHaptics.selection()
                            withAnimation(BrowserMotion.press(reduceMotion)) {
                                env.settings.update { $0.homeTileShowsTitle = value }
                            }
                        }
                    )) {
                        Text("显示图标名称")
                            .font(.body)
                            .foregroundStyle(palette.primaryText)
                    }
                    .tint(palette.accent)
                    .opacity(isNativeHome ? 1 : 0.48)
                    .disabled(!isNativeHome)

                    VStack(spacing: 8) {
                        HStack {
                            Text("图标大小")
                                .font(.body)
                            Spacer()
                            Text("\(Int(env.settings.preferences.homeTileIconSize ?? 40)) pt")
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                        }
                        HStack(spacing: 10) {
                            Image(systemName: "square.grid.3x3")
                                .font(.caption)
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                            Slider(
                                value: Binding(
                                    get: { env.settings.preferences.homeTileIconSize ?? 40 },
                                    set: { newValue in env.settings.update { $0.homeTileIconSize = newValue } }
                                ),
                                in: 28...64,
                                step: 2
                            )
                            .tint(palette.accent)
                            Image(systemName: "square.grid.2x2")
                                .font(.subheadline)
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        }
                    }
                    .padding(.vertical, 2)
                    .opacity(isNativeHome ? 1 : 0.48)
                    .disabled(!isNativeHome)

                    VStack(spacing: 8) {
                        HStack {
                            Text("图标间距")
                                .font(.body)
                            Spacer()
                            Text("\(Int(env.settings.preferences.homeTileSpacing ?? 12)) pt")
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                        }
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.right.and.line.vertical.and.arrow.left")
                                .font(.caption)
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                            Slider(
                                value: Binding(
                                    get: { env.settings.preferences.homeTileSpacing ?? 12 },
                                    set: { newValue in env.settings.update { $0.homeTileSpacing = newValue } }
                                ),
                                in: 8...28,
                                step: 2
                            )
                            .tint(palette.accent)
                            Image(systemName: "arrow.left.and.line.vertical.and.arrow.right")
                                .font(.caption)
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        }
                    }
                    .padding(.vertical, 2)
                    .opacity(isNativeHome ? 1 : 0.48)
                    .disabled(!isNativeHome)
                } header: {
                    Text("主页与图标")
                        .font(.footnote.weight(.medium))
                        .textCase(nil)
                } footer: {
                    if !isNativeHome {
                        Text("当前使用「\(env.settings.customHome.mode.displayName)」，图标形状与尺寸选项仅在原生主页生效。")
                            .font(.caption)
                    }
                }
            }
            .settingsList()
        }
        .navigationTitle("外观")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPhotoPicker) {
            PhotoLibraryPicker { image in
                saveBackgroundImage(image)
            }
        }
    }

    private var resolvedPreviewIsDark: Bool {
        switch activeAppearanceMode {
        case .light: return false
        case .dark: return true
        case .system: return colorScheme == .dark
        }
    }

    /// Docked studio preview pinned above the scrolling settings list so every
    /// palette, wallpaper, shape, size, and spacing adjustment updates live in view.
    private var dockedStudioPreviewHeader: some View {
        VStack(spacing: 0) {
            previewCardBlock
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .background {
                    ZStack {
                        palette.chromeBackground.opacity(colorScheme == .dark ? 0.84 : 0.90)
                        Rectangle().fill(.ultraThinMaterial)
                    }
                }

            Rectangle()
                .fill(palette.separator)
                .frame(height: 0.5)
        }
    }

    private var previewCardBlock: some View {
        VStack(spacing: 10) {
            AppearanceLiveBrowserPreview(
                appearanceMode: activeAppearanceMode,
                palette: palette,
                backgroundStyle: env.settings.backgroundStyle,
                backgroundImageStamp: backgroundImageStamp
            )

            HStack(spacing: 8) {
                Text("\(activeAppearanceMode.displayName) · \(palette.displayName) · \(activeBackgroundName)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(surfaceCharacterName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        palette.accent.opacity(colorScheme == .dark ? 0.20 : 0.11),
                        in: Capsule()
                    )
            }
            .padding(.horizontal, 2)
        }
    }

    private func saveBackgroundImage(_ image: UIImage) {
        guard let stamp = BackgroundImageStore.save(image) else { return }
        env.settings.update { $0.backgroundImageStamp = stamp }
    }
}

// MARK: - Live Browser Studio Preview

struct AppearanceLiveBrowserPreview: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let appearanceMode: AppearanceMode
    let palette: BrowserPalette
    let backgroundStyle: BrowserBackgroundStyle
    let backgroundImageStamp: Double?

    /// Scale factors mapping real Home tile dimensions (28...64 pt icon, 8...28 pt spacing)
    /// linearly into the studio viewport with zero dead-zone clamping.
    static let iconScaleFactor: CGFloat = 0.52
    static let spacingScaleFactor: CGFloat = 0.62

    private struct PreviewTile: Identifiable {
        let id: String
        let letter: String
        let hex: UInt32
        let title: String
        let host: String?
    }

    private static let fallbackTiles: [PreviewTile] = [
        PreviewTile(id: "vela", letter: "V", hex: 0x2563EB, title: "Vela", host: nil),
        PreviewTile(id: "github", letter: "G", hex: 0x059669, title: "GitHub", host: nil),
        PreviewTile(id: "wiki", letter: "W", hex: 0x4F46E5, title: "Wiki", host: nil),
        PreviewTile(id: "read", letter: "阅", hex: 0xD97706, title: "阅读", host: nil),
        PreviewTile(id: "news", letter: "讯", hex: 0xDC2626, title: "资讯", host: nil),
        PreviewTile(id: "docs", letter: "D", hex: 0x0891B2, title: "文档", host: nil)
    ]

    private var previewScheme: ColorScheme {
        switch appearanceMode {
        case .light: return .light
        case .dark: return .dark
        case .system: return systemColorScheme
        }
    }

    private var isDark: Bool {
        previewScheme == .dark
    }

    private var usesTopChromeBar: Bool {
        switch env.settings.interfaceLayout {
        case .phone: return false
        case .pad: return true
        case .automatic: return (UIDevice.current.userInterfaceIdiom == .pad || UIDevice.current.userInterfaceIdiom == .mac) && horizontalSizeClass == .regular
        }
    }

    private var customImage: UIImage? {
        BackgroundImageStore.load(stamp: backgroundImageStamp)
    }

    private var customImageIsLight: Bool {
        guard let image = customImage else { return !isDark }
        return ChromeBackdrop.topStripIsLight(image) ?? !isDark
    }

    private var previewTiles: [PreviewTile] {
        let real = env.homeFavorites.favorites
        guard !real.isEmpty else { return Self.fallbackTiles }
        let paletteHexes: [UInt32] = [0x2563EB, 0x059669, 0x4F46E5, 0xD97706, 0xDC2626, 0x0891B2]
        return Array(real.prefix(8).enumerated()).map { idx, fav in
            let title = fav.displayTitle
            let initial = String(title.prefix(1)).uppercased()
            return PreviewTile(
                id: fav.id,
                letter: initial.isEmpty ? "★" : initial,
                hex: paletteHexes[idx % paletteHexes.count],
                title: title,
                host: fav.displayHost
            )
        }
    }

    /// Computes exact scaled icon radius matching `HomeTileStyle` & `HomeFavoriteTile`.
    static func resolvedPreviewIconRadius(shape: String?, scaledIconSize: CGFloat) -> CGFloat {
        switch shape ?? "rounded" {
        case "circle":
            return scaledIconSize / 2
        case "square":
            return max(1.8, 3.0 * iconScaleFactor)
        default:
            return scaledIconSize * BrowserSiteIconStyle.cornerRatio
        }
    }

    var body: some View {
        let tokens = palette.tokens(for: previewScheme)
        let preferences = env.settings.preferences
        let customHome = env.settings.customHome
        let rawIconSize = CGFloat(preferences.homeTileIconSize ?? 40)
        let previewIconSize = rawIconSize * Self.iconScaleFactor
        let rawSpacing = CGFloat(preferences.homeTileSpacing ?? 12)
        let previewSpacing = rawSpacing * Self.spacingScaleFactor
        let innerIconRadius = Self.resolvedPreviewIconRadius(
            shape: preferences.homeTileShape,
            scaledIconSize: previewIconSize
        )
        let showsTitle = preferences.homeTileShowsTitle ?? false
        let frameShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        ZStack {
            previewBackdrop(tokens: tokens)

            VStack(spacing: 0) {
                miniStatusBar(tokens: tokens)

                if usesTopChromeBar {
                    miniChromeBar(tokens: tokens)
                        .padding(.top, 5)
                }

                // Active Homepage Surface (1:1 synchronized with customHome & tile preferences)
                Group {
                    switch customHome.mode {
                    case .native:
                        nativeHomePreviewContent(
                            tokens: tokens,
                            iconSize: previewIconSize,
                            spacing: previewSpacing,
                            iconRadius: innerIconRadius,
                            showsTitle: showsTitle
                        )
                    case .customHTML:
                        customHomePreviewContent(
                            tokens: tokens,
                            badge: "HTML",
                            headline: String(localized: "自定义 HTML 主页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale),
                            subtitle: customHome.transparentBackground
                                ? String(localized: "透明背景 · 透出全局流光", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
                                : String(localized: "独立画布 · 覆盖全局背景", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale),
                            transparent: customHome.transparentBackground
                        )
                    case .customURL:
                        customHomePreviewContent(
                            tokens: tokens,
                            badge: "URL",
                            headline: customHome.normalizedCustomURL?.host
                                ?? String(localized: "自定义网址主页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale),
                            subtitle: customHome.transparentBackground
                                ? String(localized: "透明背景 · 透出全局流光", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
                                : String(localized: "网页画布 · 覆盖全局背景", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale),
                            transparent: customHome.transparentBackground
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                if !usesTopChromeBar {
                    miniChromeBar(tokens: tokens)
                        .padding(.bottom, 9)
                }
            }
        }
        .frame(height: 188)
        .clipShape(frameShape)
        .overlay {
            frameShape.strokeBorder(
                isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                lineWidth: 0.6
            )
        }
        .shadow(
            color: Color.black.opacity(isDark ? 0.28 : 0.08),
            radius: 10,
            y: 4
        )
        .environment(\.colorScheme, previewScheme)
        .animation(BrowserMotion.backdrop(reduceMotion), value: backgroundStyle)
        .animation(BrowserMotion.backdrop(reduceMotion), value: appearanceMode)
        .animation(BrowserMotion.press(reduceMotion), value: palette.id)
        .animation(BrowserMotion.press(reduceMotion), value: preferences.homeTileShape)
        .animation(BrowserMotion.press(reduceMotion), value: showsTitle)
        .animation(BrowserMotion.press(reduceMotion), value: customHome.mode)
        .animation(BrowserMotion.press(reduceMotion), value: customHome.transparentBackground)
    }

    // MARK: - Backdrop (Actual AmbientBackgroundView & Luminance-Aware Custom Image)

    @ViewBuilder
    private func previewBackdrop(tokens: BrowserColorTokens) -> some View {
        if let image = customImage {
            GeometryReader { geo in
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
        } else {
            AmbientBackgroundView()
                .environment(\.browserPalette, palette)
                .environment(\.browserBackgroundStyle, backgroundStyle)
                .environment(\.colorScheme, previewScheme)
        }
    }

    private func previewPrimaryInk(tokens: BrowserColorTokens) -> Color {
        if customImage != nil {
            return customImageIsLight ? Color(white: 0.08) : .white
        }
        return tokens.primaryText
    }

    private func miniStatusBar(tokens: BrowserColorTokens) -> some View {
        HStack {
            Text("9:41")
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            Spacer()
            HStack(spacing: 3.5) {
                Image(systemName: "wifi")
                Image(systemName: "battery.100")
            }
            .font(.system(size: 8.5, weight: .semibold))
        }
        .foregroundStyle(previewPrimaryInk(tokens: tokens).opacity(0.88))
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    // MARK: - Native Home Shelf Preview

    private func nativeHomePreviewContent(
        tokens: BrowserColorTokens,
        iconSize: CGFloat,
        spacing: CGFloat,
        iconRadius: CGFloat,
        showsTitle: Bool
    ) -> some View {
        let tilePad = max(3, BrowserSpacing.tight * Self.iconScaleFactor)
        let outerRadius = iconRadius + tilePad
        let outerFrameSize = iconSize + tilePad * 2
        let tileCellW = max(outerFrameSize + 4, 34)
        let surfaceStyle = palette.visualStyle.surface
        let hasPhoto = customImage != nil

        return GeometryReader { geo in
            let usableWidth = max(80, geo.size.width - 28)
            let cols = max(2, min(4, Int((usableWidth + spacing) / (tileCellW + spacing))))
            let maxVisible = min(previewTiles.count, cols * 2)
            let displayed = Array(previewTiles.prefix(maxVisible))
            let rowCount = Int(ceil(Double(displayed.count) / Double(cols)))

            VStack(spacing: spacing * 0.85) {
                ForEach(0..<rowCount, id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(0..<cols, id: \.self) { col in
                            let idx = row * cols + col
                            if idx < displayed.count {
                                let tile = displayed[idx]
                                VStack(spacing: 3) {
                                    // Glass / Soft / Paper outer tile frame matching HomeFavoriteTile
                                    ZStack {
                                        if let host = tile.host, !host.isEmpty {
                                            SiteIconView(
                                                host: host,
                                                size: iconSize,
                                                allowsThirdPartyLookup: false,
                                                cornerRadius: iconRadius,
                                                allowsPageDiscovery: false,
                                                persistentCacheKey: tile.id
                                            )
                                        } else {
                                            RoundedRectangle(cornerRadius: iconRadius, style: .continuous)
                                                .fill(Color(velaHex: tile.hex).gradient)
                                                .frame(width: iconSize, height: iconSize)
                                                .overlay {
                                                    Text(tile.letter)
                                                        .font(.system(size: max(8, iconSize * 0.44), weight: .bold, design: .rounded))
                                                        .foregroundStyle(.white)
                                                }
                                        }
                                    }
                                    .padding(tilePad)
                                    .background {
                                        tileHousingBackground(
                                            tokens: tokens,
                                            surface: surfaceStyle,
                                            radius: outerRadius
                                        )
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                                            .strokeBorder(
                                                surfaceStyle == .paper
                                                    ? tokens.cardStroke
                                                    : Color.white.opacity(isDark ? 0.22 : 0.65),
                                                lineWidth: 0.6
                                            )
                                    }
                                    .shadow(
                                        color: .black.opacity(isDark ? 0.26 : 0.08),
                                        radius: surfaceStyle == .paper ? 2 : 5,
                                        y: surfaceStyle == .paper ? 1 : 2
                                    )

                                    if showsTitle {
                                        Text(tile.title)
                                            .font(.system(size: 8.5, weight: .medium))
                                            .foregroundStyle(hasPhoto ? tokens.primaryText : previewPrimaryInk(tokens: tokens).opacity(0.86))
                                            .lineLimit(1)
                                            .padding(.horizontal, hasPhoto ? 4 : 0)
                                            .padding(.vertical, hasPhoto ? 1 : 0)
                                            .background(hasPhoto ? tokens.card.opacity(0.92) : Color.clear, in: Capsule())
                                            .frame(maxWidth: tileCellW + 6)
                                    }
                                }
                                .frame(width: tileCellW)
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
        }
    }

    // MARK: - Custom HTML / URL Home Preview

    private func customHomePreviewContent(
        tokens: BrowserColorTokens,
        badge: String,
        headline: String,
        subtitle: String,
        transparent: Bool
    ) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: min(14, palette.visualStyle.cardRadius * 0.72), style: .continuous)
        return ZStack {
            if !transparent {
                tokens.surface
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text(badge)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(tokens.onAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(tokens.accent, in: Capsule())

                    Text(headline)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(transparent ? previewPrimaryInk(tokens: tokens) : tokens.primaryText)
                        .lineLimit(1)
                }

                // Miniature HTML/Web dashboard blocks
                HStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(tokens.card.opacity(transparent ? 0.72 : 1))
                        .frame(width: 82, height: 34)
                        .overlay {
                            VStack(alignment: .leading, spacing: 4) {
                                Capsule().fill(tokens.accent.opacity(0.65)).frame(width: 34, height: 4)
                                Capsule().fill(tokens.secondaryText.opacity(0.32)).frame(width: 56, height: 3.5)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(tokens.cardStroke, lineWidth: 0.5)
                        }

                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(tokens.card.opacity(transparent ? 0.72 : 1))
                        .frame(width: 82, height: 34)
                        .overlay {
                            HStack(spacing: 5) {
                                Circle().fill(tokens.accent.opacity(0.25)).frame(width: 14, height: 14)
                                VStack(alignment: .leading, spacing: 3) {
                                    Capsule().fill(tokens.primaryText.opacity(0.45)).frame(width: 38, height: 3.5)
                                    Capsule().fill(tokens.secondaryText.opacity(0.28)).frame(width: 26, height: 3)
                                }
                            }
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(tokens.cardStroke, lineWidth: 0.5)
                        }
                }

                Text(subtitle)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle((transparent ? previewPrimaryInk(tokens: tokens) : tokens.secondaryText).opacity(0.78))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(tokens.card.opacity(transparent ? 0.55 : 0.0), in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                if !transparent {
                    cardShape.fill(tokens.card)
                }
            }
        }
    }

    // MARK: - Faithful Floating Chrome Bar Preview

    private func miniChromeBar(tokens: BrowserColorTokens) -> some View {
        let surface = palette.visualStyle.surface
        return HStack(spacing: 6) {
            // Back cluster
            Circle()
                .fill(chromeSurfaceColor(tokens: tokens, surface: surface))
                .frame(width: 26, height: 26)
                .overlay {
                    Image(systemName: usesTopChromeBar ? "sidebar.left" : "chevron.left")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(tokens.primaryText.opacity(0.78))
                }
                .overlay {
                    Circle().strokeBorder(chromeStrokeColor(tokens: tokens, surface: surface), lineWidth: 0.6)
                }

            // Center Omnibox pill
            HStack(spacing: 5) {
                Circle()
                    .fill(tokens.accent.opacity(0.16))
                    .frame(width: 14, height: 14)
                    .overlay {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(tokens.accent)
                    }
                Text(String(localized: "搜索或输入网址", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(tokens.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(chromeSurfaceColor(tokens: tokens, surface: surface), in: Capsule())
            .overlay {
                Capsule().strokeBorder(chromeStrokeColor(tokens: tokens, surface: surface), lineWidth: 0.6)
            }

            // Trailing tabs + menu cluster matching real Vela chrome
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 3.2, style: .continuous)
                    .strokeBorder(tokens.primaryText.opacity(0.82), lineWidth: 1.05)
                    .frame(width: 11.5, height: 11.5)
                    .overlay {
                        Text("3")
                            .font(.system(size: 7, weight: .bold, design: .rounded))
                            .foregroundStyle(tokens.primaryText)
                    }

                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tokens.primaryText)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(chromeSurfaceColor(tokens: tokens, surface: surface), in: Capsule())
            .overlay {
                Capsule().strokeBorder(chromeStrokeColor(tokens: tokens, surface: surface), lineWidth: 0.6)
            }
        }
        .shadow(
            color: .black.opacity(isDark ? 0.24 : 0.08),
            radius: surface == .paper ? 3 : 8,
            y: surface == .paper ? 1 : 3
        )
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private func tileHousingBackground(
        tokens: BrowserColorTokens,
        surface: BrowserVisualStyle.Surface,
        radius: CGFloat
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        switch surface {
        case .glass:
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(tokens.chrome.opacity(isDark ? 0.28 : 0.42))
            }
        case .soft:
            ZStack {
                shape.fill(.regularMaterial)
                shape.fill(tokens.card.opacity(isDark ? 0.56 : 0.72))
            }
        case .paper:
            shape.fill(tokens.card.opacity(0.96))
        }
    }

    private func chromeSurfaceColor(
        tokens: BrowserColorTokens,
        surface: BrowserVisualStyle.Surface
    ) -> Color {
        switch surface {
        case .glass:
            return tokens.chrome.opacity(isDark ? 0.74 : 0.80)
        case .soft:
            return tokens.card.opacity(isDark ? 0.86 : 0.90)
        case .paper:
            return tokens.card.opacity(0.97)
        }
    }

    private func chromeStrokeColor(
        tokens: BrowserColorTokens,
        surface: BrowserVisualStyle.Surface
    ) -> Color {
        switch surface {
        case .glass:
            return isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.70)
        case .soft:
            return tokens.cardStroke
        case .paper:
            return tokens.cardStroke
        }
    }
}

// MARK: - Precision Palette Token

struct PaletteTokenButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let palette: BrowserPalette
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let tokens = palette.tokens(for: colorScheme)
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .strokeBorder(
                            isSelected ? tokens.accent : Color.clear,
                            lineWidth: 2
                        )
                        .frame(width: 50, height: 50)

                    ZStack {
                        Circle()
                            .fill(tokens.surface)
                        Circle()
                            .trim(from: 0, to: 0.58)
                            .fill(tokens.accent)
                            .rotationEffect(.degrees(-135))
                        Circle()
                            .fill(tokens.accent)
                            .frame(width: 24, height: 24)
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }
                }
                .animation(BrowserMotion.press(reduceMotion), value: isSelected)

                Text(palette.displayName)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? tokens.accent : Color(uiColor: .secondaryLabel))
                    .lineLimit(1)
            }
            .frame(width: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsPressButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Portrait Wallpaper Gallery Thumbnail

struct WallpaperThumbButton<Artwork: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    let isSelected: Bool
    let accent: Color
    let action: () -> Void
    @ViewBuilder let artwork: () -> Artwork

    var body: some View {
        let thumbShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let ringShape = RoundedRectangle(cornerRadius: 15, style: .continuous)

        Button(action: action) {
            VStack(spacing: 7) {
                ZStack(alignment: .bottomTrailing) {
                    artwork()
                        .frame(width: 54, height: 72)
                        .clipShape(thumbShape)
                        .overlay {
                            thumbShape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                        }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, accent)
                            .padding(4)
                    }
                }
                .padding(3)
                .overlay {
                    if isSelected {
                        ringShape.strokeBorder(accent, lineWidth: 2)
                    }
                }
                .animation(BrowserMotion.press(reduceMotion), value: isSelected)

                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? accent : Color(uiColor: .secondaryLabel))
                    .lineLimit(1)
            }
            .frame(width: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsPressButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Background Gradient Fill (Full Light & Dark Parity)

struct BackgroundSwatchFill: View {
    var style: BrowserBackgroundStyle
    var forceDark: Bool? = nil
    var palette: BrowserPalette? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.browserPalette) private var envPalette

    private var isDark: Bool {
        forceDark ?? (colorScheme == .dark)
    }

    var body: some View {
        if style == .solid {
            let activePalette = palette ?? envPalette
            activePalette.tokens(for: isDark ? .dark : .light).surface
        } else {
            LinearGradient(
                colors: colors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var colors: [Color] {
        switch style {
        case .nightSky:
            return isDark
                ? [Color(velaHex: 0x101B35), Color(velaHex: 0x30254A), Color(velaHex: 0x112F3D)]
                : [Color(velaHex: 0xDDE7FF), Color(velaHex: 0xD7C8F2), Color(velaHex: 0xBDE4E8)]
        case .pearl:
            return isDark
                ? [Color(velaHex: 0x22242C), Color(velaHex: 0x30242C), Color(velaHex: 0x202D32)]
                : [Color(velaHex: 0xF9F5EE), Color(velaHex: 0xF2DEE9), Color(velaHex: 0xDFEEED)]
        case .forest:
            return isDark
                ? [Color(velaHex: 0x101F19), Color(velaHex: 0x18352B), Color(velaHex: 0x1B2B21)]
                : [Color(velaHex: 0xE2F0DB), Color(velaHex: 0xB8DDC9), Color(velaHex: 0x8CC5AF)]
        case .desert:
            return isDark
                ? [Color(velaHex: 0x291D15), Color(velaHex: 0x382322), Color(velaHex: 0x241F15)]
                : [Color(velaHex: 0xFAF0D7), Color(velaHex: 0xE9CEB7), Color(velaHex: 0xD4B093)]
        case .solid:
            let activePalette = palette ?? envPalette
            let surface = activePalette.tokens(for: isDark ? .dark : .light).surface
            return [surface]
        case .onyx:
            return isDark
                ? [Color(red: 0.14, green: 0.15, blue: 0.17), Color(red: 0.08, green: 0.085, blue: 0.095), Color(red: 0.045, green: 0.048, blue: 0.054)]
                : [Color(red: 0.94, green: 0.945, blue: 0.955), Color(red: 0.86, green: 0.87, blue: 0.885), Color(red: 0.91, green: 0.915, blue: 0.925)]
        case .sunrise:
            return isDark
                ? [Color(red: 0.24, green: 0.15, blue: 0.09), Color(red: 0.12, green: 0.08, blue: 0.055), Color(red: 0.07, green: 0.055, blue: 0.042)]
                : [Color(red: 1.00, green: 0.91, blue: 0.81), Color(red: 1.00, green: 0.81, blue: 0.62), Color(red: 1.00, green: 0.72, blue: 0.48)]
        case .sunset:
            return isDark
                ? [Color(red: 0.25, green: 0.11, blue: 0.16), Color(red: 0.12, green: 0.065, blue: 0.09), Color(red: 0.07, green: 0.045, blue: 0.058)]
                : [Color(red: 1.00, green: 0.88, blue: 0.91), Color(red: 1.00, green: 0.71, blue: 0.80), Color(red: 1.00, green: 0.60, blue: 0.74)]
        case .lime:
            return isDark
                ? [Color(red: 0.15, green: 0.20, blue: 0.09), Color(red: 0.085, green: 0.105, blue: 0.055), Color(red: 0.05, green: 0.06, blue: 0.036)]
                : [Color(red: 0.92, green: 0.97, blue: 0.82), Color(red: 0.77, green: 0.89, blue: 0.57), Color(red: 0.66, green: 0.83, blue: 0.43)]
        case .aurora:
            return isDark
                ? [Color(red: 0.09, green: 0.21, blue: 0.19), Color(red: 0.055, green: 0.115, blue: 0.105), Color(red: 0.038, green: 0.065, blue: 0.06)]
                : [Color(red: 0.82, green: 0.96, blue: 0.93), Color(red: 0.56, green: 0.86, blue: 0.78), Color(red: 0.40, green: 0.78, blue: 0.69)]
        case .glacier:
            return isDark
                ? [Color(red: 0.10, green: 0.16, blue: 0.26), Color(red: 0.06, green: 0.085, blue: 0.14), Color(red: 0.04, green: 0.05, blue: 0.075)]
                : [Color(red: 0.82, green: 0.91, blue: 0.98), Color(red: 0.55, green: 0.75, blue: 0.93), Color(red: 0.37, green: 0.62, blue: 0.87)]
        case .violet:
            return isDark
                ? [Color(red: 0.18, green: 0.13, blue: 0.27), Color(red: 0.09, green: 0.07, blue: 0.14), Color(red: 0.054, green: 0.045, blue: 0.074)]
                : [Color(red: 0.88, green: 0.84, blue: 0.98), Color(red: 0.71, green: 0.62, blue: 0.93), Color(red: 0.58, green: 0.48, blue: 0.88)]
        case .colorful:
            return isDark
                ? [Color(red: 0.22, green: 0.10, blue: 0.16), Color(red: 0.08, green: 0.11, blue: 0.19), Color(red: 0.06, green: 0.14, blue: 0.22)]
                : [Color(red: 1.00, green: 0.81, blue: 0.87), Color(red: 0.72, green: 0.95, blue: 0.92), Color(red: 0.68, green: 0.84, blue: 0.99), Color(red: 0.83, green: 0.75, blue: 0.98)]
        }
    }
}

// MARK: - Photo picker

struct PhotoLibraryPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = 1
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private var parent: PhotoLibraryPicker

        init(parent: PhotoLibraryPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.dismiss()
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else { return }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let image = object as? UIImage else { return }
                Task { @MainActor in
                    self.parent.onImage(image)
                }
            }
        }
    }
}
