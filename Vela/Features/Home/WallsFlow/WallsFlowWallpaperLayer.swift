//
//  WallsFlowWallpaperLayer.swift
//  Vela
//
//  Full-bleed live wallpaper engine for the WallsFlow new-tab page across
//  iPhone, iPad, and macOS:
//  - Built-in GPU-accelerated "晨雾山林" (Misty Forest) animated scene with
//    daylight (light mode) and dawn-twilight (dark mode) palettes
//  - Exact viewport-clamped local video & image rendering with 3 aspect-ratio
//    modes: Smart Fit (uncropped foreground + ambient blurred fill backdrop),
//    Fill (strictly centered aspect-fill), and Fit (uncropped letterboxed)
//  - Battery/XCTest auto-pause
//

import AVFoundation
import SwiftUI
import UIKit

struct WallsFlowWallpaperLayer: View {
    let wallpaper: WallsFlowWallpaperKind
    let scaleMode: WallsFlowWallpaperScaleMode
    let customVideoURL: URL?
    let customImageURL: URL?
    let mediaRevision: Int
    let isPaused: Bool
    let blurRadius: Double
    let dimOpacity: Double
    let isLightTheme: Bool
    let isPrivate: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var loadedCustomImage: UIImage? = nil
    @State private var loadedCustomImageKey: String = ""

    private static let isRunningUnitTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private var effectivePaused: Bool {
        isPaused || reduceMotion || scenePhase != .active || Self.isRunningUnitTests
    }

    private var customImageLoadKey: String {
        guard wallpaper == .customImage, let url = customImageURL else { return "" }
        return "\(url.path)|\(mediaRevision)"
    }

    /// Avoids double full-screen Gaussian blur when `.customImage` is in `.smartFit`
    /// mode (where `.smartFit` already handles its own ambient blurred backdrop).
    private var appliesOuterBlur: Bool {
        !(wallpaper == .customImage && !isPrivate && scaleMode == .smartFit)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                wallpaperContent(size: geo.size)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: appliesOuterBlur ? blurRadius : 0)
                    .scaleEffect(appliesOuterBlur && blurRadius > 0.5 ? 1.03 : 1.0)
                    .clipped()

