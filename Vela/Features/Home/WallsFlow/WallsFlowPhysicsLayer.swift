//
//  WallsFlowPhysicsLayer.swift
//  Vela
//
//  Cinematic four-season 2D physics simulation with true geometry-aware
//  contours, physical angle-of-repose snow mechanics, real-time sidebar
//  snowplow interaction, and lifelike seasonal visuals:
//  - Spring (春 · 春风花雨): drifting notched sakura/blossom petals with 3D
//    aerodynamic flutter + multi-depth diagonal spring drizzle, expanding
//    contact ripples, and glistening edge drips.
//  - Summer (夏 · 盛夏雨滴): subtle glass condensation mist + optically shaded
//    refractive raindrops (bottom caustic arc, upper shadow meniscus, pinpoint
//    specular) with stick-slip sliding, wet trails, coalescence, and
//    windshield-wiper mist clearing.
//  - Autumn (秋 · 秋风红枫): detailed 5-lobe Japanese maple & fan ginkgo leaves
//    with fine veins tumbling in 3D curl wind, settling as individual
//    overlapping fallen leaves on UI contours and floor (never painted as an
//    orange snowdrift).
//  - Winter (冬 · 冬日飘雪): pixel-accurate CoreText glyph contours & curved
//    surface normals, obstacle sheltering (no ghosting through solid UI),
//    world-space angle-of-repose sliding & avalanching snow clumps, fluffy
//    multi-layer snow rendering with contact AO & ice-crystal sparkle, plus
//    non-destructive sidebar snowplow animation.
//

import CoreText
import SwiftUI
import UIKit

public enum WallsFlowColliderShape: Equatable, Sendable {
    case roundedRect(cornerRadius: CGFloat)
    case circle
    /// Legacy heuristic clock numeral collider kept for compatibility.
    case clockDigits(capTopRatio: CGFloat, glyphSpans: [ClosedRange<CGFloat>])
    /// Pixel-exact normalized top-surface contour sampled from real rendered
    /// typography (CoreText) or arbitrary silhouettes. Each entry is the
    /// downward offset ratio (`0...1` of `rect.height`) or `nil` for open gaps.
    case sampledContour(topOffsets: [CGFloat?])
}

public struct WallsFlowColliderSurface: Equatable, Sendable {
    public let id: String
    public let rect: CGRect
    public let shape: WallsFlowColliderShape
    public let maxCapHeight: CGFloat
    public let insetX: CGFloat
    /// Solid UI panels (search bar, shortcuts dock, buttons, drawer) block
    /// active foreground snow from ghosting through to lower layers.
    public let blocksFallingParticles: Bool

    public init(
        id: String,
        rect: CGRect,
        shape: WallsFlowColliderShape = .roundedRect(cornerRadius: 12),
        maxCapHeight: CGFloat = 7.5,
        insetX: CGFloat = 6,
        blocksFallingParticles: Bool = true
    ) {
        self.id = id
        self.rect = rect
        self.shape = shape
        self.maxCapHeight = maxCapHeight
        self.insetX = insetX
        self.blocksFallingParticles = blocksFallingParticles
    }

    /// Returns the exact physical top Y coordinate at normalized horizontal
    /// position `u` in `0...1`, or `nil` if `u` falls in an empty gap (e.g. `:`
    /// between clock digits or outside the active circle upper dome).
    public func surfaceY(atNormalizedX u: CGFloat) -> CGFloat? {
        let clamped = max(0, min(1, u))
        let left = rect.minX + insetX
        let right = rect.maxX - insetX
        let span = right - left
        guard span > 4 else { return nil }
        let x = left + clamped * span

        switch shape {
        case let .roundedRect(cornerRadius):
            let r = min(cornerRadius, rect.height * 0.5, rect.width * 0.5)
            let distFromLeftEdge = x - rect.minX
            let distFromRightEdge = rect.maxX - x
            if distFromLeftEdge < r {
                let dx = r - distFromLeftEdge
                let drop = r - sqrt(max(0, r * r - dx * dx))
                return rect.minY + drop
            } else if distFromRightEdge < r {
                let dx = r - distFromRightEdge
                let drop = r - sqrt(max(0, r * r - dx * dx))
                return rect.minY + drop
            }
            return rect.minY

        case .circle:
            let radius = min(rect.width, rect.height) * 0.5
            let cx = rect.midX
            let cy = rect.midY
            let dx = x - cx
            // Upper ~112° dome where snow/leaves can touch before sliding off
            guard abs(dx) <= radius * 0.86 else { return nil }
            let arcHeight = sqrt(max(0, radius * radius - dx * dx))
            return cy - arcHeight

        case let .clockDigits(capTopRatio, glyphSpans):
            guard let activeSpan = glyphSpans.first(where: { $0.contains(clamped) }) else {
                return nil
            }
            let width = max(0.01, activeSpan.upperBound - activeSpan.lowerBound)
            let local = (clamped - activeSpan.lowerBound) / width
            let edgeDist = min(local, 1 - local)
            let shoulderDrop = edgeDist < 0.18 ? (0.18 - edgeDist) * 14.0 : 0
            return rect.minY + rect.height * capTopRatio + shoulderDrop

        case let .sampledContour(topOffsets):
            guard !topOffsets.isEmpty else { return nil }
            let scaled = clamped * CGFloat(topOffsets.count - 1)
            let idx0 = max(0, min(topOffsets.count - 1, Int(floor(scaled))))
            let idx1 = max(0, min(topOffsets.count - 1, idx0 + 1))
            let frac = scaled - CGFloat(idx0)
            switch (topOffsets[idx0], topOffsets[idx1]) {
            case let (.some(a), .some(b)):
                let ratio = a + (b - a) * frac
                return rect.minY + rect.height * ratio
            case let (.some(a), .none):
                return frac < 0.45 ? rect.minY + rect.height * a : nil
            case let (.none, .some(b)):
                return frac > 0.55 ? rect.minY + rect.height * b : nil
            case (.none, .none):
                return nil
            }
        }
    }

    /// Physical surface slope `dY / dX` at normalized `u` (positive = slopes
    /// downward to the right; negative = slopes downward to the left).
    public func surfaceSlope(atNormalizedX u: CGFloat) -> CGFloat {
        let span = max(4, (rect.maxX - insetX) - (rect.minX + insetX))
        let du: CGFloat = min(0.04, max(0.008, 3.0 / span))
        let uL = max(0, u - du)
        let uR = min(1, u + du)
        guard let yL = surfaceY(atNormalizedX: uL),
              let yR = surfaceY(atNormalizedX: uR) else {
            return 0
        }
        let dx = max(1, (uR - uL) * span)
        return (yR - yL) / dx
    }

    /// Computes normalized horizontal glyph spans for a monospaced clock string
    /// (e.g. "19:25" -> 4 spans for 1, 9, 2, 5, skipping the narrow `:` colon).
    public static func clockGlyphSpans(for formattedClock: String) -> [ClosedRange<CGFloat>] {
        let chars = Array(formattedClock)
        guard !chars.isEmpty else { return [] }
        let weights: [CGFloat] = chars.map { ch in
            if ch == ":" || ch == " " { return 0.36 }
            return 1.0
        }
        let total = max(1, weights.reduce(0, +))
        var cursor: CGFloat = 0
        var spans: [ClosedRange<CGFloat>] = []
        for (idx, ch) in chars.enumerated() {
            let w = weights[idx]
            let start = cursor / total
            let end = (cursor + w) / total
            cursor += w
            if ch.isNumber {
                let pad = (end - start) * 0.14
                if end - pad > start + pad {
                    spans.append((start + pad)...(end - pad))
                }
            }
        }
        return spans
    }

    /// Samples the exact rendered top-edge contour of a clock string using
    /// CoreText with the same rounded bold monospaced-digit font used by
    /// `WallsFlowHomeView`, masking out `:` colons so snow/leaves rest flush on
    /// real numeral caps (curves on 0/2/3/6/8/9, angles on 1/4, flats on 5/7).
    public static func sampledClockContour(
        for formattedClock: String,
        fontSize: CGFloat,
        samples: Int = 96
    ) -> [CGFloat?] {
        WallsFlowGlyphContourCache.shared.contour(
            for: formattedClock,
            fontSize: fontSize,
            samples: samples
        )
    }
}

// MARK: - CoreText Glyph Contour Sampler & Cache

private final class WallsFlowGlyphContourCache: @unchecked Sendable {
    static let shared = WallsFlowGlyphContourCache()

    private let lock = NSLock()
    private var cache: [String: [CGFloat?]] = [:]
    private var fontCache: [Int: UIFont] = [:]

    func contour(for text: String, fontSize: CGFloat, samples: Int) -> [CGFloat?] {
        let clampedSamples = max(24, min(160, samples))
        let roundedSize = Int(fontSize.rounded())
        let key = "\(text)|\(roundedSize)|\(clampedSamples)"

        lock.lock()
        if let hit = cache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let result = computeContour(for: text, fontSize: fontSize, samples: clampedSamples)

        lock.lock()
        if cache.count >= 144 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = result
        lock.unlock()

        return result
    }

    private func cachedRoundedMonoFont(size fontSize: CGFloat) -> UIFont {
        let key = Int(fontSize.rounded())
        lock.lock()
        if let existing = fontCache[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let baseFont = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        let roundedDesc = baseFont.fontDescriptor.withDesign(.rounded) ?? baseFont.fontDescriptor
        let monoFeature: [UIFontDescriptor.FeatureKey: Any] = [
            .type: kNumberSpacingType,
            .selector: kMonospacedNumbersSelector
        ]
        let finalDesc = roundedDesc.addingAttributes([.featureSettings: [monoFeature]])
        let uiFont = UIFont(descriptor: finalDesc, size: fontSize)

        lock.lock()
        fontCache[key] = uiFont
        lock.unlock()
        return uiFont
    }

    private func computeContour(for text: String, fontSize: CGFloat, samples: Int) -> [CGFloat?] {
        guard !text.isEmpty else { return Array(repeating: nil, count: samples) }

        let uiFont = cachedRoundedMonoFont(size: fontSize)

        let attr = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: uiFont,
                .foregroundColor: UIColor.white
            ]
        )

        // Make `:` and whitespace transparent while preserving exact typographic advance
        for (idx, scalar) in text.utf16.enumerated() {
            if scalar == UInt16(UInt8(ascii: ":")) || scalar == UInt16(UInt8(ascii: " ")) {
                attr.addAttribute(.foregroundColor, value: UIColor.clear, range: NSRange(location: idx, length: 1))
            }
        }

        let ctLine = CTLineCreateWithAttributedString(attr)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading))
        let lineHeight = max(1, ascent + descent + leading)
        guard lineWidth > 2 else {
            return Array(repeating: nil, count: samples)
        }

        let bmpW = samples
        let bmpH = 64
        var pixels = [UInt8](repeating: 0, count: bmpW * bmpH)

        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: bmpW,
            height: bmpH,
            bitsPerComponent: 8,
            bytesPerRow: bmpW,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return Array(repeating: nil, count: samples)
        }

        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: bmpW, height: bmpH))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Map typographic rect (lineWidth x lineHeight) into (bmpW x bmpH)
        let scaleX = CGFloat(bmpW) / lineWidth
        let scaleY = CGFloat(bmpH) / lineHeight
        ctx.scaleBy(x: scaleX, y: scaleY)
        ctx.textPosition = CGPoint(x: 0, y: descent + leading * 0.5)
        CTLineDraw(ctLine, ctx)

        // In Quartz grayscale CGBitmapContext, row 0 in memory is the TOP edge.
        var offsets = [CGFloat?](repeating: nil, count: bmpW)
        for col in 0..<bmpW {
            for row in 0..<bmpH {
                if pixels[row * bmpW + col] > 92 {
                    // Only accept upper half/65% of the glyph (ignore lone low serifs/dots)
                    let ratio = CGFloat(row) / CGFloat(bmpH)
                    if ratio < 0.62 {
                        offsets[col] = ratio
                    }
                    break
                }
            }
        }

        // Reject isolated 1-pixel noise spikes for cleaner snow caps
        var cleaned = offsets
        for i in 0..<bmpW {
            if offsets[i] != nil {
                let leftNil = (i == 0) || (offsets[i - 1] == nil)
                let rightNil = (i == bmpW - 1) || (offsets[i + 1] == nil)
                if leftNil && rightNil {
                    cleaned[i] = nil
                }
            }
        }
        return cleaned
    }
}

