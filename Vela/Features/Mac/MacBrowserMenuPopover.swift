//
//  MacBrowserMenuPopover.swift
//  Vela
//
//  Lightweight top-right desktop Popover menu for macOS.
//  Replaces the centered mobile card sheet, omits touch-only features
//  (camera QR scanner, pinch-zoom toggle, mobile drag hints), and surfaces
//  desktop page zoom, library views, page tools, and instant privacy switches.
//

#if targetEnvironment(macCatalyst)
import SwiftUI

struct MacBrowserMenuPopover: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.browserPalette) private var palette

    let settings: SettingsService
    let canActOnPage: Bool
    let isPrivateMode: Bool
    let isPrivateBrowsingOn: Bool
    let isDesktopSiteOn: Bool
    let zoomPercentage: Int
    let activeDownloadCount: Int

    let onZoomIn: () -> Void
    let onZoomOut: () -> Void
    let onZoomReset: () -> Void
    let onNewTab: () -> Void
    let onPerform: (VelaMenuAction) -> Void
    let onOpenSettings: (SettingsDestination) -> Void

    private var isDarkNow: Bool {
        settings.appearanceMode.effectiveUserInterfaceStyle == .dark
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                // Page Zoom Controls
                zoomSection

                Divider().padding(.vertical, 2)

                // Tabs & Mode
                menuRow(title: "新建标签页", symbol: "plus.square", shortcut: "⌘T") {
                    onNewTab()
                }
                menuRow(
                    title: isPrivateBrowsingOn ? "关闭无痕模式" : "开启无痕模式",
                    symbol: "eyeglasses",
                    shortcut: "⇧⌘N",
                    isHighlighted: isPrivateBrowsingOn
                ) {
                    onPerform(.privateTab)
                }
                if isPrivateMode {
                    menuRow(title: "离开并清理无痕会话", symbol: "trash", isDestructive: true) {
                        onPerform(.leavePrivate)
                    }
                }

                Divider().padding(.vertical, 2)

                // Library
                sectionLabel("资料库")
                menuRow(title: "书签", symbol: "book", shortcut: "⌥⌘B") {
                    onPerform(.bookmarks)
                }
                menuRow(title: "历史记录", symbol: "clock", shortcut: "⌘Y") {
                    onPerform(.history)
                }
                menuRow(
                    title: activeDownloadCount > 0 ? "下载管理（\(activeDownloadCount) 进行中）" : "下载管理",
                    symbol: "arrow.down.circle",
                    shortcut: "⇧⌘J"
                ) {
                    onPerform(.downloads)
                }
                menuRow(title: "离线页面", symbol: "tray.and.arrow.down") {
                    onPerform(.offlinePages)
                }
                menuRow(title: "小说书架", symbol: "books.vertical") {
                    onPerform(.bookshelf)
                }
                menuRow(title: "密码与保险箱", symbol: "key.fill") {
                    onPerform(.passwords)
                }

                if canActOnPage {
                    Divider().padding(.vertical, 2)
                    sectionLabel("当前网页")
                    menuRow(title: "页内查找", symbol: "magnifyingglass", shortcut: "⌘F") {
                        onPerform(.findInPage)
                    }
                    menuRow(title: "阅读模式与网页工具", symbol: "doc.text.magnifyingglass") {
                        onPerform(.pageTools)
                    }
                    menuRow(title: "保存离线页面", symbol: "arrow.down.doc") {
                        onPerform(.saveOfflinePage)
                    }
                    menuRow(title: "进入小说模式", symbol: "book.pages") {
                        onPerform(.novel)
                    }
                    menuRow(title: "手动隐藏页面元素", symbol: "eye.slash") {
                        onPerform(.hideElements)
                    }
                    menuRow(
                        title: isDesktopSiteOn ? "切换为手机版页面" : "请求桌面版网站",
                        symbol: isDesktopSiteOn ? "iphone" : "desktopcomputer"
                    ) {
                        onPerform(.desktopSite)
                    }
                }

                Divider().padding(.vertical, 2)

                // Quick toggles
                sectionLabel("快捷开关")
                toggleRow(
                    title: "广告拦截",
                    symbol: "shield.lefthalf.filled",
                    isOn: settings.contentBlocker.enabled
                ) {
                    onPerform(.adBlock)
                }
                toggleRow(
                    title: "安全 DNS",
                    symbol: "lock.shield",
                    isOn: env.secureDns.isProxyRunning
                ) {
                    onPerform(.secureDns)
                }
                toggleRow(
                    title: "应用内代理",
                    symbol: "network",
                    isOn: env.proxy.proxySettings.enabled
                ) {
                    onPerform(.appProxy)
                }
                toggleRow(
                    title: "用户脚本",
                    symbol: "curlybraces",
                    isOn: settings.preferences.userScriptsEnabled
                ) {
                    onPerform(.userScripts)
                }
                toggleRow(
                    title: "WebRTC 防泄露",
                    symbol: "antenna.radiowaves.left.and.right.slash",
                    isOn: settings.webRTCProtectionEnabled
                ) {
                    onPerform(.webrtcGuard)
                }
                toggleRow(
                    title: "HTTPS 优先",
                    symbol: "lock.fill",
                    isOn: settings.preferences.webSecurity.httpsFirstNavigation
                ) {
                    onPerform(.httpsFirst)
                }
                toggleRow(
                    title: "深色外观",
                    symbol: isDarkNow ? "moon.fill" : "sun.max",
                    isOn: isDarkNow
                ) {
                    onPerform(.darkMode)
                }

                Divider().padding(.vertical, 2)

                // Settings shortcuts
                sectionLabel("设置与工具")
                menuRow(title: "外观与主页", symbol: "paintpalette") {
                    onOpenSettings(.appearance)
                }
                menuRow(title: "搜索引擎", symbol: "magnifyingglass.circle") {
                    onOpenSettings(.searchEngine)
                }
                menuRow(title: "网页标识", symbol: "safari") {
                    onOpenSettings(.userAgent)
                }
                menuRow(title: "网站权限", symbol: "hand.raised") {
                    onOpenSettings(.sitePermissions)
                }
                menuRow(title: "WebDAV 云端同步", symbol: "arrow.triangle.2.circlepath") {
                    onOpenSettings(.dataTransfer)
                }
                menuRow(title: "清除浏览数据", symbol: "trash") {
                    onOpenSettings(.clearData)
                }
                menuRow(title: "快捷键与手势指南…", symbol: "command.square", shortcut: "⌘/") {
                    MacDesktopFeedbackStore.shared.toggleShortcutsOverlay()
                }
                menuRow(title: "全部设置…", symbol: "gearshape", shortcut: "⌘,") {
                    onPerform(.settings)
                }
            }
            .padding(10)
        }
        .frame(width: 296)
        .frame(maxHeight: 620)
    }

    private var zoomSection: some View {
        HStack(spacing: 8) {
            Image(systemName: "textformat.size")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.secondaryText)
                .frame(width: 18)
            Text("缩放")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.primaryText)

            Spacer()

            HStack(spacing: 4) {
                Button(action: onZoomOut) {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 24)
                        .background(palette.primaryText.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(!canActOnPage)
                .help("缩小网页 (⌘-)")

                Button(action: onZoomReset) {
                    Text("\(zoomPercentage)%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .frame(minWidth: 46, minHeight: 24)
                        .background(palette.primaryText.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(!canActOnPage)
                .help("恢复 100% 实际大小 (⌘0)")

                Button(action: onZoomIn) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 24)
                        .background(palette.primaryText.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(!canActOnPage)
                .help("放大网页 (⌘+)")
            }
            .foregroundStyle(canActOnPage ? palette.primaryText : palette.secondaryText.opacity(0.4))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(palette.secondaryText)
            .padding(.horizontal, 8)
            .padding(.top, 2)
    }

    private func menuRow(
        title: String,
        symbol: String,
        shortcut: String? = nil,
        isHighlighted: Bool = false,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(
                        isDestructive ? Color.red : (isHighlighted ? palette.accent : palette.secondaryText)
                    )
                    .frame(width: 18)

                Text(title)
                    .font(.system(size: 13, weight: isHighlighted ? .semibold : .regular))
                    .foregroundStyle(isDestructive ? Color.red : palette.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11, weight: .medium).monospaced())
                        .foregroundStyle(palette.secondaryText.opacity(0.75))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(MacMenuRowButtonStyle())
    }

    private func toggleRow(
        title: String,
        symbol: String,
        isOn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isOn ? palette.accent : palette.secondaryText)
                    .frame(width: 18)

                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(isOn ? "已开启" : "已关闭")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOn ? palette.accent : palette.secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(isOn ? palette.accent.opacity(0.14) : palette.primaryText.opacity(0.06))
                    )
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(MacMenuRowButtonStyle())
    }
}

private struct MacMenuRowButtonStyle: ButtonStyle {
    @Environment(\.browserPalette) private var palette
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? palette.primaryText.opacity(0.12)
                            : (isHovered ? palette.primaryText.opacity(0.07) : Color.clear)
                    )
            )
            .onHover { isHovered = $0 }
    }
}
#endif
