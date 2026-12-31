//
//  TabOverviewHeroTransition.swift
//  Vela
//
//  Shared anti-crop snapshot renderer and fluid bidirectional Hero transition
//  overlay between the fullscreen web surface and borderless floating glass
//  tab overview cards.
//

import SwiftUI
import UIKit

/// Snapshot + geometry payload for an in-flight bidirectional Hero transition
/// between the fullscreen browser viewport and a tab overview card.
struct TabOverviewHeroState: Equatable {
    enum Direction: Equatable {
        case entering
        case exiting
    }

    let id: UUID
    let tabId: String
    let direction: Direction
    let image: UIImage?
    let pageBackground: Color
    let isBlurred: Bool
    let isHome: Bool
    let isPrivate: Bool
    let sourceFrame: CGRect
    var targetFrame: CGRect
    let sourceCornerRadius: CGFloat
    let targetCornerRadius: CGFloat
    var isExpandedToTarget: Bool
    var isFadingOut: Bool = false
    var tabTitle: String = ""
    var tabHost: String = ""
    var faviconUrl: String = ""

    var currentFrame: CGRect {
        isExpandedToTarget ? targetFrame : sourceFrame
    }

    var currentCornerRadius: CGFloat {
        isExpandedToTarget ? targetCornerRadius : sourceCornerRadius
    }

    /// Continuous 0...1 interpolation weight representing how close the Hero
    /// surface is to its floating card state (0 = fullscreen, 1 = card).
    var cardWeight: CGFloat {
        switch direction {
        case .entering:
            return isExpandedToTarget ? 1.0 : 0.0
        case .exiting:
            return isExpandedToTarget ? 0.0 : 1.0
        }
    }

    /// Reference card size used to determine whether the snapshot fills card
    /// height (same orientation) or sits width-fitted from the top edge
    /// (cross-orientation anti-crop).
    var cardReferenceSize: CGSize {
        direction == .entering ? targetFrame.size : sourceFrame.size
    }

    static func == (lhs: TabOverviewHeroState, rhs: TabOverviewHeroState) -> Bool {
        lhs.id == rhs.id
            && lhs.tabId == rhs.tabId
            && lhs.direction == rhs.direction
            && lhs.isBlurred == rhs.isBlurred
            && lhs.isHome == rhs.isHome
            && lhs.isPrivate == rhs.isPrivate
            && lhs.sourceFrame == rhs.sourceFrame
            && lhs.targetFrame == rhs.targetFrame
            && lhs.sourceCornerRadius == rhs.sourceCornerRadius
            && lhs.targetCornerRadius == rhs.targetCornerRadius
            && lhs.isExpandedToTarget == rhs.isExpandedToTarget
            && lhs.isFadingOut == rhs.isFadingOut
            && lhs.tabTitle == rhs.tabTitle
            && lhs.tabHost == rhs.tabHost
            && lhs.faviconUrl == rhs.faviconUrl
    }
}

/// Request delivered by `TabsOverviewView` when a card is tapped or confirmed
/// via "完成", carrying its measured window-space card frame for the Hero
/// expansion back into fullscreen.
struct TabOverviewActivationRequest {
    let tab: BrowserTabState
    let cardFrame: CGRect
    let cornerRadius: CGFloat
    let previewImage: UIImage?
    let isBlurred: Bool
}

/// Renders a webpage or home snapshot inside a card or Hero container using
/// `TabOverviewMetrics.snapshotLayout` so same-orientation pages align
/// edge-to-edge while cross-orientation cached screenshots fit full width from
/// the top without ever cropping left or right edges.
struct TabSnapshotImageView: View {
    var image: UIImage
    var cardSize: CGSize
    var pageBackground: Color
    var blurRadius: CGFloat = 0

    var body: some View {
        let layout = TabOverviewMetrics.snapshotLayout(
            imageSize: image.size,
            cardSize: cardSize
        )

        ZStack(alignment: .top) {
            pageBackground

            if layout.fillsCardHeight {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: cardSize.width, height: cardSize.height, alignment: .top)
                    .clipped()
                    .blur(radius: blurRadius)
            } else {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: cardSize.width, alignment: .top)
                    .blur(radius: blurRadius)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height, alignment: .top)
        .clipped()
    }
}