struct WallsFlowColliderPreferenceKey: PreferenceKey {
    static var defaultValue: [WallsFlowColliderSurface] = []
    static func reduce(value: inout [WallsFlowColliderSurface], nextValue: () -> [WallsFlowColliderSurface]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    func wallsFlowSnowCollider(
        id: String,
        coordinateSpaceName: String,
        shape: WallsFlowColliderShape = .roundedRect(cornerRadius: 12),
        maxCapHeight: CGFloat = 7.0,
        insetX: CGFloat = 6,
        blocksFallingParticles: Bool = true
    ) -> some View {
        background {
            GeometryReader { geo in
                let frame = geo.frame(in: .named(coordinateSpaceName))
                Color.clear.preference(
                    key: WallsFlowColliderPreferenceKey.self,
                    value: frame.width > 12 && frame.height > 12
                        ? [
                            WallsFlowColliderSurface(
                                id: id,
                                rect: frame,
                                shape: shape,
                                maxCapHeight: maxCapHeight,
                                insetX: insetX,
                                blocksFallingParticles: blocksFallingParticles
                            )
                        ]
                        : []
                )
            }
        }
    }
}

// MARK: - Pointer / Touch & Sidebar Snowplow Bridge

final class WallsFlowPhysicsController: @unchecked Sendable {
    struct BrushEvent {
        let point: CGPoint
        let velocity: CGVector
    }

    private let lock = NSLock()
    private var pendingBrushes: [BrushEvent] = []
    private var currentSidebarRect: CGRect? = nil

    func enqueueBrush(at point: CGPoint, velocity: CGVector) {
        lock.lock()
        if pendingBrushes.count >= 28 {
            pendingBrushes.removeFirst(pendingBrushes.count - 27)
        }
        pendingBrushes.append(BrushEvent(point: point, velocity: velocity))
        lock.unlock()
    }

    func drainBrushes() -> [BrushEvent] {
        lock.lock()
        let copy = pendingBrushes
        pendingBrushes.removeAll(keepingCapacity: true)
        lock.unlock()
        return copy
    }

    /// Updates the live screen-space occupied rect of the floating settings
    /// sidebar (in canvas coordinates) so the simulation drives a real-time
    /// snowplow sweep without ever resizing or resetting the snow canvas.
    func updateSidebarObstacle(_ rect: CGRect?) {
        lock.lock()
        currentSidebarRect = rect
        lock.unlock()
    }

    func latestSidebarObstacle() -> CGRect? {
        lock.lock()
        let rect = currentSidebarRect
        lock.unlock()
        return rect
    }
}

// MARK: - Stateful Cinematic Four-Season Physics Simulation

final class WallsFlowPhysicsSimulation: @unchecked Sendable {
    struct Particle {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var impulseX: CGFloat
        var impulseY: CGFloat
        var radius: CGFloat
        var depth: CGFloat
        var phase: CGFloat
        var rotation: CGFloat
        var angularVelocity: CGFloat
        var tilt: CGFloat
        var colorVariant: Int
        var opacity: Double
        /// Spring: `0` = fine rain streak, `1` = sakura blossom petal.
        /// Autumn: `0` = 5-lobe maple leaf, `1` = fan ginkgo leaf.
        /// Winter: `0` = soft flake, `1` = crystalline snowflake.
        var subKind: Int
    }

    struct GlassDrop {
        var x: CGFloat
        var y: CGFloat
        var radius: CGFloat
        var vy: CGFloat
        var vx: CGFloat
        var trailTimer: CGFloat
        var isMicroTrail: Bool
        var alpha: Double
        var wobblePhase: CGFloat
    }

    struct MistWipeStroke {
        var from: CGPoint
        var to: CGPoint
        var radius: CGFloat
        var age: CGFloat
        var maxAge: CGFloat
    }

    struct EdgeDrip {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var radius: CGFloat
        var life: CGFloat
        var maxLife: CGFloat
    }

    struct SettledLeaf {
        var x: CGFloat
        var y: CGFloat
        var surfaceId: String?
        var normalizedU: CGFloat
        var radius: CGFloat
        var rotation: CGFloat
        var tilt: CGFloat
        var colorVariant: Int
        var isGinkgo: Bool
        var opacity: Double
    }

    struct Ripple {
        var x: CGFloat
        var y: CGFloat
        var radius: CGFloat
        var maxRadius: CGFloat
        var life: CGFloat
        var maxLife: CGFloat
    }

    struct BurstParticle {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var radius: CGFloat
        var rotation: CGFloat
        var angularVelocity: CGFloat
        var colorVariant: Int
        var isGinkgo: Bool
        var life: CGFloat
        var maxLife: CGFloat
        var kind: Kind

        enum Kind {
            case snowPuff
            case snowAvalanche
            case waterSplash
            case sweptLeaf
            case sakuraBurst
        }
    }

    private let bottomBins = 160
    private let surfaceBins = 48
    /// `tan(38°)` — natural dry-to-moist snow angle of repose.
    private let snowTanRepose: CGFloat = 0.78

    var particles: [Particle] = []
    var glassDrops: [GlassDrop] = []
    var mistWipes: [MistWipeStroke] = []
    var edgeDrips: [EdgeDrip] = []
    var settledLeaves: [SettledLeaf] = []
    var ripples: [Ripple] = []
    var bursts: [BurstParticle] = []
    var bottomDrift: [CGFloat] = []
    var surfaceCaps: [String: [CGFloat]] = [:]

    private var lastTime: TimeInterval?
    private var lastEffect: WallsFlowParticleEffect = .none
    private var lastSize: CGSize = .zero
    private var lastResetToken: Int = -1
    private var lastSidebarRect: CGRect? = nil
    private var rng: UInt64 = 0x517CC1B727220A95

    private func nextUnit() -> CGFloat {
        rng ^= rng >> 12
        rng ^= rng << 25
        rng ^= rng >> 27
        let val = rng &* 2685821657736338717
        return CGFloat(val >> 40) / CGFloat(1 << 24)
    }

    func reset(for effect: WallsFlowParticleEffect, size: CGSize, intensity: Double) {
        lastEffect = effect
        lastSize = size
        bursts.removeAll()
        ripples.removeAll()
        edgeDrips.removeAll()
        mistWipes.removeAll()
        glassDrops.removeAll()
        settledLeaves.removeAll()
        surfaceCaps.removeAll()
        bottomDrift = Array(repeating: 0, count: bottomBins)

        if effect == .summerDrops {
            particles.removeAll()
            let count = dropCount(intensity: intensity)
            glassDrops = (0..<count).map { _ in spawnGlassDrop(size: size, randomY: true) }
        } else {
            let targetCount = particleCount(for: effect, intensity: intensity)
            particles = (0..<targetCount).map { idx in
                spawnParticle(effect: effect, size: size, anywhereY: true, indexHint: idx)
            }
        }
    }

    private func dropCount(intensity: Double) -> Int {
        let c = max(0.2, min(1.0, intensity))
        return Int(42 + c * 68)
    }

    private func particleCount(for effect: WallsFlowParticleEffect, intensity: Double) -> Int {
        let clamped = max(0.2, min(1.0, intensity))
        switch effect {
        case .none, .summerDrops: return 0
        case .springRain: return Int(72 + clamped * 88)
        case .autumnLeaves: return Int(24 + clamped * 34)
        case .winterSnow: return Int(58 + clamped * 84)
        }
    }

    private func spawnGlassDrop(size: CGSize, randomY: Bool) -> GlassDrop {
        let w = max(1, size.width)
        let h = max(1, size.height)
        let r = 1.5 + pow(nextUnit(), 1.9) * 5.2
        return GlassDrop(
            x: nextUnit() * w,
            y: randomY ? nextUnit() * h : -r * 2,
            radius: r,
            vy: r > 4.2 ? (20 + nextUnit() * 38) : 0,
            vx: 0,
            trailTimer: 0,
            isMicroTrail: false,
            alpha: 0.60 + Double(nextUnit()) * 0.35,
            wobblePhase: nextUnit() * .pi * 2
        )
    }

    private func spawnParticle(
        effect: WallsFlowParticleEffect,
        size: CGSize,
        anywhereY: Bool,
        indexHint: Int = -1
    ) -> Particle {
        let w = max(1, size.width)
        let h = max(1, size.height)
        let y = anywhereY ? nextUnit() * h : -nextUnit() * 44 - 10

        switch effect {
        case .winterSnow:
            // Depth spectrum: <0.30 distant soft background snow (behind UI),
            // 0.30...1.0 interactive midground & foreground flakes that obey full
            // obstacle collision, sliding, and shelter shadows.
            let rawDepth = nextUnit()
            let depth = 0.18 + rawDepth * 0.82
            let isCrystal = depth > 0.62 && nextUnit() < 0.42
            let r = isCrystal ? (2.2 + depth * 2.4) : (0.9 + depth * 2.5)
            return Particle(
                x: nextUnit() * w,
                y: y,
                vx: (nextUnit() - 0.5) * 10,
                vy: 18 + depth * 34 + nextUnit() * 12,
                impulseX: 0,
                impulseY: 0,
                radius: r,
                depth: depth,
                phase: nextUnit() * .pi * 2,
                rotation: nextUnit() * .pi * 2,
                angularVelocity: (nextUnit() - 0.5) * 1.4,
                tilt: 0,
                colorVariant: 0,
                opacity: 0.28 + Double(depth) * 0.66,
                subKind: isCrystal ? 1 : 0
            )

        case .autumnLeaves:
            let depth = 0.40 + nextUnit() * 0.60
            let isGinkgo = nextUnit() < 0.36
            let r = (isGinkgo ? 6.0 : 6.8) + depth * 5.6
            return Particle(
                x: nextUnit() * w,
                y: y,
                vx: 12 + nextUnit() * 22,
                vy: 24 + depth * 24 + nextUnit() * 14,
                impulseX: 0,
                impulseY: 0,
                radius: r,
                depth: depth,
                phase: nextUnit() * .pi * 2,
                rotation: nextUnit() * .pi * 2,
                angularVelocity: (nextUnit() - 0.5) * 3.4,
                tilt: nextUnit() * .pi * 2,
                colorVariant: Int(nextUnit() * 5) % 5,
                opacity: 0.74 + Double(depth) * 0.24,
                subKind: isGinkgo ? 1 : 0
            )

        case .springRain:
            // Blend ~30% drifting sakura blossom petals with ~70% fine spring drizzle
            let isPetal = indexHint >= 0 ? (indexHint % 10 < 3) : (nextUnit() < 0.30)
            if isPetal {
                let depth = 0.42 + nextUnit() * 0.58
                return Particle(
                    x: nextUnit() * (w + 100) - 50,
                    y: y,
                    vx: 18 + nextUnit() * 22,
                    vy: 26 + depth * 22 + nextUnit() * 14,
                    impulseX: 0,
                    impulseY: 0,
                    radius: 4.0 + depth * 3.8,
                    depth: depth,
                    phase: nextUnit() * .pi * 2,
                    rotation: nextUnit() * .pi * 2,
                    angularVelocity: (nextUnit() - 0.5) * 3.0,
                    tilt: nextUnit() * .pi * 2,
                    colorVariant: Int(nextUnit() * 3) % 3,
                    opacity: 0.62 + Double(depth) * 0.34,
                    subKind: 1
                )
            } else {
                let depth = 0.35 + nextUnit() * 0.65
                return Particle(
                    x: nextUnit() * (w + 160) - 80,
                    y: y,
                    vx: -48 - depth * 24,
                    vy: 360 + depth * 280,
                    impulseX: 0,
                    impulseY: 0,
                    radius: 0.75 + depth * 0.65,
                    depth: depth,
                    phase: nextUnit() * .pi * 2,
                    rotation: 0,
                    angularVelocity: 0,
                    tilt: 0,
                    colorVariant: 0,
                    opacity: 0.18 + Double(depth) * 0.28,
                    subKind: 0
                )
            }

        case .none, .summerDrops:
            return Particle(
                x: 0, y: 0, vx: 0, vy: 0, impulseX: 0, impulseY: 0,
                radius: 1, depth: 1, phase: 0, rotation: 0,
                angularVelocity: 0, tilt: 0, colorVariant: 0, opacity: 0, subKind: 0
            )
        }
    }

    // MARK: - Sidebar Snowplow Physics (Non-Destructive Displacement)

