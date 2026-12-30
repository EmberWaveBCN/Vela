//
//  WallsFlowWallpaperLayer.swift
//  Vela
//
//  Full-bleed live wallpaper engine for the WallsFlow new-tab page across
//  iPhone, iPad, and macOS:
//  - 7 built-in GPU-accelerated animated scenes (Black Hole, Aurora, Tide,
//    Ember, Starfield, Misty Forest, Sakura)
//  - Seamless looping local video wallpaper via AVQueuePlayer + AVPlayerLooper
//  - Local high-resolution image wallpaper
//  - Configurable blur, dimming scrim, pause toggle, and battery/XCTest auto-pause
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

            // Soft vignette + user-configured dim scrim for crisp foreground legibility
            RadialGradient(
                colors: [
                    Color.black.opacity(max(0.04, dimOpacity * 0.65)),
                    Color.black.opacity(min(0.84, dimOpacity + 0.14))
                ],
                center: .center,
                startRadius: 140,
                endRadius: 960
            )
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var wallpaperContent: some View {
        if isPrivate {
            WallsFlowBuiltInSceneView(scene: .starfield, isPaused: effectivePaused)
                .saturation(0.50)
                .brightness(-0.20)
        } else {
            switch wallpaper {
            case .customVideo:
                if let url = customVideoURL {
                    LoopingVideoWallpaperView(url: url, isPaused: effectivePaused)
                        .id("video-\(mediaRevision)-\(url.lastPathComponent)")
                } else {
                    WallsFlowBuiltInSceneView(scene: .blackHole, isPaused: effectivePaused)
                }
            case .customImage:
                if let url = customImageURL, let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .id("image-\(mediaRevision)-\(url.lastPathComponent)")
                } else {
                    WallsFlowBuiltInSceneView(scene: .blackHole, isPaused: effectivePaused)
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

// MARK: - 7 Built-in Real-Time Animated Live Wallpapers

private struct WallsFlowBuiltInSceneView: View {
    let scene: WallsFlowWallpaperKind
    let isPaused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
            let t = isPaused ? 12.0 : context.date.timeIntervalSinceReferenceDate
            Canvas(opaque: true, colorMode: .linear, rendersAsynchronously: true) { ctx, size in
                switch scene {
                case .blackHole:
                    drawBlackHole(ctx: &ctx, size: size, t: t)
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
                    drawBlackHole(ctx: &ctx, size: size, t: t)
                }
            }
        }
    }

    /// Relativistic event horizon & luminous swirling accretion disk.
    private func drawBlackHole(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.015, green: 0.02, blue: 0.04),
                    Color(red: 0.03, green: 0.05, blue: 0.09),
                    Color(red: 0.02, green: 0.02, blue: 0.035)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )

        // Deep space starfield
        for i in 0..<110 {
            let sx = pseudoRandom(i * 19 + 5) * size.width
            let sy = pseudoRandom(i * 31 + 11) * size.height
            let r = 0.6 + pseudoRandom(i * 13 + 2) * 1.4
            let alpha = 0.22 + 0.55 * (0.5 + 0.5 * sin(t * (0.6 + pseudoRandom(i) * 1.3) + Double(i)))
            ctx.fill(Path(ellipseIn: CGRect(x: sx, y: sy, width: r * 2, height: r * 2)), with: .color(.white.opacity(alpha)))
        }

        let isPortrait = size.height > size.width
        let center = CGPoint(
            x: size.width * (isPortrait ? 0.54 : 0.66),
            y: size.height * (isPortrait ? 0.44 : 0.46)
        )
        let radius = min(size.width, size.height) * (isPortrait ? 0.23 : 0.21)

        // Outer relativistic lensing halo (upper & lower photon arch)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 32))
            let archOuter = radius * 2.15
            layer.stroke(
                Path(ellipseIn: CGRect(x: center.x - archOuter, y: center.y - archOuter * 0.92, width: archOuter * 2, height: archOuter * 1.84)),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.68, green: 0.88, blue: 1.0).opacity(0.45),
                        Color(red: 0.34, green: 0.58, blue: 0.78).opacity(0.32),
                        Color(red: 0.82, green: 0.46, blue: 0.30).opacity(0.34)
                    ]),
                    startPoint: CGPoint(x: center.x - archOuter, y: center.y - archOuter),
                    endPoint: CGPoint(x: center.x + archOuter, y: center.y + archOuter)
                ),
                lineWidth: radius * 0.48
            )
        }

        // Swirled glowing accretion disk streams (horizontal plane)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 18))
            for ring in 0..<5 {
                let f = Double(ring)
                let w = size.width * (0.95 + f * 0.08)
                let h = radius * (0.42 + f * 0.14)
                let wobble = sin(t * (0.28 + f * 0.06) + f * 1.3) * 6.0
                let ellipse = CGRect(x: center.x - w * 0.62, y: center.y - h * 0.45 + wobble, width: w, height: h)
                let col = ring < 2
                    ? Color(red: 0.80, green: 0.92, blue: 1.0).opacity(0.28 - f * 0.04)
                    : Color(red: 0.78, green: 0.46, blue: 0.34).opacity(0.22 - (f - 2) * 0.04)
                layer.stroke(Path(ellipseIn: ellipse), with: .color(col), lineWidth: 16 - f * 2)
            }
        }

        // Crisp concentric orbital plasma filaments
        for i in 0..<14 {
            let frac = Double(i) / 14.0
            let r = radius * (1.06 + frac * 1.25)
            let phase = t * (0.22 - frac * 0.09) + frac * 4.2
            var arc = Path()
            let segments = 48
            for s in 0...segments {
                let ang = (Double(s) / Double(segments)) * .pi * 2 + phase
                let x = center.x + cos(ang) * r * (1.0 + 0.12 * sin(ang * 2))
                let y = center.y + sin(ang) * r * 0.94
                if s == 0 {
                    arc.move(to: CGPoint(x: x, y: y))
                } else {
                    arc.addLine(to: CGPoint(x: x, y: y))
                }
            }
            let opacity = max(0.05, 0.34 * (1.0 - frac))
            ctx.stroke(
                arc,
                with: .color(Color(red: 0.76 + frac * 0.14, green: 0.88 - frac * 0.18, blue: 0.98 - frac * 0.28).opacity(opacity)),
                lineWidth: 1.3
            )
        }

        // Photon ring + event horizon core
        let coreRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 10))
            layer.stroke(
                Path(ellipseIn: coreRect.insetBy(dx: -3, dy: -3)),
                with: .color(Color(red: 0.86, green: 0.96, blue: 1.0).opacity(0.85)),
                lineWidth: 5
            )
        }
        ctx.fill(
            Path(ellipseIn: coreRect),
            with: .radialGradient(
                Gradient(colors: [
                    Color.black,
                    Color(red: 0.01, green: 0.02, blue: 0.04),
                    Color(red: 0.03, green: 0.08, blue: 0.14)
                ]),
                center: center,
                startRadius: radius * 0.65,
                endRadius: radius
            )
        )

        // Foreground bright dust plane crossing in front of the black hole
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 14))
            var beam = Path()
            let beamY = center.y + radius * 0.28
            beam.move(to: CGPoint(x: -40, y: beamY + 18))
            beam.addQuadCurve(
                to: CGPoint(x: size.width + 40, y: beamY - 8),
                control: CGPoint(x: center.x, y: beamY + 42 + sin(t * 0.25) * 6)
            )
            layer.stroke(
                beam,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.56, green: 0.72, blue: 0.88).opacity(0.08),
                        Color(red: 0.86, green: 0.94, blue: 1.0).opacity(0.45),
                        Color(red: 0.82, green: 0.52, blue: 0.36).opacity(0.42),
                        Color(red: 0.45, green: 0.26, blue: 0.20).opacity(0.10)
                    ]),
                    startPoint: CGPoint(x: 0, y: beamY),
                    endPoint: CGPoint(x: size.width, y: beamY)
                ),
                lineWidth: radius * 0.34
            )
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

        for i in 0..<70 {
            let sx = pseudoRandom(i * 13 + 3) * size.width
            let sy = pseudoRandom(i * 29 + 7) * size.height * 0.72
            let twinkle = 0.25 + 0.45 * (0.5 + 0.5 * sin(t * (0.8 + pseudoRandom(i) * 1.4) + Double(i)))
            let r = 0.7 + pseudoRandom(i * 7) * 1.3
            ctx.fill(Path(ellipseIn: CGRect(x: sx, y: sy, width: r * 2, height: r * 2)), with: .color(.white.opacity(twinkle)))
        }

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

        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 72))
            let c1 = CGPoint(x: size.width * (0.28 + 0.05 * sin(t * 0.08)), y: size.height * 0.38)
            let c2 = CGPoint(x: size.width * (0.74 + 0.05 * cos(t * 0.07)), y: size.height * 0.62)
            layer.fill(Path(ellipseIn: CGRect(x: c1.x - 260, y: c1.y - 180, width: 520, height: 360)), with: .color(Color(red: 0.26, green: 0.22, blue: 0.68).opacity(0.32)))
            layer.fill(Path(ellipseIn: CGRect(x: c2.x - 280, y: c2.y - 190, width: 560, height: 380)), with: .color(Color(red: 0.12, green: 0.44, blue: 0.66).opacity(0.26)))
        }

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
    }

    private func pseudoRandom(_ seed: Int) -> Double {
        let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }
}