/// Shared floating frosted-glass identity pill embedded cleanly inside the
/// bottom of a borderless tab card (and seamlessly morphed during Hero zoom).
struct TabCardFloatingTitlePill: View {
    @Environment(\.browserPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    var title: String
    var host: String
    var faviconUrl: String
    var isHome: Bool
    var isPrivate: Bool
    var isBlurred: Bool
    var isActive: Bool
    var compact: Bool = false

    private var displayTitle: String {
        if isPrivate && isBlurred {
            return String(localized: "无痕标签页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale)
        }
        return title.isEmpty ? (isHome ? String(localized: "主页", bundle: AppLocalization.currentBundle, locale: AppLocalization.currentLocale) : host) : title
    }

    var body: some View {
        HStack(spacing: 7) {
            if isPrivate {
                Image(systemName: "eyeglasses")
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(BrowserFeedbackStyle.privateBadge)
            } else if !isHome && !host.isEmpty {
                SiteIconView(
                    host: host,
                    size: compact ? 14 : 16,
                    faviconUrl: faviconUrl.isEmpty ? nil : faviconUrl,
                    allowsThirdPartyLookup: true
                )
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }

            Text(displayTitle)
                .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            if isActive {
                Circle()
                    .fill(isPrivate ? BrowserFeedbackStyle.privateBadge : palette.accent)
                    .frame(width: 5.5, height: 5.5)
            }
        }
        .padding(.horizontal, compact ? 10 : 12)
        .padding(.vertical, compact ? 5 : 6.5)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
            Capsule(style: .continuous)
                .fill(palette.surface.opacity(colorScheme == .dark ? 0.30 : 0.42))
            Capsule(style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.28 : 0.72),
                            Color.white.opacity(colorScheme == .dark ? 0.08 : 0.18)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.7
                )
        }
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.12), radius: 10, y: 4)
    }
}

/// Full-window overlay that morphs a single tab surface seamlessly between the
/// fullscreen viewport and its borderless floating glass card at 120 Hz.
struct TabOverviewHeroOverlay: View {
    @Environment(\.browserPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    let hero: TabOverviewHeroState

    var body: some View {
        GeometryReader { geo in
            let containerOrigin = geo.frame(in: .global).origin
            let rect = hero.currentFrame
            let localCenterX = rect.midX - containerOrigin.x
            let localCenterY = rect.midY - containerOrigin.y
            let width = max(1, rect.width)
            let height = max(1, rect.height)
            let radius = max(0, hero.currentCornerRadius)
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            let cardWeight = hero.cardWeight

            heroContent(width: width, height: height, cardWeight: cardWeight)
                .frame(width: width, height: height, alignment: .top)
                .clipShape(shape)
                // Continuous whisper-thin luminous glass rim (zero hard accent box!)
                .overlay {
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity((colorScheme == .dark ? 0.32 : 0.72) * cardWeight),
                                    Color.white.opacity((colorScheme == .dark ? 0.08 : 0.16) * cardWeight)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                }
                .background {
                    shape
                        .fill(hero.pageBackground)
                        .shadow(
                            color: Color.black.opacity((colorScheme == .dark ? 0.38 : 0.18) * Double(cardWeight)),
                            radius: 26 * cardWeight,
                            y: 12 * cardWeight
                        )
                }
                .position(x: localCenterX, y: localCenterY)
                .opacity(hero.isFadingOut ? 0 : 1)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func heroContent(width: CGFloat, height: CGFloat, cardWeight: CGFloat) -> some View {
        let currentSize = CGSize(width: width, height: height)
        ZStack(alignment: .bottom) {
            if let image = hero.image {
                let fillsHeight = TabOverviewMetrics.snapshotLayout(
                    imageSize: image.size,
                    cardSize: hero.cardReferenceSize
                ).fillsCardHeight

                ZStack(alignment: .top) {
                    hero.pageBackground

                    if fillsHeight {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: width, height: height, alignment: .top)
                            .clipped()
                            .blur(radius: hero.isBlurred ? 30 : 0)
                    } else {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: width, alignment: .top)
                            .blur(radius: hero.isBlurred ? 30 : 0)
                    }

                    if hero.isBlurred {
                        privateBlurBadge(size: currentSize)
                    }
                }
            } else {
                ZStack {
                    hero.pageBackground
                    if hero.isHome {
                        VStack(spacing: 10) {
                            Image(systemName: hero.isPrivate ? "eyeglasses" : "house.fill")
                                .font(.system(size: 26, weight: .medium))
                                .foregroundStyle(hero.isPrivate ? BrowserFeedbackStyle.privateBadge : palette.accent)
                                .frame(width: 52, height: 52)
                                .background(
                                    (hero.isPrivate ? BrowserFeedbackStyle.privateBadge : palette.accent).opacity(0.14),
                                    in: Circle()
                                )
                        }
                    } else if hero.isBlurred {
                        privateBlurBadge(size: currentSize)
                    }
                }
            }

            // Soft bottom legibility gradient + embedded glass identity pill morphing smoothly
            if !hero.tabTitle.isEmpty || !hero.tabHost.isEmpty || hero.isHome {
                LinearGradient(
                    colors: [
                        Color.clear,
                        Color.black.opacity((colorScheme == .dark ? 0.24 : 0.14) * Double(cardWeight))
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 64)
                .allowsHitTesting(false)

                TabCardFloatingTitlePill(
                    title: hero.tabTitle,
                    host: hero.tabHost,
                    faviconUrl: hero.faviconUrl,
                    isHome: hero.isHome,
                    isPrivate: hero.isPrivate,
                    isBlurred: hero.isBlurred,
                    isActive: true
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
                .opacity(Double(cardWeight))
                .offset(y: (1 - cardWeight) * 12)
            }
        }
        .frame(width: width, height: height)
    }

    private func privateBlurBadge(size: CGSize) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "eyeglasses")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(BrowserFeedbackStyle.privateBadge)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .frame(width: size.width, height: size.height)
    }
}