    /// Physically displaces snowdrifts, settled autumn leaves, or summer
    /// droplets leftward as the floating settings drawer slides out from the
    /// right edge — without resetting or disturbing any accumulation outside
    /// the drawer's occupied zone.
    func applySidebarPlow(
        previousRect: CGRect?,
        currentRect: CGRect?,
        size: CGSize,
        effect: WallsFlowParticleEffect
    ) {
        guard let curr = currentRect, curr.width > 4, size.width > 10, size.height > 10 else {
            return
        }

        let prevMinX = previousRect?.minX ?? size.width
        let currMinX = curr.minX
        let deltaX = prevMinX - currMinX // positive when opening leftward

        // 1. Keep active floor zone under the drawer swept & plow advancing snow/leaves leftward
        if effect == .winterSnow, bottomDrift.count == bottomBins {
            let binWidth = size.width / CGFloat(bottomBins)
            let startBin = max(0, min(bottomBins - 1, Int(floor(currMinX / max(1, binWidth)))))
            let endBin = max(startBin, min(bottomBins - 1, Int(ceil(curr.maxX / max(1, binWidth)))))

            var displacedVolume: CGFloat = 0
            for bin in startBin...endBin {
                let h = bottomDrift[bin]
                if h > 0.05 {
                    displacedVolume += h
                    bottomDrift[bin] = 0
                }
            }

            if displacedVolume > 0.15 {
                // Heap ~80% of plowed snow into a curved ridge just left of the drawer's leading edge
                let ridgeCap: CGFloat = 38.0
                let heapVolume = displacedVolume * 0.82
                let ridgeWidthBins = max(4, min(14, Int(ceil(42.0 / max(1, binWidth)))))
                var weights: [CGFloat] = []
                var weightSum: CGFloat = 0
                for offset in 1...ridgeWidthBins {
                    let target = startBin - offset
                    guard target >= 0 else { break }
                    let t = CGFloat(offset - 1) / CGFloat(max(1, ridgeWidthBins - 1))
                    let w = pow(1.0 - t, 1.55) + 0.12
                    weights.append(w)
                    weightSum += w
                }
                if weightSum > 0 {
                    for (idx, w) in weights.enumerated() {
                        let target = startBin - (idx + 1)
                        bottomDrift[target] = min(ridgeCap, bottomDrift[target] + heapVolume * (w / weightSum))
                    }
                }

                // Launch crisp leftward snow puffs right along the snowplow's leading edge
                let puffCount = min(14, max(2, Int(displacedVolume * 0.55) + (deltaX > 4 ? 3 : 0)))
                let plowSpeed = max(90, min(360, abs(deltaX) * 24))
                for _ in 0..<puffCount {
                    let puffY = size.height - 2 - nextUnit() * min(24, max(6, displacedVolume))
                    spawnBurst(
                        at: CGPoint(x: max(4, currMinX - nextUnit() * 10), y: puffY),
                        vx: -plowSpeed * (0.45 + nextUnit() * 0.65),
                        vy: -48 - nextUnit() * 105,
                        radius: 1.5 + nextUnit() * 2.5,
                        kind: .snowPuff
                    )
                }
            }

            // Gentle aerodynamic wake on airborne flakes near the advancing drawer edge
            if deltaX > 1.5 {
                let wakeWidth: CGFloat = 54
                let pushVx = -min(260, deltaX * 20)
                for i in particles.indices {
                    let p = particles[i]
                    if p.x >= currMinX - wakeWidth && p.x <= curr.maxX && p.y >= curr.minY && p.y <= curr.maxY {
                        let factor = max(0.15, 1.0 - abs(p.x - currMinX) / wakeWidth)
                        particles[i].impulseX = max(-280, particles[i].impulseX + pushVx * factor * p.depth)
                        particles[i].impulseY -= 18 * factor
                    }
                }
            }
        } else if effect == .autumnLeaves {
            // Sweep floor settled leaves leftward ahead of the drawer edge
            var sweptCount = 0
            for idx in settledLeaves.indices {
                guard settledLeaves[idx].surfaceId == nil else { continue }
                if settledLeaves[idx].x >= currMinX - 4 && settledLeaves[idx].x <= curr.maxX + 6 {
                    if deltaX > 2 && nextUnit() < 0.35 && sweptCount < 8 {
                        let leaf = settledLeaves[idx]
                        spawnBurst(
                            at: CGPoint(x: currMinX - 4, y: leaf.y - 4),
                            vx: -max(110, min(300, deltaX * 22)) - nextUnit() * 70,
                            vy: -70 - nextUnit() * 110,
                            radius: leaf.radius,
                            colorVariant: leaf.colorVariant,
                            isGinkgo: leaf.isGinkgo,
                            kind: .sweptLeaf
                        )
                        sweptCount += 1
                        settledLeaves[idx].x = max(12, currMinX - 10 - nextUnit() * 38)
                        settledLeaves[idx].rotation += (nextUnit() - 0.5) * 1.6
                    } else {
                        // Push leaf neatly into a natural pile left of the drawer
                        settledLeaves[idx].x = max(12, currMinX - 6 - nextUnit() * 34)
                        settledLeaves[idx].y = min(size.height - 3, max(size.height - 16, settledLeaves[idx].y - nextUnit() * 2.5))
                        settledLeaves[idx].rotation += (nextUnit() - 0.5) * 0.5
                    }
                }
            }
        } else if effect == .summerDrops, deltaX > 1.5 {
            // Advancing glass drawer wipes droplets cleanly from its swept strip
            let sweepMin = currMinX - 8
            let sweepMax = prevMinX + 8
            var kept: [GlassDrop] = []
            kept.reserveCapacity(glassDrops.count)
            for d in glassDrops {
                if d.x >= sweepMin && d.x <= sweepMax && d.y >= curr.minY && d.y <= curr.maxY {
                    if !d.isMicroTrail && nextUnit() < 0.35 {
                        spawnBurst(
                            at: CGPoint(x: currMinX - 3, y: d.y),
                            vx: -90 - nextUnit() * 90,
                            vy: -25 - nextUnit() * 50,
                            radius: max(1.1, d.radius * 0.4),
                            kind: .waterSplash
                        )
                    }
                    continue
                }
                kept.append(d)
            }
            glassDrops = kept
        } else if effect == .springRain, deltaX > 1.5 {
            let pushVx = -min(220, deltaX * 18)
            for i in particles.indices where particles[i].subKind == 1 {
                if particles[i].x >= currMinX - 50 && particles[i].x <= curr.maxX {
                    particles[i].impulseX = max(-240, particles[i].impulseX + pushVx * 0.45)
                }
            }
        }
    }

    // MARK: - Interactive Physics Brush (All 4 Seasons)

    func brush(
        at point: CGPoint,
        velocity: CGVector,
        size: CGSize,
        colliders: [WallsFlowColliderSurface],
        effect: WallsFlowParticleEffect
    ) {
        guard size.width > 10, size.height > 10, effect != .none else { return }

        let speed = hypot(velocity.dx, velocity.dy)
        let clampedVx = max(-380, min(380, velocity.dx))
        let clampedVy = max(-280, min(280, velocity.dy))

        switch effect {
        case .summerDrops:
            // Windshield-wiper interaction: clear condensation mist & wipe droplets
            let wipeRadius: CGFloat = 34 + min(24, speed * 0.04)
            let prevPoint = CGPoint(
                x: point.x - max(-44, min(44, velocity.dx * 0.025)),
                y: point.y - max(-44, min(44, velocity.dy * 0.025))
            )
            if mistWipes.count >= 48 {
                mistWipes.removeFirst(mistWipes.count - 47)
            }
            mistWipes.append(MistWipeStroke(from: prevPoint, to: point, radius: wipeRadius * 0.92, age: 0, maxAge: 14.0))

            var kept: [GlassDrop] = []
            kept.reserveCapacity(glassDrops.count)
            for var d in glassDrops {
                let dist = hypot(d.x - point.x, d.y - point.y)
                if dist < wipeRadius {
                    if !d.isMicroTrail && nextUnit() < 0.55 {
                        spawnBurst(
                            at: CGPoint(x: d.x, y: d.y),
                            vx: clampedVx * 0.35 + (nextUnit() - 0.5) * 90,
                            vy: clampedVy * 0.25 - 40 - nextUnit() * 60,
                            radius: max(1.1, d.radius * 0.45),
                            kind: .waterSplash
                        )
                    }
                    continue
                } else if dist < wipeRadius * 1.48 {
                    let push = 1.0 - dist / (wipeRadius * 1.48)
                    d.vx += clampedVx * 0.16 * push
                    d.vy = max(d.vy, 32 * push)
                }
                kept.append(d)
            }
            glassDrops = kept
            return

        case .springRain:
            let wakeRadius: CGFloat = 72 + min(28, speed * 0.045)
            for i in particles.indices {
                let dx = particles[i].x - point.x
                let dy = particles[i].y - point.y
                let distSq = dx * dx + dy * dy
                if distSq < wakeRadius * wakeRadius {
                    let dist = max(6, sqrt(distSq))
                    let falloff = 1.0 - dist / wakeRadius
                    let mult: CGFloat = particles[i].subKind == 1 ? 1.25 : 0.75
                    particles[i].impulseX += (clampedVx * 0.45 + (dx / dist) * 105) * falloff * mult
                    particles[i].impulseY += (clampedVy * 0.22 + (dy / dist) * 45 - (particles[i].subKind == 1 ? 35 : 0)) * falloff
                }
            }
            if speed > 85 && nextUnit() < 0.48 {
                spawnRipple(at: point, maxRadius: 16 + min(14, speed * 0.02))
                spawnBurst(
                    at: point,
                    vx: clampedVx * 0.28 + (nextUnit() - 0.5) * 80,
                    vy: -55 - nextUnit() * 65,
                    radius: 1.3,
                    kind: .waterSplash
                )
            }
            if speed > 130 && nextUnit() < 0.25 {
                spawnBurst(
                    at: point,
                    vx: clampedVx * 0.40 + (nextUnit() - 0.5) * 90,
                    vy: -60 - nextUnit() * 75,
                    radius: 4.5 + nextUnit() * 2.5,
                    colorVariant: Int(nextUnit() * 3) % 3,
                    kind: .sakuraBurst
                )
            }
            return

        case .autumnLeaves:
            let wakeRadius: CGFloat = 78 + min(28, speed * 0.05)
            for i in particles.indices {
                let dx = particles[i].x - point.x
                let dy = particles[i].y - point.y
                let distSq = dx * dx + dy * dy
                if distSq < wakeRadius * wakeRadius {
                    let dist = max(6, sqrt(distSq))
                    let falloff = (1.0 - dist / wakeRadius) * particles[i].depth
                    particles[i].impulseX = max(-300, min(300, particles[i].impulseX + (clampedVx * 0.48 + (dx / dist) * 68) * falloff))
                    particles[i].impulseY = max(-220, min(220, particles[i].impulseY + (clampedVy * 0.34 + (dy / dist) * 38 - 28) * falloff))
                    particles[i].angularVelocity += (clampedVx * 0.012) * falloff
                }
            }

            // Sweep individual settled leaves back into swirling wind currents!
            let brushRadius: CGFloat = 46 + min(24, speed * 0.045)
            var keptLeaves: [SettledLeaf] = []
            keptLeaves.reserveCapacity(settledLeaves.count)
            for leaf in settledLeaves {
                let dist = hypot(leaf.x - point.x, leaf.y - point.y)
                if dist <= brushRadius {
                    spawnBurst(
                        at: CGPoint(x: leaf.x, y: leaf.y - 2),
                        vx: clampedVx * 0.46 + (nextUnit() - 0.5) * 125,
                        vy: min(-40, clampedVy * 0.28 - 85 - nextUnit() * 115),
                        radius: leaf.radius,
                        colorVariant: leaf.colorVariant,
                        isGinkgo: leaf.isGinkgo,
                        kind: .sweptLeaf
                    )
                } else {
                    keptLeaves.append(leaf)
                }
            }
            settledLeaves = keptLeaves
            return

        case .winterSnow:
            let wakeRadius: CGFloat = 76 + min(28, speed * 0.05)
            for i in particles.indices {
                let dx = particles[i].x - point.x
                let dy = particles[i].y - point.y
                let distSq = dx * dx + dy * dy
                if distSq < wakeRadius * wakeRadius {
                    let dist = max(6, sqrt(distSq))
                    let falloff = (1.0 - dist / wakeRadius) * particles[i].depth
                    particles[i].impulseX = max(-280, min(280, particles[i].impulseX + (clampedVx * 0.46 + (dx / dist) * 66) * falloff))
                    particles[i].impulseY = max(-200, min(200, particles[i].impulseY + (clampedVy * 0.30 + (dy / dist) * 36 - 24) * falloff))
                }
            }

            let brushRadius: CGFloat = 42 + min(22, speed * 0.04)

            // Sweep bottom snowdrift
            if bottomDrift.count == bottomBins {
                let binWidth = size.width / CGFloat(bottomBins)
                let minBin = max(0, Int((point.x - brushRadius) / max(1, binWidth)))
                let maxBin = min(bottomBins - 1, Int((point.x + brushRadius) / max(1, binWidth)))
                if minBin <= maxBin {
                    for bin in minBin...maxBin {
                        let currentH = bottomDrift[bin]
                        guard currentH > 0.15 else { continue }
                        let binX = (CGFloat(bin) + 0.5) * binWidth
                        let surfaceY = size.height - currentH
                        let dist = hypot(binX - point.x, surfaceY - point.y)
                        guard dist <= brushRadius + currentH else { continue }
                        let factor = max(0, 1.0 - dist / (brushRadius + currentH))
                        let removed = min(currentH, max(1.2, currentH * (0.48 + factor * 0.48)))
                        bottomDrift[bin] = max(0, currentH - removed)

                        if removed > 0.35 && nextUnit() < 0.72 {
                            spawnSweptSnow(at: CGPoint(x: binX, y: surfaceY), velocity: CGVector(dx: clampedVx, dy: clampedVy))
                        }
                    }
                }
            }

            // Sweep surface caps along exact physical contours
            for surface in colliders {
                guard var cap = surfaceCaps[surface.id], cap.count == surfaceBins else { continue }
                let left = surface.rect.minX + surface.insetX
                let right = surface.rect.maxX - surface.insetX
                guard right > left else { continue }
                guard point.x >= left - brushRadius,
                      point.x <= right + brushRadius,
                      point.y >= surface.rect.minY - brushRadius - surface.maxCapHeight,
                      point.y <= surface.rect.maxY + brushRadius else {
                    continue
                }

                var modified = false
                for idx in 0..<surfaceBins {
                    let currentH = cap[idx]
                    guard currentH > 0.15 else { continue }
                    let u = CGFloat(idx) / CGFloat(max(1, surfaceBins - 1))
                    guard let baseY = surface.surfaceY(atNormalizedX: u) else { continue }
                    let capX = left + u * (right - left)
                    let capY = baseY - currentH * 0.55
                    let dist = hypot(capX - point.x, capY - point.y)
                    guard dist <= brushRadius else { continue }
                    let factor = max(0, 1.0 - dist / brushRadius)
                    let removed = min(currentH, max(1.0, currentH * (0.50 + factor * 0.48)))
                    cap[idx] = max(0, currentH - removed)
                    modified = true

                    if removed > 0.30 && nextUnit() < 0.74 {
                        spawnSweptSnow(at: CGPoint(x: capX, y: capY), velocity: CGVector(dx: clampedVx, dy: clampedVy))
                    }
                }
                if modified {
                    surfaceCaps[surface.id] = cap
                }
            }

        case .none:
            break
        }
    }

