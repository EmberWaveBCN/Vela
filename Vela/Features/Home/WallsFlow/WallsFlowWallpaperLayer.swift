//
//  WallsFlowWallpaperLayer.swift
//  Vela
//
//  Full-bleed live wallpaper engine for the WallsFlow new-tab page across
//  iPhone, iPad, and macOS:
//  - 6 built-in GPU-accelerated animated scenes (zero bundled video bloat)
//  - Seamless looping local video wallpaper via AVQueuePlayer + AVPlayerLooper
//  - Local high-resolution image wallpaper
//  - Configurable blur, dimming scrim, pause toggle, and seasonal particles
//

import AVFoundation
import SwiftUI
import UIKit

struct WallsFlowWallpaperLayer: View {
    let wallpaper: WallsFlowWallpaperKind
    let customVideoURL: URL?
    let customImageURL: URL?
    let mediaRevision: Int
    let isPaused: Bool
    let blurRadius: Double
    let dimOpacity: Double
    let particleEffect: WallsFlowParticleEffect
    let isPrivate: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private static let isRunningUnitTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private var effectivePaused: Bool {
        isPaused || reduceMotion || scenePhase != .active || Self.isRunningUnitTests
    }

    var body: some View {
        ZStack {
            wallpaperContent
                .blur(radius: blurRadius)
                .scaleEffect(blurRadius > 0.5 ? 1.04 : 1.0)
                .clipped()

            if !isPrivate, particleEffect != .none {
                WallsFlowParticleOverlay(
                    effect: particleEffect,
                    isPaused: effectivePaused
                )
                .allowsHitTesting(false)
            }

            // Soft vignette + user-configured dim scrim for crisp foreground legibility
            RadialGradient(
                colors: [
                    Color.black.opacity(max(0.05, dimOpacity * 0.72)),
                    Color.black.opacity(min(0.85, dimOpacity + 0.16))
                ],
                center: .center,
                startRadius: 120,
                endRadius: 950
            )
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var wallpaperContent: some View {
        if isPrivate {
            WallsFlowBuiltInSceneView(scene: .starfield, isPaused: effectivePaused)
                .saturation(0.55)
                .brightness(-0.18)
        } else {
            switch wallpaper {
            case .customVideo:
                if let url = customVideoURL {
                    LoopingVideoWallpaperView(url: url, isPaused: effectivePaused)
                        .id("video-\(mediaRevision)-\(url.lastPathComponent)")
                } else {
                    WallsFlowBuiltInSceneView(scene: .aurora, isPaused: effectivePaused)
                }
            case .customImage:
                if let url = customImageURL, let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .id("image-\(mediaRevision)-\(url.lastPathComponent)")
                } else {
                    WallsFlowBuiltInSceneView(scene: .aurora, isPaused: effectivePaused)
                }
            default:
                WallsFlowBuiltInSceneView(scene: wallpaper, isPaused: effectivePaused)
            }
        }
    }
}

// MARK: - Looping Local Video Wallpaper

private struct LoopingVideoWallpaperView: UIViewRepresentable {
    let url: URL
    let isPaused: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        context.coordinator.configure(view: view, url: url, isPaused: isPaused)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        context.coordinator.update(view: uiView, url: url, isPaused: isPaused)
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    final class PlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .black
            playerLayer.videoGravity = .resizeAspectFill
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }
    }

    final class Coordinator {
        private var queuePlayer: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var loadedURL: URL?

        func configure(view: PlayerContainerView, url: URL, isPaused: Bool) {
            loadedURL = url
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer(playerItem: item)
            player.isMuted = true
            player.actionAtItemEnd = .none
            player.preventsDisplaySleepDuringVideoPlayback = false
            let looper = AVPlayerLooper(player: player, templateItem: item)
            view.playerLayer.player = player
            self.queuePlayer = player
            self.looper = looper
            if isPaused {
                player.pause()
            } else {
                player.play()
            }
        }

        func update(view: PlayerContainerView, url: URL, isPaused: Bool) {
            if loadedURL != url {
                tearDown()
                configure(view: view, url: url, isPaused: isPaused)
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

// MARK: - 6 Built-in Real-Time Animated Live Wallpapers

private struct WallsFlowBuiltInSceneView: View {
    let scene: WallsFlowWallpaperKind
    let isPaused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
            let t = isPaused ? 12.0 : context.date.timeIntervalSinceReferenceDate
            Canvas(opaque: true, colorMode: .linear, rendersAsynchronously: true) { ctx, size in
                switch scene {
                case .aurora:
                    drawAurora(ctx: &ctx, size: size, t: t)
                case .tide:
                    drawTide(ctx: &ctx, size: size, t: t)
                case .ember:
                    drawEmber(ctx: &ctx, size: size, t: t)
                case .starfield:
                    drawStarfield(ctx: &ctx, size: size, t: t)
                case .mistyForest:
                    drawMistyForest(ctx: &ctx, size: size, t: t)
                case .sakura:
                    drawSakura(ctx: &ctx, size: size, t: t)
                case .customVideo, .customImage:
                    drawAurora(ctx: &ctx, size: size, t: t)
                }
            }
        }
    }

    private func drawAurora(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.02, green: 0.05, blue: 0.12),
                    Color(red: 0.04, green: 0.10, blue: 0.20),
                    Color(red: 0.03, green: 0.06, blue: 0.14)
                ]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )

        // Subtle star dots
        for i in 0..<70 {
            let sx = pseudoRandom(i * 13 + 3) * size.width
            let sy = pseudoRandom(i * 29 + 7) * size.height * 0.72
            let twinkle = 0.25 + 0.45 * (0.5 + 0.5 * sin(t * (0.8 + pseudoRandom(i) * 1.4) + Double(i)))
            let r = 0.7 + pseudoRandom(i * 7) * 1.3
            ctx.fill(Path(ellipseIn: CGRect(x: sx, y: sy, width: r * 2, height: r * 2)), with: .color(.white.opacity(twinkle)))
        }

        // Flowing luminous aurora ribbons
        let ribbons: [(Color, Double, Double, Double)] = [
            (Color(red: 0.08, green: 0.88, blue: 0.68), 0.34, 0.22, 0.0),
            (Color(red: 0.12, green: 0.62, blue: 0.94), 0.44, 0.18, 1.8),
            (Color(red: 0.52, green: 0.28, blue: 0.90), 0.30, 0.20, 3.4)
        ]

        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 48))
            for (color, baseY, speed, phase) in ribbons {
                var path = Path()
                let steps = 16
                let y0 = size.height * baseY
                path.move(to: CGPoint(x: -40, y: y0))
                for step in 0...steps {
                    let progress = Double(step) / Double(steps)
                    let x = -40 + (size.width + 80) * progress
                    let wave = sin(progress * 4.5 + t * speed + phase) * size.height * 0.09
                        + cos(progress * 2.3 - t * speed * 0.7 + phase) * size.height * 0.05
                    path.addLine(to: CGPoint(x: x, y: y0 + wave))
                }
                path.addLine(to: CGPoint(x: size.width + 40, y: y0 + size.height * 0.22))
                path.addLine(to: CGPoint(x: -40, y: y0 + size.height * 0.22))
                path.closeSubpath()
                layer.fill(path, with: .color(color.opacity(0.36)))
            }
        }
    }

    private func drawTide(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.02, green: 0.11, blue: 0.19),
                    Color(red: 0.04, green: 0.24, blue: 0.36),
                    Color(red: 0.03, green: 0.16, blue: 0.26)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width * 0.8, y: size.height)
            )
        )

        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 56))
            for idx in 0..<4 {
                let d = Double(idx)
                let cx = size.width * (0.2 + 0.22 * d + 0.08 * sin(t * 0.18 + d * 1.4))
                let cy = size.height * (0.35 + 0.12 * cos(t * 0.15 + d * 1.9))
                let rx = size.width * (0.32 + 0.05 * sin(t * 0.12 + d))
                let ry = size.height * 0.26
                let col = idx.isMultiple(of: 2)
                    ? Color(red: 0.10, green: 0.66, blue: 0.72).opacity(0.34)
                    : Color(red: 0.16, green: 0.45, blue: 0.82).opacity(0.28)
                layer.fill(Path(ellipseIn: CGRect(x: cx - rx / 2, y: cy - ry / 2, width: rx, height: ry)), with: .color(col))
            }
        }

        // Gentle translucent ocean swells
        for waveIdx in 0..<3 {
            let d = Double(waveIdx)
            var path = Path()
            let baseY = size.height * (0.64 + d * 0.11)
            path.move(to: CGPoint(x: 0, y: size.height))
            for x in stride(from: 0.0, through: Double(size.width) + 24, by: 24) {
                let nx = x / max(1, Double(size.width))
                let y = baseY + sin(nx * 5.0 + t * (0.35 + d * 0.12) + d * 1.7) * (14 + d * 5)
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            ctx.fill(path, with: .color(Color(red: 0.14, green: 0.68, blue: 0.76).opacity(0.08 + d * 0.03)))
        }
    }

    private func drawEmber(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.10, green: 0.06, blue: 0.14),
                    Color(red: 0.34, green: 0.14, blue: 0.22),
                    Color(red: 0.76, green: 0.32, blue: 0.22),
                    Color(red: 0.94, green: 0.58, blue: 0.28)
                ]),
                startPoint: CGPoint(x: size.width * 0.5, y: 0),
                endPoint: CGPoint(x: size.width * 0.5, y: size.height)
            )
        )

        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 64))
            let sunX = size.width * (0.5 + 0.06 * sin(t * 0.12))
            let sunY = size.height * (0.74 + 0.03 * cos(t * 0.16))
            let sunR = min(size.width, size.height) * 0.42
            layer.fill(
                Path(ellipseIn: CGRect(x: sunX - sunR, y: sunY - sunR * 0.65, width: sunR * 2, height: sunR * 1.3)),
                with: .color(Color(red: 1.0, green: 0.76, blue: 0.36).opacity(0.42))
            )

            let cloudX = size.width * (0.3 + 0.14 * sin(t * 0.10 + 1.1))
            let cloudY = size.height * 0.42
            layer.fill(
                Path(ellipseIn: CGRect(x: cloudX - size.width * 0.28, y: cloudY - 90, width: size.width * 0.56, height: 180)),
                with: .color(Color(red: 0.92, green: 0.40, blue: 0.38).opacity(0.28))
            )
        }
    }

    private func drawStarfield(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.02, green: 0.02, blue: 0.07),
                    Color(red: 0.05, green: 0.06, blue: 0.16),
                    Color(red: 0.09, green: 0.06, blue: 0.18)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )

        // Nebula clouds
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 72))
            let c1 = CGPoint(x: size.width * (0.28 + 0.05 * sin(t * 0.08)), y: size.height * 0.38)
            let c2 = CGPoint(x: size.width * (0.74 + 0.05 * cos(t * 0.07)), y: size.height * 0.62)
            layer.fill(Path(ellipseIn: CGRect(x: c1.x - 260, y: c1.y - 180, width: 520, height: 360)), with: .color(Color(red: 0.26, green: 0.22, blue: 0.68).opacity(0.32)))
            layer.fill(Path(ellipseIn: CGRect(x: c2.x - 280, y: c2.y - 190, width: 560, height: 380)), with: .color(Color(red: 0.12, green: 0.44, blue: 0.66).opacity(0.26)))
        }

        // Parallax drifting stars
        for i in 0..<150 {
            let speed = 4.0 + pseudoRandom(i * 5 + 1) * 14.0
            let rawX = pseudoRandom(i * 17 + 9) * size.width - t * speed
            let x = rawX.truncatingRemainder(dividingBy: max(1, size.width))
            let wrappedX = x < 0 ? x + size.width : x
            let y = pseudoRandom(i * 31 + 11) * size.height
            let radius = 0.6 + pseudoRandom(i * 11 + 3) * 1.5
            let alpha = 0.28 + 0.62 * (0.5 + 0.5 * sin(t * (0.9 + pseudoRandom(i) * 1.6) + Double(i)))
            ctx.fill(Path(ellipseIn: CGRect(x: wrappedX, y: y, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(alpha)))
        }
    }

    private func drawMistyForest(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.08, green: 0.16, blue: 0.18),
                    Color(red: 0.18, green: 0.32, blue: 0.33),
                    Color(red: 0.42, green: 0.56, blue: 0.54)
                ]),
                startPoint: CGPoint(x: 0.5, y: 0),
                endPoint: CGPoint(x: 0.5, y: size.height)
            )
        )

        // Layered mountain ridges
        let ridges: [(Double, Double, Color)] = [
            (0.58, 42, Color(red: 0.11, green: 0.22, blue: 0.23).opacity(0.65)),
            (0.68, 34, Color(red: 0.07, green: 0.16, blue: 0.17).opacity(0.82)),
            (0.79, 26, Color(red: 0.04, green: 0.10, blue: 0.11).opacity(0.95))
        ]
        for (idx, ridge) in ridges.enumerated() {
            var path = Path()
            let baseY = size.height * ridge.0
            path.move(to: CGPoint(x: 0, y: size.height))
            for x in stride(from: 0.0, through: Double(size.width) + 20, by: 20) {
                let nx = x / max(1, Double(size.width))
                let h = sin(nx * 6.5 + Double(idx) * 2.1) * ridge.1
                    + cos(nx * 14.0 - Double(idx) * 1.4) * (ridge.1 * 0.38)
                path.addLine(to: CGPoint(x: x, y: baseY + h))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            ctx.fill(path, with: .color(ridge.2))
        }

        // Drifting valley mist
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 46))
            for idx in 0..<3 {
                let d = Double(idx)
                let drift = ((t * (12 + d * 6) + d * 320).truncatingRemainder(dividingBy: max(1, size.width + 420))) - 210
                let y = size.height * (0.56 + d * 0.10)
                layer.fill(
                    Path(ellipseIn: CGRect(x: drift - 180, y: y - 48, width: 460, height: 96)),
                    with: .color(Color.white.opacity(0.14))
                )
            }
        }
    }

    private func drawSakura(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.15, green: 0.10, blue: 0.22),
                    Color(red: 0.38, green: 0.20, blue: 0.36),
                    Color(red: 0.72, green: 0.44, blue: 0.56)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )

        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 60))
            let x = size.width * (0.68 + 0.08 * sin(t * 0.14))
            let y = size.height * (0.34 + 0.05 * cos(t * 0.12))
            layer.fill(Path(ellipseIn: CGRect(x: x - 260, y: y - 220, width: 520, height: 440)), with: .color(Color(red: 1.0, green: 0.74, blue: 0.84).opacity(0.30)))
        }

        // Gentle drifting sakura petals
        for i in 0..<42 {
            let speedY = 22.0 + pseudoRandom(i * 13) * 28.0
            let driftX = 16.0 + pseudoRandom(i * 19) * 20.0
            let startX = pseudoRandom(i * 23 + 3) * size.width
            let startY = pseudoRandom(i * 37 + 5) * size.height
            let y = (startY + t * speedY).truncatingRemainder(dividingBy: max(1, size.height + 40)) - 20
            let x = (startX + t * driftX + sin(t * 1.4 + Double(i)) * 24).truncatingRemainder(dividingBy: max(1, size.width + 40)) - 20
            let wrappedX = x < -20 ? x + size.width + 40 : x
            let w = 6.0 + pseudoRandom(i * 7) * 5.0
            let h = w * 0.55
            var petal = Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
            let angle = t * (0.7 + pseudoRandom(i) * 1.2) + Double(i)
            petal = petal.applying(CGAffineTransform(translationX: wrappedX, y: y).rotated(by: angle))
            ctx.fill(petal, with: .color(Color(red: 1.0, green: 0.84, blue: 0.90).opacity(0.55 + pseudoRandom(i * 3) * 0.35)))
        }
    }

    private func pseudoRandom(_ seed: Int) -> Double {
        let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }
}

