//
//  MacDesktopFeedback.swift
//  Vela
//
//  macOS-native interaction polish for Mac Catalyst:
//  - Animated frosted glass Action HUD pill (shows crisp visual confirmation
//    with keycap badges for zoom, copy URL, reload, sidebar, tab operations)
//  - Keyboard Shortcuts & Trackpad Gestures cheat-sheet overlay (`⌘/`)
//  - Smooth spring hover + press button style for desktop toolbar icons
//

#if targetEnvironment(macCatalyst)
import Observation
import SwiftUI

@MainActor
@Observable
final class MacDesktopFeedbackStore {
    static let shared = MacDesktopFeedbackStore()

    struct HUDItem: Identifiable, Equatable {
        let id = UUID()
        let symbol: String
        let title: String
        let shortcut: String?
    }

    private(set) var currentHUD: HUDItem? = nil
    var isShortcutsOverlayVisible: Bool = false

    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    func showHUD(symbol: String, title: String, shortcut: String? = nil) {
        dismissTask?.cancel()
        let item = HUDItem(symbol: symbol, title: title, shortcut: shortcut)
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            currentHUD = item
        }
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled, self?.currentHUD?.id == item.id else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                self?.currentHUD = nil
            }
        }
    }

    func toggleShortcutsOverlay() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            isShortcutsOverlayVisible.toggle()
        }
    }

    func dismissShortcutsOverlay() {
        guard isShortcutsOverlayVisible else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            isShortcutsOverlayVisible = false
        }
    }
}

// MARK: - Animated macOS Action HUD Pill

struct MacActionHUDOverlay: View {
    @Environment(\.browserPalette) private var palette
    let feedback: MacDesktopFeedbackStore

    var body: some View {
        VStack {
            if let item = feedback.currentHUD {
                HStack(spacing: 9) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .symbolEffect(.bounce, value: item.id)

                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.primaryText)

                    if let shortcut = item.shortcut, !shortcut.isEmpty {
                        Text(shortcut)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.primaryText.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background {
                    Capsule(style: .continuous)
                        .fill(.regularMaterial)
                    Capsule(style: .continuous)
                        .strokeBorder(palette.separator.opacity(0.75), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
                .padding(.top, 14)
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }
}

// MARK: - macOS Keyboard Shortcuts & Trackpad Gestures Overlay (`⌘/`)

struct MacShortcutsOverlay: View {
    @Environment(\.browserPalette) private var palette
    let feedback: MacDesktopFeedbackStore

    private struct ShortcutGroup: Identifiable {
        let id: String
        let title: String
        let items: [(key: String, label: String)]
    }

    private let groups: [ShortcutGroup] = [
        ShortcutGroup(
            id: "tabs",
            title: "标签页与窗口",
            items: [
                ("⌘T", "新建标签页"),
                ("⌘W", "关闭当前标签页"),
                ("⇧⌘T", "恢复最近关闭的标签页"),
                ("⌥⌘D", "复制当前标签页"),
                ("⇧⌘[ / ]", "切换上 / 下一个标签页"),
                ("⇧⌘N", "切换无痕浏览模式")
            ]
        ),
        ShortcutGroup(
            id: "nav",
            title: "导航与视图",
            items: [
                ("⌘L", "聚焦地址栏搜索"),
                ("⌘R", "重新载入当前页面"),
                ("⌘[ / ⌘]", "网页后退 / 前进"),
                ("⇧⌘C", "复制当前网页链接"),
                ("⌘+ / ⌘- / ⌘0", "放大 / 缩小 / 恢复 100%"),
                ("⌃⌘S", "显示或隐藏侧边栏")
            ]
        ),
        ShortcutGroup(
            id: "tools",
            title: "工具与交互手势",
            items: [
                ("⌘F", "页内查找关键词"),
                ("⌥⌘B / ⌘Y", "打开书签 / 历史记录"),
                ("⇧⌘J", "打开下载管理"),
                ("⌘,", "打开浏览器设置"),
                ("触控板双指轻扫", "流畅前进 / 后退页面"),
                ("鼠标滑过主页", "实时清扫积雪 / 落叶 / 水珠")
            ]
        )
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture {
                    feedback.dismissShortcutsOverlay()
                }

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("macOS 快捷键与触控板操作指南", systemImage: "command.square.fill")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Button {
                        feedback.dismissShortcutsOverlay()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                            .frame(width: 26, height: 26)
                            .background(palette.primaryText.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Divider()

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], alignment: .leading, spacing: 16) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.accent)

                            ForEach(group.items, id: \.key) { row in
                                HStack(spacing: 8) {
                                    Text(row.label)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(palette.primaryText)
                                    Spacer(minLength: 6)
                                    Text(row.key)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundStyle(palette.secondaryText)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(palette.primaryText.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                            }
                        }
                        .padding(12)
                        .background(palette.primaryText.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                HStack {
                    Text("提示：随时按下 ⌘/ 打开或关闭本指南，按 Esc 退出。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                }
            }
            .padding(22)
            .frame(maxWidth: 680)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(palette.separator.opacity(0.75), lineWidth: 0.9)
            }
            .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
            .padding(24)
            .onKeyPress(.escape) {
                feedback.dismissShortcutsOverlay()
                return .handled
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}

// MARK: - Smooth Hover & Spring Press Style for Mac Toolbar Controls

struct MacHoverToolbarButtonStyle: ButtonStyle {
    @State private var isHovered = false
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? accent.opacity(0.11) : Color.clear)
            )
            .scaleEffect(configuration.isPressed ? 0.91 : 1.0)
            .animation(.spring(response: 0.20, dampingFraction: 0.78), value: isHovered)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
#endif