    private func spawnSweptSnow(at point: CGPoint, velocity: CGVector) {
        for _ in 0..<2 {
            let spreadX = (nextUnit() - 0.5) * 120
            let liftY = -55 - nextUnit() * 95
            spawnBurst(
                at: CGPoint(x: point.x + (nextUnit() - 0.5) * 6, y: point.y - nextUnit() * 3),
                vx: velocity.dx * 0.42 + spreadX,
                vy: min(-28, velocity.dy * 0.24 + liftY),
                radius: 1.3 + nextUnit() * 2.2,
                kind: .snowPuff
            )
        }
    }

    private func spawnBurst(
        at point: CGPoint,
        vx: CGFloat,
        vy: CGFloat,
        radius: CGFloat,
        colorVariant: Int = 0,
        isGinkgo: Bool = false,
        kind: BurstParticle.Kind
    ) {
        guard bursts.count < 160 else { return }
        let maxLife: CGFloat
        switch kind {
        case .sweptLeaf, .sakuraBurst: maxLife = 0.85 + nextUnit() * 0.55
        case .snowAvalanche: maxLife = 1.60
        case .snowPuff: maxLife = 0.38 + nextUnit() * 0.34
        case .waterSplash: maxLife = 0.30 + nextUnit() * 0.24
        }
        bursts.append(
            BurstParticle(
                x: point.x,
                y: point.y,
                vx: vx,
                vy: vy,
                radius: radius,
                rotation: nextUnit() * .pi * 2,
                angularVelocity: (nextUnit() - 0.5) * 6.5,
                colorVariant: colorVariant,
                isGinkgo: isGinkgo,
                life: 0,
                maxLife: maxLife,
                kind: kind
            )
        )
    }

    private func spawnRipple(at point: CGPoint, maxRadius: CGFloat) {
        guard ripples.count < 48 else { return }
        ripples.append(
            Ripple(x: point.x, y: point.y, radius: 1.5, maxRadius: maxRadius, life: 0, maxLife: 0.48 + nextUnit() * 0.28)
        )
    }

    private func spawnEdgeDrip(at point: CGPoint, vx: CGFloat) {
        guard edgeDrips.count < 28 else { return }
        edgeDrips.append(
            EdgeDrip(x: point.x, y: point.y, vx: vx, vy: 12 + nextUnit() * 18, radius: 1.1 + nextUnit() * 1.1, life: 0, maxLife: 0.75 + nextUnit() * 0.45)
        )
    }

    // MARK: - Simulation Step

    func step(
        now: TimeInterval,
        size: CGSize,
        effect: WallsFlowParticleEffect,
        intensity: Double,
        colliders: [WallsFlowColliderSurface],
        resetToken: Int,
        pendingBrushes: [WallsFlowPhysicsController.BrushEvent] = [],
        sidebarObstacle: CGRect? = nil
    ) {
        guard size.width > 10, size.height > 10, effect != .none else { return }

        let sizeChanged = abs(size.width - lastSize.width) > 24 || abs(size.height - lastSize.height) > 24
        if effect != lastEffect || sizeChanged || resetToken != lastResetToken || bottomDrift.count != bottomBins {
            lastResetToken = resetToken
            lastTime = now
            lastSidebarRect = sidebarObstacle
            reset(for: effect, size: size, intensity: intensity)
        }

        // Apply real-time sidebar snowplow sweep if sidebar is visible/moving
        if sidebarObstacle != nil || lastSidebarRect != nil {
            applySidebarPlow(
                previousRect: lastSidebarRect,
                currentRect: sidebarObstacle,
                size: size,
                effect: effect
            )
            lastSidebarRect = sidebarObstacle
        }

        // Build effective collider list (including open sidebar's top edge)
        var activeColliders = colliders
        if let sidebarRect = sidebarObstacle, sidebarRect.width > 30, sidebarRect.height > 60 {
            activeColliders.append(
                WallsFlowColliderSurface(
                    id: "wallsflow-right-drawer",
                    rect: sidebarRect,
                    shape: .roundedRect(cornerRadius: BrowserRadius.floating),
                    maxCapHeight: 6.5,
                    insetX: 8,
                    blocksFallingParticles: true
                )
            )
        }

        // Sync surface cap arrays starting from 0
        var activeIds = Set<String>()
        for surface in activeColliders {
            activeIds.insert(surface.id)
            if surfaceCaps[surface.id] == nil {
                surfaceCaps[surface.id] = Array(repeating: 0, count: surfaceBins)
            }
        }
        for key in surfaceCaps.keys where !activeIds.contains(key) {
            surfaceCaps.removeValue(forKey: key)
        }

        // Keep settled leaves attached to live surfaces
        if effect == .autumnLeaves && !settledLeaves.isEmpty {
            let colliderById = Dictionary(uniqueKeysWithValues: activeColliders.map { ($0.id, $0) })
            settledLeaves = settledLeaves.compactMap { leaf in
                guard let sid = leaf.surfaceId else { return leaf }
                guard let surface = colliderById[sid],
                      let baseY = surface.surfaceY(atNormalizedX: leaf.normalizedU) else {
                    return nil
                }
                var updated = leaf
                let left = surface.rect.minX + surface.insetX
                let right = surface.rect.maxX - surface.insetX
                updated.x = left + leaf.normalizedU * max(1, right - left)
                updated.y = baseY - 1.5
                return updated
            }
        }

        for event in pendingBrushes {
            brush(at: event.point, velocity: event.velocity, size: size, colliders: activeColliders, effect: effect)
        }

        let dt: CGFloat
        if let prev = lastTime {
            dt = CGFloat(max(0.004, min(0.055, now - prev)))
        } else {
            dt = 1.0 / 30.0
        }
        lastTime = now

        if effect == .summerDrops {
            stepSummerDrops(dt: dt, size: size, intensity: intensity)
            advanceBurstsAndRipples(dt: dt, size: size, colliders: activeColliders, effect: effect, sidebarObstacle: sidebarObstacle)
            return
        }

        // Sync particle count
        let desired = particleCount(for: effect, intensity: intensity)
        if particles.count < desired {
            for idx in particles.count..<desired {
                particles.append(spawnParticle(effect: effect, size: size, anywhereY: true, indexHint: idx))
            }
        } else if particles.count > desired {
            particles.removeLast(particles.count - desired)
        }

        let globalWind: CGFloat
        switch effect {
        case .autumnLeaves:
            globalWind = CGFloat(sin(now * 0.52) * 28.0 + cos(now * 1.28) * 16.0 + 14.0)
        case .springRain:
            globalWind = CGFloat(sin(now * 0.60) * 18.0 + cos(now * 1.40) * 9.0 + 10.0)
        default:
            globalWind = CGFloat(sin(now * 0.38) * 15.0 + cos(now * 1.05) * 7.0)
        }

        let binWidth = size.width / CGFloat(bottomBins)
        let maxBottomHeight: CGFloat = 24.0
        let impulseDecay = pow(0.09, Double(dt))

        for i in particles.indices {
            var p = particles[i]
            let prevY = p.y
            p.impulseX *= CGFloat(impulseDecay)
            p.impulseY *= CGFloat(impulseDecay)

            // Spatially coherent turbulent micro-eddy (nearby particles swirl together!)
            let eddyX = sin(p.y * 0.011 + CGFloat(now) * 0.95 + p.x * 0.004) * 11.0
            let eddyY = cos(p.x * 0.009 - CGFloat(now) * 0.80) * 5.0

            switch effect {
            case .winterSnow:
                let sway = sin(CGFloat(now) * (1.05 + p.depth * 0.65) + p.phase) * (9.0 + p.depth * 9.0)
                p.x += (p.vx + (globalWind + eddyX) * p.depth + sway + p.impulseX) * dt
                p.y += max(7, p.vy + eddyY * p.depth + p.impulseY) * dt
                p.rotation += p.angularVelocity * dt

            case .autumnLeaves:
                let flutter = sin(CGFloat(now) * 2.3 + p.phase) * 34.0
                let lift = cos(CGFloat(now) * 1.9 + p.phase) * 13.0
                p.x += (p.vx + (globalWind + eddyX * 1.2) * p.depth + flutter + p.impulseX) * dt
                p.y += max(8, p.vy + lift + eddyY + p.impulseY) * dt
                p.rotation += (p.angularVelocity + p.impulseX * 0.015) * dt
                p.tilt += (2.0 + p.depth * 0.9) * dt

            case .springRain:
                if p.subKind == 1 {
                    // Drifting sakura petal with soft figure-8 aerodynamic glide
                    let glide = sin(CGFloat(now) * 2.1 + p.phase) * 28.0
                    let lift = cos(CGFloat(now) * 1.8 + p.phase) * 9.0
                    p.x += (p.vx + (globalWind + eddyX) * p.depth + glide + p.impulseX) * dt
                    p.y += max(9, p.vy + lift + p.impulseY) * dt
                    p.rotation += (p.angularVelocity + p.impulseX * 0.014) * dt
                    p.tilt += (2.2 + p.depth * 0.7) * dt
                } else {
                    p.x += (p.vx + p.impulseX) * dt
                    p.y += (p.vy + p.impulseY) * dt
                }

            case .none, .summerDrops:
                continue
            }

            if p.x < -32 { p.x = size.width + 24 }
            if p.x > size.width + 32 { p.x = -24 }

            // Interactive depth threshold: distant background flakes (<0.30) fall behind UI
            let interactsWithUI = effect != .winterSnow || p.depth >= 0.30

            // 1. Check collision against TRUE geometry-aware collider contours
            var collided = false
            if interactsWithUI {
                for surface in activeColliders {
                    let left = surface.rect.minX + surface.insetX
                    let right = surface.rect.maxX - surface.insetX
                    guard right > left, p.x >= left, p.x <= right else { continue }
                    let u = (p.x - left) / (right - left)
                    guard let exactSurfaceY = surface.surfaceY(atNormalizedX: u) else { continue }

                    let capIndex = max(0, min(surfaceBins - 1, Int(u * CGFloat(surfaceBins - 1))))
                    let capHeight = effect == .winterSnow ? (surfaceCaps[surface.id]?[capIndex] ?? 0) : 0
                    let hitY = exactSurfaceY - capHeight * 0.85

                    if prevY <= exactSurfaceY + 6, p.y >= hitY, p.y <= exactSurfaceY + 18 {
                        if effect == .springRain {
                            if p.subKind == 0 {
                                // Raindrop splashes & occasionally spawns a glistening edge drip
                                spawnRipple(at: CGPoint(x: p.x, y: exactSurfaceY), maxRadius: 12)
                                spawnBurst(
                                    at: CGPoint(x: p.x, y: exactSurfaceY),
                                    vx: (nextUnit() - 0.5) * 78,
                                    vy: -48 - nextUnit() * 68,
                                    radius: 1.15,
                                    kind: .waterSplash
                                )
                                let slope = surface.surfaceSlope(atNormalizedX: u)
                                if abs(slope) > 0.12 && nextUnit() < 0.25 {
                                    spawnEdgeDrip(at: CGPoint(x: p.x, y: exactSurfaceY), vx: (slope >= 0 ? 1 : -1) * 18)
                                }
                                collided = true
                                break
                            } else if nextUnit() < 0.22 {
                                // Sakura petal gently brushes off curved surface with upward curl
                                p.impulseY = -36 - nextUnit() * 24
                                p.impulseX += (surface.surfaceSlope(atNormalizedX: u) >= 0 ? 1 : -1) * 38
                            }
                        } else if effect == .winterSnow {
                            // Physical obstacle blocking: snow NEVER ghosts through solid UI!
                            let slope = surface.surfaceSlope(atNormalizedX: u)
                            if abs(slope) > snowTanRepose * 1.12 {
                                // Too steep (circle sides / sharp rounded corner): slide off!
                                let slideDir: CGFloat = slope >= 0 ? 1 : -1
                                p.x += slideDir * 3.5
                                p.y = hitY + 1.5
                                p.impulseX += slideDir * (38 + nextUnit() * 26)
                                p.vy = max(p.vy, 38)
                                break
                            }

                            if var cap = surfaceCaps[surface.id] {
                                let deposit = 0.26 + p.radius * 0.18
                                if cap[capIndex] + deposit > surface.maxCapHeight {
                                    // Surface saturated: shed an avalanche clump off the edge!
                                    let spillDir: CGFloat = u < 0.5 ? -1 : 1
                                    spawnBurst(
                                        at: CGPoint(x: p.x, y: hitY),
                                        vx: spillDir * (14 + nextUnit() * 26),
                                        vy: 14 + nextUnit() * 20,
                                        radius: 1.6 + nextUnit() * 1.4,
                                        kind: .snowAvalanche
                                    )
                                } else {
                                    cap[capIndex] = min(surface.maxCapHeight, cap[capIndex] + deposit)
                                    if capIndex > 0, surface.surfaceY(atNormalizedX: CGFloat(capIndex - 1) / CGFloat(surfaceBins - 1)) != nil {
                                        cap[capIndex - 1] = min(surface.maxCapHeight, cap[capIndex - 1] + deposit * 0.50)
                                    }
                                    if capIndex + 1 < surfaceBins, surface.surfaceY(atNormalizedX: CGFloat(capIndex + 1) / CGFloat(surfaceBins - 1)) != nil {
                                        cap[capIndex + 1] = min(surface.maxCapHeight, cap[capIndex + 1] + deposit * 0.50)
                                    }
                                    surfaceCaps[surface.id] = cap
                                }
                            }
                            if surface.blocksFallingParticles {
                                collided = true
                                break
                            }
                        } else if effect == .autumnLeaves {
                            // Settle as an authentic individual leaf resting along the contour!
                            let slope = surface.surfaceSlope(atNormalizedX: u)
                            if abs(slope) < 0.65 && nextUnit() < (0.38 * p.depth + 0.14) {
                                addSettledLeaf(
                                    SettledLeaf(
                                        x: p.x,
                                        y: exactSurfaceY - 1.5,
                                        surfaceId: surface.id,
                                        normalizedU: u,
                                        radius: p.radius * 0.88,
                                        rotation: atan(slope) + (nextUnit() - 0.5) * 0.35,
                                        tilt: 0.95 + nextUnit() * 0.35,
                                        colorVariant: p.colorVariant,
                                        isGinkgo: p.subKind == 1,
                                        opacity: 0.92
                                    )
                                )
                                collided = true
                                break
                            }
                        }
                    }
                }
            }

            if collided {
                particles[i] = spawnParticle(effect: effect, size: size, anywhereY: false)
                continue
            }

            // 2. Check collision with bottom floor / accumulation
            let inSidebarFloorZone = sidebarObstacle.map { p.x >= $0.minX && p.x <= $0.maxX } ?? false
            let bin = max(0, min(bottomBins - 1, Int(p.x / max(1, binWidth))))
            let floorY = size.height - (inSidebarFloorZone ? 0 : bottomDrift[bin])

            if p.y >= floorY {
                if effect == .winterSnow && !inSidebarFloorZone {
                    let deposit: CGFloat = 0.28 + p.radius * 0.22
                    depositBottomSnow(bin: bin, amount: deposit, maxCap: maxBottomHeight)
                } else if effect == .autumnLeaves && !inSidebarFloorZone {
                    addSettledLeaf(
                        SettledLeaf(
                            x: p.x,
                            y: size.height - 2.5 - nextUnit() * 9.0,
                            surfaceId: nil,
                            normalizedU: 0,
                            radius: p.radius * 0.92,
                            rotation: (nextUnit() - 0.5) * 1.1,
                            tilt: 0.90 + nextUnit() * 0.40,
                            colorVariant: p.colorVariant,
                            isGinkgo: p.subKind == 1,
                            opacity: 0.94
                        )
                    )
                } else if effect == .springRain && p.subKind == 0 {
                    spawnRipple(at: CGPoint(x: p.x, y: size.height - 3), maxRadius: 16)
                    spawnBurst(
                        at: CGPoint(x: p.x, y: size.height - 2),
                        vx: (nextUnit() - 0.5) * 90,
                        vy: -62 - nextUnit() * 68,
                        radius: 1.25,
                        kind: .waterSplash
                    )
                }
                particles[i] = spawnParticle(effect: effect, size: size, anywhereY: false)
            } else {
                particles[i] = p
            }
        }

        // 3. Multi-pass world-space Angle-of-Repose relaxation for winter snow
        if effect == .winterSnow {
            let maxBottomSlope = binWidth * snowTanRepose
            let sidebarRange: ClosedRange<Int>? = sidebarObstacle.map { rect in
                let lo = max(0, min(bottomBins - 1, Int(floor(rect.minX / max(1, binWidth)))))
                let hi = max(lo, min(bottomBins - 1, Int(ceil(rect.maxX / max(1, binWidth)))))
                return lo...hi
            }
            for _ in 0..<2 {
                relaxBottomHeightfield(
                    &bottomDrift,
                    maxSlope: maxBottomSlope,
                    cap: 38.0,
                    blockedBins: sidebarRange
                )
            }
            for surface in activeColliders {
                if var cap = surfaceCaps[surface.id] {
                    let span = max(4, (surface.rect.maxX - surface.insetX) - (surface.rect.minX + surface.insetX))
                    let surfaceBinWidth = span / CGFloat(max(1, surfaceBins - 1))
                    relaxWorldSpaceSurfaceCap(
                        &cap,
                        surface: surface,
                        binWidthPx: surfaceBinWidth,
                        tanRepose: snowTanRepose
                    )
                    surfaceCaps[surface.id] = cap
                }
            }
        }

        // 4. Advance spring edge drips
        if !edgeDrips.isEmpty {
            var remainingDrips: [EdgeDrip] = []
            remainingDrips.reserveCapacity(edgeDrips.count)
            for var d in edgeDrips {
                d.life += dt
                if d.life < d.maxLife && d.y < size.height + 6 {
                    d.vy = min(240, d.vy + 260 * dt)
                    d.vx *= 0.94
                    d.x += d.vx * dt
                    d.y += d.vy * dt
                    remainingDrips.append(d)
                }
            }
            edgeDrips = remainingDrips
        }

        advanceBurstsAndRipples(
            dt: dt,
            size: size,
            colliders: activeColliders,
            effect: effect,
            sidebarObstacle: sidebarObstacle
        )
    }