// MARK: - Seasonal Particle Overlay

private struct WallsFlowParticleOverlay: View {
    let effect: WallsFlowParticleEffect
    let isPaused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
            let t = isPaused ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas(opaque: false, rendersAsynchronously: true) { ctx, size in
                switch effect {
                case .none:
                    break
                case .snow:
                    for i in 0..<75 {
                        let speed = 26.0 + hash(i * 11) * 42.0
                        let x0 = hash(i * 17 + 1) * size.width
                        let y0 = hash(i * 29 + 3) * size.height
                        let y = (y0 + t * speed).truncatingRemainder(dividingBy: max(1, size.height + 20)) - 10
                        let x = x0 + sin(t * (0.7 + hash(i) * 0.8) + Double(i)) * 22
                        let r = 1.4 + hash(i * 5) * 2.6
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.45 + hash(i * 7) * 0.45)))
                    }
                case .fireflies:
                    for i in 0..<36 {
                        let x = (hash(i * 13) * size.width) + sin(t * (0.4 + hash(i) * 0.5) + Double(i)) * 45
                        let y = (hash(i * 23) * size.height) + cos(t * (0.35 + hash(i * 3) * 0.5) + Double(i)) * 35
                        let glow = 0.18 + 0.72 * (0.5 + 0.5 * sin(t * (1.2 + hash(i * 5) * 1.5) + Double(i)))
                        let r = 2.0 + hash(i * 9) * 2.8
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                            with: .color(Color(red: 1.0, green: 0.94, blue: 0.65).opacity(glow))
                        )
                    }
                case .rain:
                    for i in 0..<95 {
                        let speed = 340.0 + hash(i * 7) * 220.0
                        let x0 = hash(i * 19) * (size.width + 120) - 60
                        let y0 = hash(i * 31) * size.height
                        let y = (y0 + t * speed).truncatingRemainder(dividingBy: max(1, size.height + 40)) - 20
                        var drop = Path()
                        drop.move(to: CGPoint(x: x0, y: y))
                        drop.addLine(to: CGPoint(x: x0 - 4, y: y + 18))
                        ctx.stroke(drop, with: .color(.white.opacity(0.22 + hash(i * 13) * 0.2)), lineWidth: 1)
                    }
                }
            }
        }
    }

    private func hash(_ seed: Int) -> Double {
        let x = sin(Double(seed) * 91.3458 + 47.123) * 47453.5453
        return x - floor(x)
    }
}
