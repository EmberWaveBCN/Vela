//
//  WallsFlowWallpaperLayer.swift
//  Vela
//
//  Full-bleed live wallpaper engine for the WallsFlow new-tab page across
//  iPhone, iPad, and macOS:
//  - Built-in GPU-accelerated "晨雾山林" (Misty Forest) animated scene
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
            WallsFlowMistyForestSceneView(isPaused: effectivePaused)
                .saturation(0.42)
                .brightness(-0.22)
        } else {
            switch wallpaper {
            case .customVideo:
                if let url = customVideoURL {
                    LoopingVideoWallpaperView(url: url, isPaused: effectivePaused)
                        .id("video-\(mediaRevision)-\(url.lastPathComponent)")
                } else {
                    WallsFlowMistyForestSceneView(isPaused: effectivePaused)
                }
            case .customImage:
                if let url = customImageURL, let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .id("image-\(mediaRevision)-\(url.lastPathComponent)")
                } else {
                    WallsFlowMistyForestSceneView(isPaused: effectivePaused)
                }
            case .mistyForest:
                WallsFlowMistyForestSceneView(isPaused: effectivePaused)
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

// MARK: - Built-in "晨雾山林" Live Wallpaper

private struct WallsFlowMistyForestSceneView: View {
    let isPaused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
            let t = isPaused ? 12.0 : context.date.timeIntervalSinceReferenceDate
            Canvas(opaque: true, colorMode: .linear, rendersAsynchronously: true) { ctx, size in
                drawMistyForest(ctx: &ctx, size: size, t: t)
            }
        }
    }

    private func drawMistyForest(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)

        // Dawn sky gradient over tranquil pine valleys
        ctx.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.05, green: 0.12, blue: 0.15),
                    Color(red: 0.12, green: 0.24, blue: 0.26),
                    Color(red: 0.26, green: 0.42, blue: 0.41),
                    Color(red: 0.48, green: 0.61, blue: 0.56)
                ]),
                startPoint: CGPoint(x: size.width * 0.5, y: 0),
                endPoint: CGPoint(x: size.width * 0.5, y: size.height * 0.85)
            )
        )

        // Soft volumetric morning sun glow behind distant peaks
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 68))
            let sunX = size.width * (0.64 + 0.03 * sin(t * 0.08))
            let sunY = size.height * (0.34 + 0.015 * cos(t * 0.07))
            let r = min(size.width, size.height) * 0.36
            layer.fill(
                Path(ellipseIn: CGRect(x: sunX - r, y: sunY - r * 0.72, width: r * 2, height: r * 1.44)),
                with: .color(Color(red: 0.88, green: 0.94, blue: 0.86).opacity(0.24))
            )
        }

        // Layered mountain silhouettes with subtle atmospheric haze between ridges
        let ridges: [(yRatio: Double, amp: Double, freq: Double, phase: Double, color: Color)] = [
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

            // Drifting valley mist ribbon tucked between each mountain range
            if idx < 3 {
                ctx.drawLayer { layer in
                    layer.addFilter(.blur(radius: 44))
                    let d = Double(idx)
                    let span = max(1, size.width + 520)
                    let drift = ((t * (9.5 + d * 4.5) + d * 360).truncatingRemainder(dividingBy: span)) - 260
                    let mistY = size.height * (ridge.yRatio + 0.05)
                    layer.fill(
                        Path(ellipseIn: CGRect(x: drift - 220, y: mistY - 46, width: 540, height: 92)),
                        with: .color(Color(red: 0.86, green: 0.94, blue: 0.92).opacity(0.14 - d * 0.02))
                    )
                    let drift2 = (((t * (7.0 + d * 3.2) + d * 210 + span * 0.5).truncatingRemainder(dividingBy: span))) - 260
                    layer.fill(
                        Path(ellipseIn: CGRect(x: drift2 - 200, y: mistY - 38, width: 480, height: 78)),
                        with: .color(Color(red: 0.80, green: 0.91, blue: 0.89).opacity(0.11 - d * 0.015))
                    )
                }
            }
        }

        // Subtle sunlit floating pollen / forest dust motes
        for i in 0..<26 {
            let speed = 3.5 + pseudoRandom(i * 11 + 3) * 5.5
            let rawX = pseudoRandom(i * 17 + 7) * size.width + t * speed
            let x = rawX.truncatingRemainder(dividingBy: max(1, size.width))
            let y = pseudoRandom(i * 29 + 5) * size.height * 0.78 + sin(t * 0.6 + Double(i)) * 10
            let r = 0.8 + pseudoRandom(i * 7 + 1) * 1.3
            let alpha = 0.10 + 0.20 * (0.5 + 0.5 * sin(t * 0.9 + Double(i) * 1.7))
            ctx.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                with: .color(Color(red: 0.92, green: 0.98, blue: 0.90).opacity(alpha))
            )
        }
    }

    private func pseudoRandom(_ seed: Int) -> Double {
        let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }
}