    private func depositBottomSnow(bin: Int, amount: CGFloat, maxCap: CGFloat) {
        guard bottomDrift.count == bottomBins else { return }
        bottomDrift[bin] = min(maxCap, bottomDrift[bin] + amount)
        if bin > 0 { bottomDrift[bin - 1] = min(maxCap, bottomDrift[bin - 1] + amount * 0.62) }
        if bin + 1 < bottomBins { bottomDrift[bin + 1] = min(maxCap, bottomDrift[bin + 1] + amount * 0.62) }
        if bin > 1 { bottomDrift[bin - 2] = min(maxCap, bottomDrift[bin - 2] + amount * 0.24) }
        if bin + 2 < bottomBins { bottomDrift[bin + 2] = min(maxCap, bottomDrift[bin + 2] + amount * 0.24) }
    }

    private func addSettledLeaf(_ leaf: SettledLeaf) {
        if settledLeaves.count >= 145 {
            settledLeaves.removeFirst(settledLeaves.count - 144)
        }
        settledLeaves.append(leaf)
    }

    private func stepSummerDrops(dt: CGFloat, size: CGSize, intensity: Double) {
        // Age condensation mist wiper trails (re-condense smoothly over 14s)
        if !mistWipes.isEmpty {
            mistWipes = mistWipes.compactMap { stroke in
                var s = stroke
                s.age += dt
                return s.age < s.maxAge ? s : nil
            }
        }

        let targetMain = dropCount(intensity: intensity)
        let mainCount = glassDrops.reduce(0) { $0 + ($1.isMicroTrail ? 0 : 1) }
        if mainCount < targetMain && nextUnit() < 0.48 {
            glassDrops.append(spawnGlassDrop(size: size, randomY: nextUnit() < 0.85))
        }

        var nextDrops: [GlassDrop] = []
        nextDrops.reserveCapacity(glassDrops.count + 12)
        var spawnedTrails: [GlassDrop] = []

        for var d in glassDrops {
            if d.isMicroTrail {
                d.alpha -= Double(dt) * 0.11
                if d.alpha > 0.04 {
                    nextDrops.append(d)
                }
                continue
            }

            // Condensation growth until weight overcomes glass surface tension
            d.radius += dt * (0.11 + CGFloat(intensity) * 0.18)
            let slipThreshold: CGFloat = 4.2
            if d.radius > slipThreshold {
                let excess = d.radius - slipThreshold
                let accel = 22 + excess * 52
                d.vy = min(240, d.vy + accel * dt)
                d.wobblePhase += dt * 4.5
                // Organic capillary wobble as the drop glides over microscopic glass imperfections
                d.vx += (sin(d.wobblePhase) * 16 + (nextUnit() - 0.5) * 34) * dt
                d.vx *= 0.90
                let prevPt = CGPoint(x: d.x, y: d.y)
                d.x += d.vx * dt
                d.y += d.vy * dt
                d.trailTimer += dt

                // Clear a delicate narrow streak in the condensation mist behind sliding drops
                if d.trailTimer > 0.065 {
                    if mistWipes.count < 64 {
                        mistWipes.append(MistWipeStroke(from: prevPt, to: CGPoint(x: d.x, y: d.y), radius: d.radius * 1.15, age: 0, maxAge: 10.0))
                    }
                    if spawnedTrails.count < 18 && glassDrops.count < 180 {
                        d.trailTimer = 0
                        let shedRadius = max(0.85, min(1.9, d.radius * 0.27))
                        d.radius = max(3.65, d.radius - 0.05)
                        spawnedTrails.append(
                            GlassDrop(
                                x: d.x + (nextUnit() - 0.5) * 1.6,
                                y: d.y - d.radius * 0.9,
                                radius: shedRadius,
                                vy: 0,
                                vx: 0,
                                trailTimer: 0,
                                isMicroTrail: true,
                                alpha: 0.48,
                                wobblePhase: 0
                            )
                        )
                    } else {
                        d.trailTimer = 0
                    }
                }
            } else if abs(d.vx) > 0.5 || d.vy > 0.5 {
                d.x += d.vx * dt
                d.y += d.vy * dt
                d.vx *= 0.88
                d.vy *= 0.88
            }

            if d.y < size.height + d.radius * 2 && d.x > -24 && d.x < size.width + 24 {
                nextDrops.append(d)
            }
        }

        // Physical coalescence: sliding larger drops absorb smaller drops in their path
        var mergedMask = Array(repeating: false, count: nextDrops.count)
        for i in nextDrops.indices where !mergedMask[i] && !nextDrops[i].isMicroTrail && nextDrops[i].vy > 10 {
            for j in nextDrops.indices where i != j && !mergedMask[j] {
                let dx = nextDrops[i].x - nextDrops[j].x
                let dy = nextDrops[i].y - nextDrops[j].y
                let minDist = nextDrops[i].radius + nextDrops[j].radius * 0.88
                if dx * dx + dy * dy < minDist * minDist {
                    let area = nextDrops[i].radius * nextDrops[i].radius + nextDrops[j].radius * nextDrops[j].radius
                    nextDrops[i].radius = min(8.8, sqrt(area))
                    nextDrops[i].vy = min(260, nextDrops[i].vy + 16)
                    mergedMask[j] = true
                }
            }
        }

        glassDrops = nextDrops.enumerated().compactMap { mergedMask[$0.offset] ? nil : $0.element } + spawnedTrails
    }

