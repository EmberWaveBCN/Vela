//
//  ContextualHintCard.swift
//  Vela
//
//  Lightweight floating Liquid Glass hint banner with a choreographed vector
//  micro-animation tailored to each browser interaction stage. Respects
//  Reduce Motion, pauses off-screen, never blocks underlying taps, and
//  supports swipe-to-dismiss.
//

import SwiftUI
import UIKit

struct ContextualHintCard: View {
    let hint: ContextualHintKind
    var usesTopToolbar: Bool = false
    var onDismiss: () -> Void

    @Environment(\.browserPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var dragOffset: CGFloat = 0

    private var title: String {
        switch hint {
        case .searchEngineSwitch:
            return String(localized: "一键切换搜索引擎", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .toolbarGestures:
            return String(localized: "轻拖工具栏快捷操控", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .edgeSwipeBack:
            return String(localized: "左边缘侧滑返回", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .tabDeckGestures:
            return String(localized: "卡片手势高效管理", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .homeFavoritesDrag:
            return String(localized: "长按编辑或拖动排序", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .menuCustomize:
            return String(localized: "自由编排你的菜单", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        }
    }

    private var detail: String {
        switch hint {
        case .searchEngineSwitch:
            return String(localized: "轻点左侧引擎图标，可临时切换本次搜索使用的引擎", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .toolbarGestures:
            return usesTopToolbar
                ? String(localized: "向上轻拖顶部栏收起，向下轻拖直达主页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
                : String(localized: "向下轻拖底部栏收起，向上轻拖直达主页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .edgeSwipeBack:
            return String(localized: "从屏幕左边缘向右轻滑，伴随弹性动效返回上一页或关闭浮层", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .tabDeckGestures:
            return String(localized: "左右滑动浏览卡片，上滑立即关闭，长按查看固定与更多操作", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .homeFavoritesDrag:
            return String(localized: "按住主页图标可编辑或刷新图标，继续拖动即可换位排序", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        case .menuCustomize:
            return String(localized: "长按拖动图标排序，轻点右上角铅笔按钮可隐藏项或添加快捷网址", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 12) {
            ContextualHintMiniStage(
                hint: hint,
                usesTopToolbar: usesTopToolbar,
                animates: !reduceMotion && scenePhase == .active
            )
            .frame(width: 50, height: 42)
            .background(
                palette.accent.opacity(colorScheme == .dark ? 0.18 : 0.10),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.accent.opacity(0.24), lineWidth: 0.6)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                }

                Text(detail)
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                BrowserHaptics.lightImpact()
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 28, height: 28)
                    .background(palette.controlFill.opacity(0.85), in: Circle())
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("知道了")
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 9)
        .frame(maxWidth: 460)
        .browserFloatingChrome(
            radius: 18,
            material: .regularMaterial,
            tintStrength: 0.36,
            elevation: .floating,
            interactive: false
        )
        .overlay {
            shape.strokeBorder(
                palette.accent.opacity(colorScheme == .dark ? 0.32 : 0.22),
                lineWidth: 0.75
            )
            .allowsHitTesting(false)
        }
        .offset(x: dragOffset)
        .opacity(max(0.25, 1.0 - abs(Double(dragOffset)) / 150.0))
        .gesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) {
                        dragOffset = value.translation.width
                    }
                }
                .onEnded { value in
                    if abs(value.translation.width) > 64 || abs(value.predictedEndTranslation.width) > 120 {
                        BrowserHaptics.lightImpact()
                        onDismiss()
                    } else {
                        withAnimation(BrowserMotion.settle(reduceMotion)) {
                            dragOffset = 0
                        }
                    }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("轻点关闭提示")
    }
}

// MARK: - Live Vector Micro-Animations

private struct ContextualHintMiniStage: View {
    let hint: ContextualHintKind
    let usesTopToolbar: Bool
    let animates: Bool

    @Environment(\.browserPalette) private var palette
    @State private var started = Date.now

    private let cycle: Double = 2.6

    var body: some View {
        Group {
            if animates {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let phase = context.date.timeIntervalSince(started)
                        .truncatingRemainder(dividingBy: cycle) / cycle
                    stage(phase: phase)
                }
            } else {
                stage(phase: 0.42)
            }
        }
        .onAppear { started = Date.now }
        .clipped()
    }

    @ViewBuilder
    private func stage(phase: Double) -> some View {
        switch hint {
        case .searchEngineSwitch:
            searchEngineAnimation(phase: phase)
        case .toolbarGestures:
            toolbarDragAnimation(phase: phase)
        case .edgeSwipeBack:
            edgeSwipeAnimation(phase: phase)
        case .tabDeckGestures:
            tabDeckAnimation(phase: phase)
        case .homeFavoritesDrag:
            favoritesDragAnimation(phase: phase)
        case .menuCustomize:
            menuReorderAnimation(phase: phase)
        }
    }

    // 1. Search engine icon pulse + mini switcher swap
    private func searchEngineAnimation(phase: Double) -> some View {
        let symbols = ["magnifyingglass", "globe.asia.australia.fill", "sparkles"]
        let idx = Int(phase * 3) % symbols.count
        let pulse = sin(phase * .pi * 2)
        return ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.card.opacity(0.92))
                .frame(width: 40, height: 18)
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(palette.accent.opacity(0.35), lineWidth: 0.8)
                }

            HStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(palette.accent.opacity(0.22 + 0.14 * max(0, pulse)))
                        .frame(width: 15, height: 15)
                        .scaleEffect(1.0 + 0.18 * max(0, pulse))
                    Image(systemName: symbols[idx])
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                }

                Capsule()
                    .fill(palette.secondaryText.opacity(0.35))
                    .frame(width: 15, height: 3.5)
            }
        }
    }

    // 2. Toolbar vertical drag cue (up/down pill motion + thumb indicator)
    private func toolbarDragAnimation(phase: Double) -> some View {
        // First half: drag toward home; second half: drag to tuck away
        let offsetY: CGFloat = {
            if phase < 0.5 {
                let p = sin((phase / 0.5) * .pi)
                return CGFloat(usesTopToolbar ? p * 6.5 : -p * 6.5)
            } else {
                let p = sin(((phase - 0.5) / 0.5) * .pi)
                return CGFloat(usesTopToolbar ? -p * 5.0 : p * 5.0)
            }
        }()
        let showsHome = phase < 0.5 && sin((phase / 0.5) * .pi) > 0.35

        return ZStack {
            if showsHome {
                Image(systemName: "house.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(palette.accent)
                    .offset(y: usesTopToolbar ? 11 : -11)
                    .transition(.opacity)
            }

            Capsule()
                .fill(palette.accent)
                .frame(width: 34, height: 10)
                .overlay {
                    Capsule()
                        .fill(palette.onAccent.opacity(0.55))
                        .frame(width: 14, height: 2.2)
                }
                .offset(y: (usesTopToolbar ? -7 : 7) + offsetY)

            Circle()
                .fill(.white)
                .overlay { Circle().strokeBorder(palette.accent, lineWidth: 1.5) }
                .frame(width: 7.5, height: 7.5)
                .offset(y: (usesTopToolbar ? -7 : 7) + offsetY)
        }
    }

    // 3. Left-edge elastic glass pull-back arc + chevron
    private func edgeSwipeAnimation(phase: Double) -> some View {
        let pull = CGFloat(sin(min(1, phase * 1.25) * .pi))
        return ZStack(alignment: .leading) {
            // Miniature screen frame
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.card.opacity(0.85))
                .frame(width: 34, height: 26)
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(palette.cardStroke, lineWidth: 0.7)
                }
                .offset(x: 8 + pull * 5)

            // Elastic edge pill emerging from left edge
            Capsule()
                .fill(palette.accent)
                .frame(width: 8 + pull * 10, height: 18)
                .overlay {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(palette.onAccent)
                        .opacity(Double(min(1, pull * 1.5)))
                }
                .offset(x: 4)
        }
        .frame(width: 50, height: 42, alignment: .leading)
    }

    // 4. Tab deck card lifting upward to dismiss while next card slides in
    private func tabDeckAnimation(phase: Double) -> some View {
        let lift = max(0.0, min(1.0, (phase - 0.12) / 0.58))
        let easedLift = CGFloat(1.0 - pow(1.0 - lift, 3.0))
        let cardOpacity = phase > 0.76 ? 0.0 : (1.0 - max(0.0, (Double(easedLift) - 0.45) / 0.55))

        return ZStack {
            // Next card peeking from right
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(palette.accent.opacity(0.28))
                .frame(width: 18, height: 24)
                .offset(x: 13 - easedLift * 13)
                .scaleEffect(0.86 + 0.14 * easedLift)

            // Front card flinging upward
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(palette.accent)
                .frame(width: 18, height: 24)
                .overlay(alignment: .top) {
                    Capsule()
                        .fill(palette.onAccent.opacity(0.6))
                        .frame(width: 10, height: 2)
                        .padding(.top, 3)
                }
                .offset(y: -easedLift * 16)
                .scaleEffect(1 - easedLift * 0.12)
                .opacity(cardOpacity)
        }
    }

    // 5. Home favorite tile lifting and gliding into adjacent slot
    private func favoritesDragAnimation(phase: Double) -> some View {
        let glide = CGFloat(0.5 - 0.5 * cos(min(1, phase * 1.35) * .pi))
        let lifted = phase > 0.08 && phase < 0.78
        return ZStack {
            // Dashed drop slot
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(palette.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2]))
                .frame(width: 14, height: 14)
                .offset(x: 9)

            // Stationary tile sliding out of the way
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(palette.secondaryText.opacity(0.28))
                .frame(width: 14, height: 14)
                .offset(x: 9 - glide * 18)

            // Lifted active tile
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(palette.accent)
                .frame(width: 14, height: 14)
                .overlay {
                    Image(systemName: "star.fill")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(palette.onAccent)
                }
                .scaleEffect(lifted ? 1.16 : 1.0)
                .shadow(color: palette.accent.opacity(lifted ? 0.35 : 0), radius: 4, y: 2)
                .offset(x: -9 + glide * 18, y: lifted ? -2 : 0)
        }
    }

    // 6. Menu 2x2 grid swapping tiles
    private func menuReorderAnimation(phase: Double) -> some View {
        let swap = CGFloat(0.5 - 0.5 * cos(min(1, phase * 1.3) * .pi))
        let dx: CGFloat = 15 * swap
        return ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(palette.secondaryText.opacity(0.24))
                .frame(width: 11, height: 11)
                .offset(x: -7.5, y: 7)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(palette.secondaryText.opacity(0.24))
                .frame(width: 11, height: 11)
                .offset(x: 7.5, y: 7)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(palette.secondaryText.opacity(0.32))
                .frame(width: 11, height: 11)
                .offset(x: 7.5 - dx, y: -7)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(palette.accent)
                .frame(width: 11, height: 11)
                .scaleEffect(1 + 0.14 * sin(min(1, phase * 1.3) * .pi))
                .offset(x: -7.5 + dx, y: -7)
        }
    }
}
