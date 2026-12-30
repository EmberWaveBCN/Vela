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

    private static let isRunningUnitTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private var effectivePaused: Bool {
        isPaused || reduceMotion || scenePhase != .active || Self.isRunningUnitTests
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                wallpaperContent(size: geo.size)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: blurRadius)
                    .scaleEffect(blurRadius > 0.5 ? 1.03 : 1.0)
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
                if let url = customImageURL, let image = UIImage(contentsOfFile: url.path) {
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
                    .blur(radius: 34)
                    .scaleEffect(1.08)
                    .opacity(0.88)
                    .clipped()

                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size.width, height: size.height)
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

        // Soft morning sun glow behind distant peaks
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 68))
            let sunX = size.width * (0.64 + 0.03 * sin(t * 0.08))
            let sunY = size.height * (0.34 + 0.015 * cos(t * 0.07))
            let r = min(size.width, size.height) * 0.36
            let glowColor = isLight
                ? Color(red: 1.0, green: 0.98, blue: 0.88).opacity(0.62)
                : Color(red: 0.88, green: 0.94, blue: 0.86).opacity(0.24)
            layer.fill(
                Path(ellipseIn: CGRect(x: sunX - r, y: sunY - r * 0.72, width: r * 2, height: r * 1.44)),
                with: .color(glowColor)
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
                ctx.drawLayer { layer in
                    layer.addFilter(.blur(radius: 44))
                    let d = Double(idx)
                    let span = max(1, size.width + 520)
                    let drift = ((t * (9.5 + d * 4.5) + d * 360).truncatingRemainder(dividingBy: span)) - 260
                    let mistY = size.height * (ridge.yRatio + 0.05)
                    let mistAlpha = isLight ? (0.34 - d * 0.05) : (0.14 - d * 0.02)
                    layer.fill(
                        Path(ellipseIn: CGRect(x: drift - 220, y: mistY - 46, width: 540, height: 92)),
                        with: .color(Color.white.opacity(mistAlpha))
                    )
                    let drift2 = (((t * (7.0 + d * 3.2) + d * 210 + span * 0.5).truncatingRemainder(dividingBy: span))) - 260
                    layer.fill(
                        Path(ellipseIn: CGRect(x: drift2 - 200, y: mistY - 38, width: 480, height: 78)),
                        with: .color(Color.white.opacity(mistAlpha * 0.78))
                    )
                }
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

    private func pseudoRandom(_ seed: Int) -> Double {
        let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }
}