    private func advanceBurstsAndRipples(
        dt: CGFloat,
        size: CGSize,
        colliders: [WallsFlowColliderSurface],
        effect: WallsFlowParticleEffect,
        sidebarObstacle: CGRect?
    ) {
        if !bursts.isEmpty {
            let binWidth = size.width / CGFloat(bottomBins)
            var remaining: [BurstParticle] = []
            remaining.reserveCapacity(bursts.count)
            for var b in bursts {
                b.life += dt
                guard b.life < b.maxLife else { continue }
                let drag: CGFloat
                let gravity: CGFloat
                switch b.kind {
                case .sweptLeaf, .sakuraBurst:
                    drag = 0.96
                    gravity = 135
                case .snowAvalanche:
                    drag = 0.985
                    gravity = 290
                case .snowPuff:
                    drag = 0.935
                    gravity = 230
                case .waterSplash:
                    drag = 0.98
                    gravity = 420
                }
                b.vx *= drag
                b.x += b.vx * dt
                b.y += b.vy * dt
                b.vy += gravity * dt
                b.rotation += b.angularVelocity * dt

                // Avalanche snow clumps physically deposit when hitting the floor!
                if b.kind == .snowAvalanche && effect == .winterSnow && b.y >= size.height - 2 {
                    let blocked = sidebarObstacle.map { b.x >= $0.minX && b.x <= $0.maxX } ?? false
                    if !blocked {
                        let bin = max(0, min(bottomBins - 1, Int(b.x / max(1, binWidth))))
                        depositBottomSnow(bin: bin, amount: 0.45 + b.radius * 0.25, maxCap: 28.0)
                    }
                    continue
                }
                remaining.append(b)
            }
            bursts = remaining
        }

        if !ripples.isEmpty {
            var remainingRipples: [Ripple] = []
            remainingRipples.reserveCapacity(ripples.count)
            for var r in ripples {
                r.life += dt
                if r.life < r.maxLife {
                    let progress = r.life / r.maxLife
                    r.radius = 1.5 + (r.maxRadius - 1.5) * progress
                    remainingRipples.append(r)
                }
            }
            ripples = remainingRipples
        }
    }

    private func relaxBottomHeightfield(
        _ field: inout [CGFloat],
        maxSlope: CGFloat,
        cap: CGFloat,
        blockedBins: ClosedRange<Int>?
    ) {
        guard field.count >= 3 else { return }
        for idx in 0..<(field.count - 1) {
            let blocked0 = blockedBins?.contains(idx) ?? false
            let blocked1 = blockedBins?.contains(idx + 1) ?? false
            if blocked0 { field[idx] = 0; continue }
            if blocked1 { field[idx + 1] = 0; continue }
            let diff = field[idx] - field[idx + 1]
            if abs(diff) > maxSlope {
                let transfer = (abs(diff) - maxSlope) * 0.42
                if diff > 0 {
                    field[idx] -= transfer
                    field[idx + 1] = min(cap, field[idx + 1] + transfer)
                } else {
                    field[idx + 1] -= transfer
                    field[idx] = min(cap, field[idx] + transfer)
                }
            }
        }
    }

    /// World-space granular relaxation: compares true world-space snow crest
    /// elevation `(-baseY + cap[i])` across adjacent columns so snow slides
    /// downhill along curved domes/rounded corners and tapers to zero at steep
    /// drop-offs.
    private func relaxWorldSpaceSurfaceCap(
        _ field: inout [CGFloat],
        surface: WallsFlowColliderSurface,
        binWidthPx: CGFloat,
        tanRepose: CGFloat
    ) {
        guard field.count >= 3 else { return }
        let denom = CGFloat(max(1, field.count - 1))
        let maxWorldDelta = max(0.35, binWidthPx * tanRepose)

        for idx in 0..<(field.count - 1) {
            let u0 = CGFloat(idx) / denom
            let u1 = CGFloat(idx + 1) / denom
            guard let y0 = surface.surfaceY(atNormalizedX: u0) else {
                field[idx] = 0
                continue
            }
            guard let y1 = surface.surfaceY(atNormalizedX: u1) else {
                // Next bin is an open drop-off: taper edge snow cleanly
                field[idx] *= 0.72
                field[idx + 1] = 0
                continue
            }

            // World-space elevation (higher = larger value)
            let elev0 = -y0 + field[idx]
            let elev1 = -y1 + field[idx + 1]
            let diff = elev0 - elev1

            if diff > maxWorldDelta && field[idx] > 0.05 {
                let transfer = min(field[idx] * 0.55, (diff - maxWorldDelta) * 0.42)
                field[idx] -= transfer
                field[idx + 1] = min(surface.maxCapHeight, field[idx + 1] + transfer * 0.92)
            } else if -diff > maxWorldDelta && field[idx + 1] > 0.05 {
                let transfer = min(field[idx + 1] * 0.55, (-diff - maxWorldDelta) * 0.42)
                field[idx + 1] -= transfer
                field[idx] = min(surface.maxCapHeight, field[idx] + transfer * 0.92)
            }
        }

        // Feather outermost edges naturally to avoid square vertical cliff cutoffs
        field[0] *= 0.55
        field[field.count - 1] *= 0.55
    }
}

// MARK: - SwiftUI Cinematic Four-Season Physics Overlay

struct WallsFlowPhysicsOverlay: View {
    let effect: WallsFlowParticleEffect
    let intensity: Double
    let isPaused: Bool
    let isLightTheme: Bool
    let colliders: [WallsFlowColliderSurface]
    let resetToken: Int
    let controller: WallsFlowPhysicsController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var simulation = WallsFlowPhysicsSimulation()

    private static let isRunningUnitTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private var effectivePaused: Bool {
        isPaused || reduceMotion || scenePhase != .active || Self.isRunningUnitTests
    }