                // Soft theme-aware legibility scrim
                if isLightTheme && !isPrivate {
                    LinearGradient(
                        colors: [
                            Color.white.opacity(max(0.05, dimOpacity * 0.45)),
                            Color.black.opacity(min(0.45, dimOpacity * 0.35))
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                } else {
                    RadialGradient(
                        colors: [
                            Color.black.opacity(max(0.04, dimOpacity * 0.60)),
                            Color.black.opacity(min(0.80, dimOpacity + 0.12))
                        ],
                        center: .center,
                        startRadius: 140,
                        endRadius: max(geo.size.width, geo.size.height) * 0.9
                    )
                    .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .task(id: customImageLoadKey) {
            let key = customImageLoadKey
            guard !key.isEmpty, let url = customImageURL else {
                loadedCustomImage = nil
                loadedCustomImageKey = ""
                return
            }
            if loadedCustomImageKey == key, loadedCustomImage != nil {
                return
            }
            let decoded = await WallsFlowWallpaperImageCache.shared.image(for: url, cacheKey: key)
            guard !Task.isCancelled else { return }
            loadedCustomImage = decoded
            loadedCustomImageKey = key
        }
    }

    @ViewBuilder
    private func wallpaperContent(size: CGSize) -> some View {
        if isPrivate {
            WallsFlowMistyForestSceneView(isPaused: effectivePaused, isLightTheme: false)
                .saturation(0.42)
                .brightness(-0.22)
        } else {
            switch wallpaper {
            case .customVideo:
                if let url = customVideoURL {
                    LoopingVideoWallpaperView(
                        url: url,
                        scaleMode: scaleMode,
                        isPaused: effectivePaused,
                        isLightTheme: isLightTheme
                    )
                    .id("video-\(mediaRevision)-\(url.lastPathComponent)")
                } else {
                    WallsFlowMistyForestSceneView(isPaused: effectivePaused, isLightTheme: isLightTheme)
                }
            case .customImage:
                if let url = customImageURL,
                   let image = (loadedCustomImageKey == customImageLoadKey ? loadedCustomImage : nil)
                    ?? WallsFlowWallpaperImageCache.shared.cachedImage(forKey: customImageLoadKey) {
                    customImageView(image: image, size: size)
                        .id("image-\(mediaRevision)-\(url.lastPathComponent)-\(scaleMode.rawValue)")
                } else {
                    WallsFlowMistyForestSceneView(isPaused: effectivePaused, isLightTheme: isLightTheme)
                }
            case .mistyForest:
                WallsFlowMistyForestSceneView(isPaused: effectivePaused, isLightTheme: isLightTheme)
            }
        }
    }

    @ViewBuilder
    private func customImageView(image: UIImage, size: CGSize) -> some View {
        switch scaleMode {
        case .smartFit:
            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: max(26, blurRadius + 24))
                    .scaleEffect(1.08)
                    .opacity(0.88)
                    .clipped()

                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: blurRadius)
                    .shadow(color: .black.opacity(0.28), radius: 22, y: 0)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        case .fill:
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        case .fit:
            ZStack {
                (isLightTheme ? Color(red: 0.91, green: 0.93, blue: 0.96) : Color.black)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
    }
}

// MARK: - Looping Local Video Wallpaper (Zero-Double-Decode Smart Fit)

private struct LoopingVideoWallpaperView: UIViewRepresentable {
    let url: URL
    let scaleMode: WallsFlowWallpaperScaleMode
    let isPaused: Bool
    let isLightTheme: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        context.coordinator.configure(
            view: view,
            url: url,
            scaleMode: scaleMode,
            isPaused: isPaused,
            isLightTheme: isLightTheme
        )
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        context.coordinator.update(
            view: uiView,
            url: url,
            scaleMode: scaleMode,
            isPaused: isPaused,
            isLightTheme: isLightTheme
        )
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    /// Uses a single AVQueuePlayer attached to both an optional ambient blurred
    /// backdrop layer and the crisp foreground video layer so Smart Fit shows
    /// the entire video composition uncropped without decoding twice.
    final class PlayerContainerView: UIView {
        let backdropLayer = AVPlayerLayer()
        let blurOverlay = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
        let foregroundLayer = AVPlayerLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            clipsToBounds = true
            backgroundColor = .black

            backdropLayer.videoGravity = .resizeAspectFill
            layer.addSublayer(backdropLayer)

            blurOverlay.isUserInteractionEnabled = false
            addSubview(blurOverlay)

            foregroundLayer.videoGravity = .resizeAspect
            layer.addSublayer(foregroundLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            backdropLayer.frame = bounds
            blurOverlay.frame = bounds
            foregroundLayer.frame = bounds
            CATransaction.commit()
        }

        func applyScaleMode(_ mode: WallsFlowWallpaperScaleMode, isLightTheme: Bool) {
            backgroundColor = isLightTheme ? UIColor(red: 0.91, green: 0.93, blue: 0.96, alpha: 1) : .black
            blurOverlay.effect = UIBlurEffect(style: isLightTheme ? .systemUltraThinMaterialLight : .systemUltraThinMaterialDark)
            switch mode {
            case .smartFit:
                backdropLayer.isHidden = false
                blurOverlay.isHidden = false
                foregroundLayer.videoGravity = .resizeAspect
            case .fill:
                backdropLayer.isHidden = true
                blurOverlay.isHidden = true
                foregroundLayer.videoGravity = .resizeAspectFill
            case .fit:
                backdropLayer.isHidden = true
                blurOverlay.isHidden = true
                foregroundLayer.videoGravity = .resizeAspect
            }
        }
    }

    final class Coordinator {
        private var queuePlayer: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var loadedURL: URL?

        func configure(
            view: PlayerContainerView,
            url: URL,
            scaleMode: WallsFlowWallpaperScaleMode,
            isPaused: Bool,
            isLightTheme: Bool
        ) {
            loadedURL = url
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer(playerItem: item)
            player.isMuted = true
            player.actionAtItemEnd = .none
            player.preventsDisplaySleepDuringVideoPlayback = false
            let looper = AVPlayerLooper(player: player, templateItem: item)
            view.backdropLayer.player = player
            view.foregroundLayer.player = player
            view.applyScaleMode(scaleMode, isLightTheme: isLightTheme)
            self.queuePlayer = player
            self.looper = looper
            if isPaused {
                player.pause()
            } else {
                player.play()
            }
        }

        func update(
            view: PlayerContainerView,
            url: URL,
            scaleMode: WallsFlowWallpaperScaleMode,
            isPaused: Bool,
            isLightTheme: Bool
        ) {
            view.applyScaleMode(scaleMode, isLightTheme: isLightTheme)
            if loadedURL != url {
                tearDown()
                configure(view: view, url: url, scaleMode: scaleMode, isPaused: isPaused, isLightTheme: isLightTheme)
                return
            }
            guard let player = queuePlayer else { return }
            if isPaused {
                if player.timeControlStatus != .paused { player.pause() }
            } else {
                if player.timeControlStatus == .paused { player.play() }
            }
        }

        func tearDown() {
            queuePlayer?.pause()
            queuePlayer?.removeAllItems()
            looper?.disableLooping()
            looper = nil
            queuePlayer = nil
            loadedURL = nil
        }
    }
}

// MARK: - Built-in "晨雾山林" Live Wallpaper (Light & Dark Adaptive)

private struct WallsFlowMistyForestSceneView: View {
    let isPaused: Bool
    let isLightTheme: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
            let t = isPaused ? 12.0 : context.date.timeIntervalSinceReferenceDate
            Canvas(opaque: true, colorMode: .linear, rendersAsynchronously: true) { ctx, size in
                drawMistyForest(ctx: &ctx, size: size, t: t, isLight: isLightTheme)
            }
        }
    }