    var body: some View {
        if effect != .none {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: effectivePaused)) { context in
                let now = context.date.timeIntervalSinceReferenceDate
                Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
                    let sidebarRect = controller.latestSidebarObstacle()
                    if !effectivePaused {
                        let brushes = controller.drainBrushes()
                        simulation.step(
                            now: now,
                            size: size,
                            effect: effect,
                            intensity: intensity,
                            colliders: colliders,
                            resetToken: resetToken,
                            pendingBrushes: brushes,
                            sidebarObstacle: sidebarRect
                        )
                    }

                    // 1. Summer subtle condensation mist + wiped clear streaks + optical drops
                    if effect == .summerDrops {
                        drawSummerCondensationAndDrops(ctx: &ctx, size: size)
                    }

                    // 2. Winter fluffy multi-layer snow accumulation (contours + bottom drift)
                    if effect == .winterSnow {
                        var renderColliders = colliders
                        if let sidebarRect, sidebarRect.width > 30, sidebarRect.height > 60 {
                            renderColliders.append(
                                WallsFlowColliderSurface(
                                    id: "wallsflow-right-drawer",
                                    rect: sidebarRect,
                                    shape: .roundedRect(cornerRadius: BrowserRadius.floating),
                                    maxCapHeight: 6.5,
                                    insetX: 8
                                )
                            )
                        }
                        for surface in renderColliders {
                            if let cap = simulation.surfaceCaps[surface.id] {
                                drawFluffySnowCap(ctx: &ctx, surface: surface, cap: cap, now: now)
                            }
                        }
                        drawFluffyBottomSnowDrift(ctx: &ctx, size: size, drift: simulation.bottomDrift, now: now)
                    }

                    // 3. Autumn authentic individual settled fallen leaves (zero orange snow paste!)
                    if effect == .autumnLeaves {
                        for leaf in simulation.settledLeaves {
                            drawAutumnLeaf(
                                ctx: &ctx,
                                x: leaf.x,
                                y: leaf.y,
                                radius: leaf.radius,
                                rotation: leaf.rotation,
                                tilt: leaf.tilt,
                                variant: leaf.colorVariant,
                                isGinkgo: leaf.isGinkgo,
                                opacity: leaf.opacity,
                                castShadow: true
                            )
                        }
                    }

                    // 4. Spring soft mist veil, contact ripples & edge water drips
                    if effect == .springRain {
                        drawSpringAtmosphereAndRipples(ctx: &ctx, size: size)
                    }

                    // 5. Falling / drifting seasonal particles
                    for p in simulation.particles {
                        switch effect {
                        case .winterSnow:
                            drawSnowflake(ctx: &ctx, particle: p)
                        case .autumnLeaves:
                            drawAutumnLeaf(
                                ctx: &ctx,
                                x: p.x,
                                y: p.y,
                                radius: p.radius,
                                rotation: p.rotation,
                                tilt: p.tilt,
                                variant: p.colorVariant,
                                isGinkgo: p.subKind == 1,
                                opacity: p.opacity,
                                castShadow: false
                            )
                        case .springRain:
                            if p.subKind == 1 {
                                drawSakuraPetal(
                                    ctx: &ctx,
                                    x: p.x,
                                    y: p.y,
                                    radius: p.radius,
                                    rotation: p.rotation,
                                    tilt: p.tilt,
                                    variant: p.colorVariant,
                                    opacity: p.opacity
                                )
                            } else {
                                drawSpringRainStreak(ctx: &ctx, particle: p)
                            }
                        case .summerDrops, .none:
                            break
                        }
                    }

                    // 6. Ballistic bursts (snow puffs, avalanches, water splashes, swept leaves, sakura)
                    for b in simulation.bursts {
                        let fade = Double(max(0, 1.0 - b.life / b.maxLife))
                        switch b.kind {
                        case .snowPuff, .snowAvalanche:
                            let r = b.radius * (b.kind == .snowAvalanche ? 1.0 : (0.65 + 0.35 * CGFloat(fade)))
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: b.x - r * 1.4, y: b.y - r * 1.4, width: r * 2.8, height: r * 2.8)),
                                with: .color(Color.white.opacity(fade * 0.25))
                            )
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: r * 2, height: r * 2)),
                                with: .color(Color.white.opacity(fade * 0.90))
                            )
                        case .waterSplash:
                            let splashColor = isLightTheme
                                ? Color(red: 0.26, green: 0.50, blue: 0.72).opacity(fade * 0.65)
                                : Color.white.opacity(fade * 0.72)
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: b.x - b.radius, y: b.y - b.radius, width: b.radius * 2, height: b.radius * 2)),
                                with: .color(splashColor)
                            )
                        case .sweptLeaf:
                            drawAutumnLeaf(
                                ctx: &ctx,
                                x: b.x,
                                y: b.y,
                                radius: b.radius,
                                rotation: b.rotation,
                                tilt: b.rotation * 1.35,
                                variant: b.colorVariant,
                                isGinkgo: b.isGinkgo,
                                opacity: fade * 0.92,
                                castShadow: false
                            )
                        case .sakuraBurst:
                            drawSakuraPetal(
                                ctx: &ctx,
                                x: b.x,
                                y: b.y,
                                radius: b.radius,
                                rotation: b.rotation,
                                tilt: b.rotation * 1.2,
                                variant: b.colorVariant,
                                opacity: fade * 0.92
                            )
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - Winter Snow Renderers

    private func drawSnowflake(ctx: inout GraphicsContext, particle p: WallsFlowPhysicsSimulation.Particle) {
        let tint = isLightTheme ? Color(red: 0.95, green: 0.98, blue: 1.0) : Color.white
        if p.subKind == 1 && p.radius >= 2.2 {
            // Delicate 6-point crystalline snowflake for larger foreground/midground flakes
            let halo = p.radius * 1.65
            ctx.fill(
                Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo, width: halo * 2, height: halo * 2)),
                with: .color(tint.opacity(p.opacity * 0.16))
            )
            var crystal = Path()
            for branch in 0..<3 {
                let angle = p.rotation + CGFloat(branch) * (.pi / 3.0)
                let dx = cos(angle) * p.radius
                let dy = sin(angle) * p.radius
                crystal.move(to: CGPoint(x: p.x - dx, y: p.y - dy))
                crystal.addLine(to: CGPoint(x: p.x + dx, y: p.y + dy))
            }
            ctx.stroke(crystal, with: .color(tint.opacity(p.opacity * 0.92)), lineWidth: max(0.7, p.radius * 0.24))
            let core = p.radius * 0.42
            ctx.fill(
                Path(ellipseIn: CGRect(x: p.x - core, y: p.y - core, width: core * 2, height: core * 2)),
                with: .color(tint.opacity(p.opacity))
            )
        } else {
            // Soft bokeh powder flake
            if p.depth > 0.72 {
                let halo = p.radius * 2.0
                ctx.fill(
                    Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo, width: halo * 2, height: halo * 2)),
                    with: .radialGradient(
                        Gradient(colors: [tint.opacity(p.opacity * 0.55), tint.opacity(0)]),
                        center: CGPoint(x: p.x, y: p.y),
                        startRadius: 0,
                        endRadius: halo
                    )
                )
            }
            ctx.fill(
                Path(ellipseIn: CGRect(x: p.x - p.radius, y: p.y - p.radius, width: p.radius * 2, height: p.radius * 2)),
                with: .color(tint.opacity(p.opacity * 0.92))
            )
        }
    }

    private func snowMicroJitter(_ idx: Int, seed: Int) -> CGFloat {
        let s = sin(Double(idx * 37 + seed * 17) * 0.87) * cos(Double(idx * 13 + seed * 5) * 0.53)
        return CGFloat(s) * 0.65
    }

    private func drawFluffyBottomSnowDrift(ctx: inout GraphicsContext, size: CGSize, drift: [CGFloat], now: TimeInterval) {
        guard drift.count >= 2, (drift.max() ?? 0) > 0.2 else { return }
        let stepX = size.width / CGFloat(drift.count - 1)

        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height + 3))
        path.addLine(to: CGPoint(x: 0, y: size.height - drift[0]))
        for idx in 1..<drift.count {
            let hPrev = drift[idx - 1]
            let hCurr = drift[idx]
            let jPrev: CGFloat = hPrev > 1.2 ? snowMicroJitter(idx - 1, seed: 3) : 0
            let jCurr: CGFloat = hCurr > 1.2 ? snowMicroJitter(idx, seed: 3) : 0
            let prev = CGPoint(x: CGFloat(idx - 1) * stepX, y: size.height - max(0, hPrev + jPrev))
            let curr = CGPoint(x: CGFloat(idx) * stepX, y: size.height - max(0, hCurr + jCurr))
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height - (drift.last ?? 0)))
        path.addLine(to: CGPoint(x: size.width, y: size.height + 3))
        path.closeSubpath()

        // 1. Soft atmospheric powder halo via dual feathered strokes (zero offscreen GPU blur pass)
        ctx.stroke(
            path,
            with: .color(Color.white.opacity(isLightTheme ? 0.24 : 0.20)),
            style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
        )
        ctx.stroke(
            path,
            with: .color(Color.white.opacity(isLightTheme ? 0.36 : 0.30)),
            style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
        )

        // 2. Multi-stop fluffy snow body (crisp sunlit top -> cool sky-blue subsurface depth)
        let peakH = max(14, drift.max() ?? 14)
        ctx.fill(
            path,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color.white.opacity(0.95), location: 0.0),
                    .init(color: Color(red: 0.91, green: 0.95, blue: 0.99).opacity(0.92), location: 0.45),
                    .init(color: Color(red: 0.76, green: 0.86, blue: 0.96).opacity(0.90), location: 1.0)
                ]),
                startPoint: CGPoint(x: 0, y: size.height - peakH),
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )

        // 3. Subtle sparkling snow-crystal glints along accumulated snowbank
        for idx in stride(from: 2, to: drift.count - 2, by: 5) {
            let h = drift[idx]
            guard h > 3.2 else { continue }
            let twinkle = 0.5 + 0.5 * sin(now * 2.4 + Double(idx) * 1.9)
            guard twinkle > 0.72 else { continue }
            let x = CGFloat(idx) * stepX
            let y = size.height - h * (0.35 + CGFloat((idx * 7) % 10) * 0.05)
            let alpha = (twinkle - 0.72) * 3.1
            ctx.fill(
                Path(ellipseIn: CGRect(x: x - 1.1, y: y - 1.1, width: 2.2, height: 2.2)),
                with: .color(Color.white.opacity(alpha * 0.88))
            )
        }
    }

    private func drawFluffySnowCap(
        ctx: inout GraphicsContext,
        surface: WallsFlowColliderSurface,
        cap: [CGFloat],
        now: TimeInterval
    ) {
        guard cap.count >= 3, (cap.max() ?? 0) > 0.30 else { return }
        let left = surface.rect.minX + surface.insetX
        let right = surface.rect.maxX - surface.insetX
        guard right > left else { return }
        let denom = CGFloat(cap.count - 1)
        let idSeed = abs(surface.id.hashValue % 97)

        var segments: [[(x: CGFloat, baseY: CGFloat, h: CGFloat, idx: Int)]] = []
        var current: [(x: CGFloat, baseY: CGFloat, h: CGFloat, idx: Int)] = []

        for idx in 0..<cap.count {
            let u = CGFloat(idx) / denom
            if let baseY = surface.surfaceY(atNormalizedX: u), cap[idx] > 0.08 {
                let x = left + u * (right - left)
                current.append((x, baseY + 0.7, cap[idx], idx))
            } else if !current.isEmpty {
                if current.count >= 2 { segments.append(current) }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= 2 { segments.append(current) }

        for seg in segments {
            guard let first = seg.first, let last = seg.last else { continue }

            // Contact AO shadow tucked cleanly under the snow base contour
            var contactCurve = Path()
            contactCurve.move(to: CGPoint(x: first.x, y: first.baseY + 0.8))
            for i in 1..<seg.count {
                contactCurve.addLine(to: CGPoint(x: seg[i].x, y: seg[i].baseY + 0.8))
            }
            ctx.stroke(
                contactCurve,
                with: .color(Color.black.opacity(isLightTheme ? 0.09 : 0.22)),
                style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
            )

            // Fluffy snow mound silhouette with subtle organic ridge micro-texture
            var path = Path()
            path.move(to: CGPoint(x: first.x, y: first.baseY))
            for i in seg.indices {
                let jitter: CGFloat = (i > 0 && i < seg.count - 1 && seg[i].h > 1.2)
                    ? snowMicroJitter(seg[i].idx, seed: idSeed) * 0.65
                    : 0
                let pt = CGPoint(x: seg[i].x, y: seg[i].baseY - max(0.05, seg[i].h + jitter))
                if i == 0 {
                    path.addLine(to: pt)
                } else {
                    let prevJ: CGFloat = (i - 1 > 0 && seg[i - 1].h > 1.2)
                        ? snowMicroJitter(seg[i - 1].idx, seed: idSeed) * 0.65
                        : 0
                    let prev = CGPoint(x: seg[i - 1].x, y: seg[i - 1].baseY - max(0.05, seg[i - 1].h + prevJ))
                    let mid = CGPoint(x: (prev.x + pt.x) * 0.5, y: (prev.y + pt.y) * 0.5)
                    path.addQuadCurve(to: mid, control: prev)
                }
            }
            path.addLine(to: CGPoint(x: last.x, y: last.baseY - last.h * 0.3))
            for i in seg.indices.reversed() {
                path.addLine(to: CGPoint(x: seg[i].x, y: seg[i].baseY))
            }
            path.closeSubpath()

            let minTopY = seg.map { $0.baseY - $0.h }.min() ?? first.baseY
            let maxBaseY = seg.map(\.baseY).max() ?? first.baseY

            // Soft outer powder feather without per-segment offscreen GPU blur passes
            ctx.stroke(
                path,
                with: .color(Color.white.opacity(0.28)),
                style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
            )

            // Rich volumetric snow fill
            ctx.fill(
                path,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color.white.opacity(0.96), location: 0.0),
                        .init(color: Color(red: 0.92, green: 0.96, blue: 1.0).opacity(0.92), location: 0.55),
                        .init(color: Color(red: 0.80, green: 0.89, blue: 0.97).opacity(0.86), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: first.x, y: minTopY),
                    endPoint: CGPoint(x: first.x, y: maxBaseY)
                )
            )

            // Occasional subtle crystal glint on thick caps
            for pt in seg where pt.idx % 7 == 0 && pt.h > 2.4 {
                let twinkle = 0.5 + 0.5 * sin(now * 2.8 + Double(pt.idx + idSeed))
                if twinkle > 0.78 {
                    let a = (twinkle - 0.78) * 3.8
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: pt.x - 0.9, y: pt.baseY - pt.h * 0.65 - 0.9, width: 1.8, height: 1.8)),
                        with: .color(Color.white.opacity(a))
                    )
                }
            }
        }
    }

    // MARK: - Spring Blossom & Fine Drizzle Renderers

    private func drawSpringAtmosphereAndRipples(ctx: inout GraphicsContext, size: CGSize) {
        // Soft ethereal spring mist near bottom horizon
        ctx.fill(
            Path(CGRect(x: 0, y: size.height * 0.74, width: size.width, height: size.height * 0.26)),
            with: .linearGradient(
                Gradient(colors: [
                    Color.clear,
                    (isLightTheme ? Color.white : Color(red: 0.82, green: 0.92, blue: 0.96)).opacity(isLightTheme ? 0.14 : 0.08)
                ]),
                startPoint: CGPoint(x: 0, y: size.height * 0.74),
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )

        // Expanding water ripples
        for ripple in simulation.ripples {
            let fade = Double(max(0, 1.0 - ripple.life / ripple.maxLife))
            let rect = CGRect(
                x: ripple.x - ripple.radius,
                y: ripple.y - ripple.radius * 0.30,
                width: ripple.radius * 2,
                height: ripple.radius * 0.60
            )
            let color = isLightTheme
                ? Color(red: 0.25, green: 0.48, blue: 0.68).opacity(fade * 0.46)
                : Color.white.opacity(fade * 0.52)
            ctx.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 1.0)
        }

        // Glistening edge drips sliding off UI corners
        for drip in simulation.edgeDrips {
            let fade = Double(max(0, 1.0 - drip.life / drip.maxLife))
            let r = drip.radius
            let rect = CGRect(x: drip.x - r, y: drip.y - r * 1.35, width: r * 2, height: r * 2.7)
            ctx.fill(
                Path(ellipseIn: rect),
                with: .color((isLightTheme ? Color(red: 0.35, green: 0.58, blue: 0.78) : Color.white).opacity(fade * 0.62))
            )
        }
    }

    private func drawSpringRainStreak(ctx: inout GraphicsContext, particle p: WallsFlowPhysicsSimulation.Particle) {
        let len = 16 * p.depth + 8
        let dx: CGFloat = -2.8 - p.depth * 1.4
        var line = Path()
        line.move(to: CGPoint(x: p.x, y: p.y))
        line.addLine(to: CGPoint(x: p.x + dx, y: p.y + len))

        let headColor = isLightTheme
            ? Color(red: 0.24, green: 0.46, blue: 0.64).opacity(p.opacity * 0.85)
            : Color(red: 0.88, green: 0.96, blue: 1.0).opacity(p.opacity)
        ctx.stroke(
            line,
            with: .linearGradient(
                Gradient(colors: [headColor.opacity(0.05), headColor]),
                startPoint: CGPoint(x: p.x, y: p.y),
                endPoint: CGPoint(x: p.x + dx, y: p.y + len)
            ),
            style: StrokeStyle(lineWidth: p.radius, lineCap: .round)
        )
    }

    private func sakuraColors(_ variant: Int) -> (Color, Color) {
        switch variant % 3 {
        case 0: return (Color(red: 1.0, green: 0.84, blue: 0.89), Color(red: 0.98, green: 0.62, blue: 0.74))
        case 1: return (Color(red: 1.0, green: 0.93, blue: 0.95), Color(red: 0.99, green: 0.74, blue: 0.82))
        default: return (Color(red: 0.99, green: 0.78, blue: 0.85), Color(red: 0.94, green: 0.50, blue: 0.66))
        }
    }

    private func drawSakuraPetal(
        ctx: inout GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        radius r: CGFloat,
        rotation: CGFloat,
        tilt: CGFloat,
        variant: Int,
        opacity: Double
    ) {
        let scaleY = 0.34 + 0.66 * abs(cos(tilt))
        // Authentic notched cherry-blossom petal shape
        var petal = Path()
        petal.move(to: CGPoint(x: 0, y: r * 0.85))
        petal.addCurve(
            to: CGPoint(x: r * 0.42, y: -r * 0.82),
            control1: CGPoint(x: r * 0.85, y: r * 0.45),
            control2: CGPoint(x: r * 0.92, y: -r * 0.42)
        )
        petal.addLine(to: CGPoint(x: 0, y: -r * 0.48)) // Classic delicate petal tip notch
        petal.addLine(to: CGPoint(x: -r * 0.42, y: -r * 0.82))
        petal.addCurve(
            to: CGPoint(x: 0, y: r * 0.85),
            control1: CGPoint(x: -r * 0.92, y: -r * 0.42),
            control2: CGPoint(x: -r * 0.85, y: r * 0.45)
        )
        petal.closeSubpath()

        let transform = CGAffineTransform(translationX: x, y: y)
            .rotated(by: rotation)
            .scaledBy(x: 1.0, y: scaleY)
        let (light, deep) = sakuraColors(variant)
        ctx.fill(
            petal.applying(transform),
            with: .linearGradient(
                Gradient(colors: [light.opacity(opacity), deep.opacity(opacity)]),
                startPoint: CGPoint(x: x - r, y: y - r),
                endPoint: CGPoint(x: x + r, y: y + r)
            )
        )
    }

    // MARK: - Summer Optical Glass Condensation & Raindrop Renderers

    private func drawSummerCondensationAndDrops(ctx: inout GraphicsContext, size: CGSize) {
        // Subtle humid glass condensation haze with clear wiped trails
        ctx.drawLayer { layer in
            let mistOpacity = isLightTheme ? 0.11 : 0.08
            layer.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(mistOpacity * 1.1),
                        Color(red: 0.85, green: 0.93, blue: 0.98).opacity(mistOpacity * 0.75)
                    ]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            // Punch crystal-clear trails through the condensation mist!
            layer.blendMode = .destinationOut
            for stroke in simulation.mistWipes {
                let clearStrength = Double(max(0, 1.0 - stroke.age / stroke.maxAge))
                var seg = Path()
                seg.move(to: stroke.from)
                seg.addLine(to: stroke.to)
                layer.stroke(
                    seg,
                    with: .color(Color.white.opacity(clearStrength)),
                    style: StrokeStyle(lineWidth: stroke.radius * 2, lineCap: .round, lineJoin: .round)
                )
            }
        }

        // Render optically shaded refractive water droplets
        for drop in simulation.glassDrops {
            drawOpticalGlassDrop(ctx: &ctx, drop: drop)
        }
    }

    private func drawOpticalGlassDrop(ctx: inout GraphicsContext, drop: WallsFlowPhysicsSimulation.GlassDrop) {
        let rx = drop.radius
        let elongation: CGFloat = drop.vy > 22 ? 1.32 : (drop.vy > 5 ? 1.16 : 1.04)
        let ry = drop.radius * elongation

        // Natural gravity-weighted droplet silhouette (slightly fuller at the bottom)
        var droplet = Path()
        if drop.vy > 18 && rx > 2.2 {
            droplet.move(to: CGPoint(x: drop.x, y: drop.y - ry * 1.12))
            droplet.addCurve(
                to: CGPoint(x: drop.x + rx, y: drop.y + ry * 0.20),
                control1: CGPoint(x: drop.x + rx * 0.55, y: drop.y - ry * 0.85),
                control2: CGPoint(x: drop.x + rx * 1.05, y: drop.y - ry * 0.25)
            )
            droplet.addCurve(
                to: CGPoint(x: drop.x, y: drop.y + ry),
                control1: CGPoint(x: drop.x + rx * 0.95, y: drop.y + ry * 0.78),
                control2: CGPoint(x: drop.x + rx * 0.45, y: drop.y + ry)
            )
            droplet.addCurve(
                to: CGPoint(x: drop.x - rx, y: drop.y + ry * 0.20),
                control1: CGPoint(x: drop.x - rx * 0.45, y: drop.y + ry),
                control2: CGPoint(x: drop.x - rx * 0.95, y: drop.y + ry * 0.78)
            )
            droplet.addCurve(
                to: CGPoint(x: drop.x, y: drop.y - ry * 1.12),
                control1: CGPoint(x: drop.x - rx * 1.05, y: drop.y - ry * 0.25),
                control2: CGPoint(x: drop.x - rx * 0.55, y: drop.y - ry * 0.85)
            )
            droplet.closeSubpath()
        } else {
            droplet.addEllipse(in: CGRect(x: drop.x - rx, y: drop.y - ry, width: rx * 2, height: ry * 2))
        }

        // 1. Soft directional drop shadow below the droplet meniscus
        let shadowTransform = CGAffineTransform(translationX: 0.7, y: 1.6)
        ctx.fill(droplet.applying(shadowTransform), with: .color(Color.black.opacity(drop.alpha * 0.24)))

        // 2. Inverted optical refraction body (darker upper shadow -> clear glass -> bright caustic lower pool)
        ctx.fill(
            droplet,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color.black.opacity(drop.alpha * 0.24), location: 0.0),
                    .init(color: Color(red: 0.72, green: 0.86, blue: 0.96).opacity(drop.alpha * 0.14), location: 0.46),
                    .init(color: Color.white.opacity(drop.alpha * 0.48), location: 0.88),
                    .init(color: Color.white.opacity(drop.alpha * 0.68), location: 1.0)
                ]),
                startPoint: CGPoint(x: drop.x, y: drop.y - ry),
                endPoint: CGPoint(x: drop.x, y: drop.y + ry)
            )
        )

        // 3. Crisp bright lower caustic rim (focused light refracted through the water lens!)
        if rx > 1.7 {
            var caustic = Path()
            caustic.addArc(
                center: CGPoint(x: drop.x, y: drop.y + ry * 0.14),
                radius: rx * 0.74,
                startAngle: .degrees(24),
                endAngle: .degrees(156),
                clockwise: false
            )
            ctx.stroke(
                caustic,
                with: .color(Color.white.opacity(drop.alpha * 0.72)),
                style: StrokeStyle(lineWidth: max(0.7, rx * 0.18), lineCap: .round)
            )
        }

        // 4. Subtle refractive rim border
        ctx.stroke(droplet, with: .color(Color.white.opacity(drop.alpha * 0.30)), lineWidth: 0.55)

        // 5. Pinpoint upper-left specular reflection highlight
        if rx > 1.6 {
            let hl = max(0.75, rx * 0.24)
            ctx.fill(
                Path(ellipseIn: CGRect(x: drop.x - rx * 0.44, y: drop.y - ry * 0.48, width: hl * 2.1, height: hl * 1.45)),
                with: .color(Color.white.opacity(drop.alpha * 0.92))
            )
        }
    }

    // MARK: - Autumn Botanical Maple & Ginkgo Leaf Renderers

    private func autumnLeafPalette(_ variant: Int, isGinkgo: Bool) -> (top: Color, bottom: Color, vein: Color) {
        if isGinkgo {
            switch variant % 3 {
            case 0: return (Color(red: 0.99, green: 0.82, blue: 0.24), Color(red: 0.86, green: 0.58, blue: 0.12), Color(red: 0.68, green: 0.42, blue: 0.08))
            case 1: return (Color(red: 0.96, green: 0.74, blue: 0.22), Color(red: 0.80, green: 0.48, blue: 0.10), Color(red: 0.62, green: 0.36, blue: 0.06))
            default: return (Color(red: 1.0, green: 0.88, blue: 0.36), Color(red: 0.90, green: 0.64, blue: 0.16), Color(red: 0.72, green: 0.48, blue: 0.10))
            }
        }
        switch variant % 5 {
        case 0: return (Color(red: 0.94, green: 0.28, blue: 0.20), Color(red: 0.66, green: 0.12, blue: 0.10), Color(red: 0.46, green: 0.08, blue: 0.07))
        case 1: return (Color(red: 0.98, green: 0.52, blue: 0.18), Color(red: 0.78, green: 0.26, blue: 0.10), Color(red: 0.56, green: 0.18, blue: 0.06))
        case 2: return (Color(red: 0.90, green: 0.20, blue: 0.16), Color(red: 0.58, green: 0.10, blue: 0.10), Color(red: 0.40, green: 0.06, blue: 0.06))
        case 3: return (Color(red: 0.96, green: 0.68, blue: 0.20), Color(red: 0.82, green: 0.38, blue: 0.12), Color(red: 0.58, green: 0.24, blue: 0.08))
        default: return (Color(red: 0.84, green: 0.34, blue: 0.18), Color(red: 0.56, green: 0.18, blue: 0.10), Color(red: 0.40, green: 0.12, blue: 0.06))
        }
    }

    private func drawAutumnLeaf(
        ctx: inout GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        radius r: CGFloat,
        rotation: CGFloat,
        tilt: CGFloat,
        variant: Int,
        isGinkgo: Bool,
        opacity: Double,
        castShadow: Bool
    ) {
        let scaleY = 0.36 + 0.64 * abs(cos(tilt))
        let colors = autumnLeafPalette(variant, isGinkgo: isGinkgo)

        var leaf = Path()
        var veins = Path()

        if isGinkgo {
            // Classic fan-shaped notched ginkgo leaf
            leaf.move(to: CGPoint(x: 0, y: r * 0.72))
            leaf.addCurve(
                to: CGPoint(x: r * 0.92, y: -r * 0.35),
                control1: CGPoint(x: r * 0.35, y: r * 0.28),
                control2: CGPoint(x: r * 0.88, y: 0)
            )
            leaf.addQuadCurve(to: CGPoint(x: r * 0.18, y: -r * 0.88), control: CGPoint(x: r * 0.72, y: -r * 0.92))
            leaf.addLine(to: CGPoint(x: 0, y: -r * 0.45)) // Ginkgo central bilobed cleft
            leaf.addLine(to: CGPoint(x: -r * 0.18, y: -r * 0.88))
            leaf.addQuadCurve(to: CGPoint(x: -r * 0.92, y: -r * 0.35), control: CGPoint(x: -r * 0.72, y: -r * 0.92))
            leaf.addCurve(
                to: CGPoint(x: 0, y: r * 0.72),
                control1: CGPoint(x: -r * 0.88, y: 0),
                control2: CGPoint(x: -r * 0.35, y: r * 0.28)
            )
            leaf.closeSubpath()

            // Delicate radiating fan veins + stem
            veins.move(to: CGPoint(x: 0, y: r * 1.05))
            veins.addLine(to: CGPoint(x: 0, y: r * 0.55))
            for fan in [-0.55, -0.22, 0.22, 0.55] as [CGFloat] {
                veins.move(to: CGPoint(x: 0, y: r * 0.62))
                veins.addLine(to: CGPoint(x: r * fan, y: -r * 0.62))
            }
        } else {
            // Authentic 5-lobe pointed Japanese maple leaf (momiji)
            leaf.move(to: CGPoint(x: 0, y: -r * 1.05))          // Top main lobe tip
            leaf.addLine(to: CGPoint(x: r * 0.22, y: -r * 0.38))
            leaf.addLine(to: CGPoint(x: r * 0.95, y: -r * 0.48)) // Upper-right lobe tip
            leaf.addLine(to: CGPoint(x: r * 0.46, y: r * 0.02))
            leaf.addLine(to: CGPoint(x: r * 0.76, y: r * 0.48))  // Lower-right lobe tip
            leaf.addLine(to: CGPoint(x: r * 0.16, y: r * 0.36))
            leaf.addLine(to: CGPoint(x: 0, y: r * 0.58))         // Stem base
            leaf.addLine(to: CGPoint(x: -r * 0.16, y: r * 0.36))
            leaf.addLine(to: CGPoint(x: -r * 0.76, y: r * 0.48)) // Lower-left lobe tip
            leaf.addLine(to: CGPoint(x: -r * 0.46, y: r * 0.02))
            leaf.addLine(to: CGPoint(x: -r * 0.95, y: -r * 0.48)) // Upper-left lobe tip
            leaf.addLine(to: CGPoint(x: -r * 0.22, y: -r * 0.38))
            leaf.closeSubpath()

            // Fine central + branching palmate veins + stem
            veins.move(to: CGPoint(x: 0, y: r * 0.98))
            veins.addLine(to: CGPoint(x: 0, y: -r * 0.80))
            veins.move(to: CGPoint(x: 0, y: r * 0.28))
            veins.addLine(to: CGPoint(x: r * 0.72, y: -r * 0.36))
            veins.move(to: CGPoint(x: 0, y: r * 0.28))
            veins.addLine(to: CGPoint(x: -r * 0.72, y: -r * 0.36))
            veins.move(to: CGPoint(x: 0, y: r * 0.36))
            veins.addLine(to: CGPoint(x: r * 0.55, y: r * 0.36))
            veins.move(to: CGPoint(x: 0, y: r * 0.36))
            veins.addLine(to: CGPoint(x: -r * 0.55, y: r * 0.36))
        }

        let transform = CGAffineTransform(translationX: x, y: y)
            .rotated(by: rotation)
            .scaledBy(x: 1.0, y: scaleY)

        if castShadow {
            let shadowTransform = CGAffineTransform(translationX: x + 0.8, y: y + 1.8)
                .rotated(by: rotation)
                .scaledBy(x: 1.0, y: scaleY)
            ctx.fill(leaf.applying(shadowTransform), with: .color(Color.black.opacity(opacity * 0.22)))
        }

        let transformedLeaf = leaf.applying(transform)
        ctx.fill(
            transformedLeaf,
            with: .linearGradient(
                Gradient(colors: [colors.top.opacity(opacity), colors.bottom.opacity(opacity)]),
                startPoint: CGPoint(x: x - r * 0.6, y: y - r),
                endPoint: CGPoint(x: x + r * 0.6, y: y + r)
            )
        )
        ctx.stroke(
            veins.applying(transform),
            with: .color(colors.vein.opacity(opacity * 0.52)),
            style: StrokeStyle(lineWidth: max(0.55, r * 0.08), lineCap: .round)
        )
    }
}