    private func drawMistyForest(ctx: inout GraphicsContext, size: CGSize, t: Double, isLight: Bool) {
        let rect = CGRect(origin: .zero, size: size)

        let skyColors: [Color] = isLight
            ? [
                Color(red: 0.78, green: 0.88, blue: 0.90),
                Color(red: 0.84, green: 0.92, blue: 0.91),
                Color(red: 0.90, green: 0.94, blue: 0.90),
                Color(red: 0.76, green: 0.86, blue: 0.83)
            ]
            : [
                Color(red: 0.05, green: 0.12, blue: 0.15),
                Color(red: 0.12, green: 0.24, blue: 0.26),
                Color(red: 0.26, green: 0.42, blue: 0.41),
                Color(red: 0.48, green: 0.61, blue: 0.56)
            ]

        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: skyColors),
                startPoint: CGPoint(x: size.width * 0.5, y: 0),
                endPoint: CGPoint(x: size.width * 0.5, y: size.height * 0.85)
            )
        )

        // Soft morning sun glow behind distant peaks (multi-stop radial gradient avoids 30fps GPU offscreen blur pass)
        do {
            let sunX = size.width * (0.64 + 0.03 * sin(t * 0.08))
            let sunY = size.height * (0.34 + 0.015 * cos(t * 0.07))
            let r = min(size.width, size.height) * 0.52
            let baseColor = isLight
                ? Color(red: 1.0, green: 0.98, blue: 0.88)
                : Color(red: 0.88, green: 0.94, blue: 0.86)
            let peakAlpha = isLight ? 0.56 : 0.22
            ctx.fill(
                Path(ellipseIn: CGRect(x: sunX - r, y: sunY - r * 0.78, width: r * 2, height: r * 1.56)),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: baseColor.opacity(peakAlpha), location: 0.0),
                        .init(color: baseColor.opacity(peakAlpha * 0.52), location: 0.36),
                        .init(color: baseColor.opacity(peakAlpha * 0.14), location: 0.72),
                        .init(color: baseColor.opacity(0.0), location: 1.0)
                    ]),
                    center: CGPoint(x: sunX, y: sunY),
                    startRadius: 0,
                    endRadius: r
                )
            )
        }

        let ridges: [(yRatio: Double, amp: Double, freq: Double, phase: Double, color: Color)] = isLight
            ? [
                (0.50, 48, 5.2, 0.4, Color(red: 0.56, green: 0.70, blue: 0.69).opacity(0.52)),
                (0.60, 42, 6.4, 2.1, Color(red: 0.42, green: 0.58, blue: 0.57).opacity(0.68)),
                (0.70, 34, 7.8, 3.9, Color(red: 0.28, green: 0.45, blue: 0.44).opacity(0.82)),
                (0.82, 24, 9.5, 5.3, Color(red: 0.19, green: 0.34, blue: 0.33).opacity(0.92))
            ]
            : [
                (0.50, 48, 5.2, 0.4, Color(red: 0.14, green: 0.27, blue: 0.28).opacity(0.58)),
                (0.60, 42, 6.4, 2.1, Color(red: 0.10, green: 0.21, blue: 0.22).opacity(0.74)),
                (0.70, 34, 7.8, 3.9, Color(red: 0.06, green: 0.15, blue: 0.16).opacity(0.88)),
                (0.82, 24, 9.5, 5.3, Color(red: 0.03, green: 0.09, blue: 0.10).opacity(0.96))
            ]

        for (idx, ridge) in ridges.enumerated() {
            var path = Path()
            let baseY = size.height * ridge.yRatio
            path.move(to: CGPoint(x: 0, y: size.height))
            for x in stride(from: 0.0, through: Double(size.width) + 18, by: 18) {
                let nx = x / max(1, Double(size.width))
                let h = sin(nx * ridge.freq + ridge.phase) * ridge.amp
                    + cos(nx * ridge.freq * 2.1 - ridge.phase * 0.7) * (ridge.amp * 0.34)
                    + sin(nx * ridge.freq * 4.3 + Double(idx)) * (ridge.amp * 0.10)
                path.addLine(to: CGPoint(x: x, y: baseY + h))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            ctx.fill(path, with: .color(ridge.color))

            if idx < 3 {
                // Soft radial mist banks — zero offscreen GPU blur passes per frame
                let d = Double(idx)
                let span = max(1, size.width + 520)
                let drift = ((t * (9.5 + d * 4.5) + d * 360).truncatingRemainder(dividingBy: span)) - 260
                let mistY = size.height * (ridge.yRatio + 0.05)
                let mistAlpha = isLight ? (0.30 - d * 0.045) : (0.12 - d * 0.018)
                drawSoftMistBank(ctx: &ctx, center: CGPoint(x: drift + 50, y: mistY), rx: 320, ry: 78, alpha: mistAlpha)

                let drift2 = (((t * (7.0 + d * 3.2) + d * 210 + span * 0.5).truncatingRemainder(dividingBy: span))) - 260
                drawSoftMistBank(ctx: &ctx, center: CGPoint(x: drift2 + 40, y: mistY + 2), rx: 285, ry: 68, alpha: mistAlpha * 0.76)
            }
        }

        for i in 0..<24 {
            let speed = 3.5 + pseudoRandom(i * 11 + 3) * 5.5
            let rawX = pseudoRandom(i * 17 + 7) * size.width + t * speed
            let x = rawX.truncatingRemainder(dividingBy: max(1, size.width))
            let y = pseudoRandom(i * 29 + 5) * size.height * 0.78 + sin(t * 0.6 + Double(i)) * 10
            let r = 0.8 + pseudoRandom(i * 7 + 1) * 1.3
            let alpha = (isLight ? 0.25 : 0.10) + 0.20 * (0.5 + 0.5 * sin(t * 0.9 + Double(i) * 1.7))
            ctx.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                with: .color(Color(red: 0.95, green: 0.99, blue: 0.92).opacity(alpha))
            )
        }
    }

    private func drawSoftMistBank(
        ctx: inout GraphicsContext,
        center: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        alpha: Double
    ) {
        ctx.drawLayer { layer in
            layer.translateBy(x: center.x, y: center.y)
            layer.scaleBy(x: 1.0, y: ry / max(1, rx))
            let rect = CGRect(x: -rx, y: -rx, width: rx * 2, height: rx * 2)
            layer.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: Color.white.opacity(alpha), location: 0.0),
                        .init(color: Color.white.opacity(alpha * 0.55), location: 0.42),
                        .init(color: Color.white.opacity(alpha * 0.14), location: 0.76),
                        .init(color: Color.white.opacity(0.0), location: 1.0)
                    ]),
                    center: .zero,
                    startRadius: 0,
                    endRadius: rx
                )
            )
        }
    }

    private func pseudoRandom(_ seed: Int) -> Double {
        let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }
}

// MARK: - Async Decoded Wallpaper Image Cache

private final class WallsFlowWallpaperImageCache: @unchecked Sendable {
    static let shared = WallsFlowWallpaperImageCache()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 4
        return c
    }()

    func cachedImage(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func image(for url: URL, cacheKey: String) async -> UIImage? {
        if let hit = cache.object(forKey: cacheKey as NSString) {
            return hit
        }
        let path = url.path
        let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
            guard let raw = UIImage(contentsOfFile: path) else { return nil }
            return raw.preparingForDisplay() ?? raw
        }.value
        if let decoded {
            cache.setObject(decoded, forKey: cacheKey as NSString)
        }
        return decoded
    }
}
