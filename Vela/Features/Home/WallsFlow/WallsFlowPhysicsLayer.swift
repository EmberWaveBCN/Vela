//
//  WallsFlowPhysicsLayer.swift
//  Vela
//
//  Four-season realistic 2D physics simulation with true geometry-aware
//  surface fitting (no floating caps over text or circular buttons!):
//  - Spring (春 · 春风细雨): diagonal spring rain colliding with real element
//    contours to spawn expanding ripples & micro-splashes; cursor/finger parts
//    the rain curtain and kicks up water droplets.
//  - Summer (夏 · 盛夏雨滴): glass condensation & gravity-sliding raindrops with
//    stick-slip surface tension, droplet coalescence, and refractive highlights;
//    cursor/finger wipes and scatters droplets like a windshield wiper.
//  - Autumn (秋 · 秋风红枫): maple & golden leaves fluttering with aerodynamic
//    lift and 3D tumble, settling flush on curved/typographic surfaces;
//    cursor/finger sweeps settled leaves back into swirling wind currents.
//  - Winter (冬 · 冬日飘雪): multi-depth snowflakes accumulating gradually from
//    zero onto true curved domes, rounded boxes, and exact clock digit caps;
//    cursor/finger sweeps snowdrifts and launches ballistic snow-puffs.
//

import SwiftUI

public enum WallsFlowColliderShape: Equatable, Sendable {
    case roundedRect(cornerRadius: CGFloat)
    case circle
    /// Clock numeral collider: shifts contact down from the Text frame's top
    /// padding onto the exact typographic cap-height AND masks out gaps (such
    /// as `:` colons) so snow/leaves sit flush on actual digit tops.
    case clockDigits(capTopRatio: CGFloat, glyphSpans: [ClosedRange<CGFloat>])
}

public struct WallsFlowColliderSurface: Equatable, Sendable {
    public let id: String
    public let rect: CGRect
    public let shape: WallsFlowColliderShape
    public let maxCapHeight: CGFloat
    public let insetX: CGFloat

    public init(
        id: String,
        rect: CGRect,
        shape: WallsFlowColliderShape = .roundedRect(cornerRadius: 12),
        maxCapHeight: CGFloat = 7.5,
        insetX: CGFloat = 6
    ) {
        self.id = id
        self.rect = rect
        self.shape = shape
        self.maxCapHeight = maxCapHeight
        self.insetX = insetX
    }

    /// Returns the exact physical top Y coordinate at normalized horizontal
    /// position `u` in `0...1`, or `nil` if `u` falls in an empty gap (e.g. `:`
    /// between clock digits or outside the active dome arc).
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
            // Stay within the upper ~72° arc where gravity allows resting snow/leaves
            guard abs(dx) <= radius * 0.90 else { return nil }
            let arcHeight = sqrt(max(0, radius * radius - dx * dx))
            return cy - arcHeight

        case let .clockDigits(capTopRatio, glyphSpans):
            guard glyphSpans.contains(where: { $0.contains(clamped) }) else {
                return nil
            }
            // Account for rounded-digit upper shoulder taper inside each glyph span
            if let activeSpan = glyphSpans.first(where: { $0.contains(clamped) }) {
                let width = max(0.01, activeSpan.upperBound - activeSpan.lowerBound)
                let local = (clamped - activeSpan.lowerBound) / width
                let edgeDist = min(local, 1 - local)
                let shoulderDrop = edgeDist < 0.18 ? (0.18 - edgeDist) * 14.0 : 0
                return rect.minY + rect.height * capTopRatio + shoulderDrop
            }
            return rect.minY + rect.height * capTopRatio
        }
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
                // Slightly inset each digit span so snow/leaves sit flush on
                // top of the numeral stroke without overhanging the gap.
                let pad = (end - start) * 0.14
                if end - pad > start + pad {
                    spans.append((start + pad)...(end - pad))
                }
            }
        }
        return spans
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
        insetX: CGFloat = 6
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
                                insetX: insetX
                            )
                        ]
                        : []
                )
            }
        }
    }
}

// MARK: - Pointer / Touch Interaction Bridge

final class WallsFlowPhysicsController: @unchecked Sendable {
    struct BrushEvent {
        let point: CGPoint
        let velocity: CGVector
    }

    private let lock = NSLock()
    private var pendingBrushes: [BrushEvent] = []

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
}

// MARK: - Stateful Four-Season Physics Simulation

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
        var life: CGFloat
        var maxLife: CGFloat
        var kind: Kind

        enum Kind {
            case snowPuff
            case waterSplash
            case sweptLeaf
        }
    }

    private let bottomBins = 144
    private let surfaceBins = 40

    var particles: [Particle] = []
    var glassDrops: [GlassDrop] = []
    var ripples: [Ripple] = []
    var bursts: [BurstParticle] = []
    var bottomDrift: [CGFloat] = []
    var surfaceCaps: [String: [CGFloat]] = [:]

    private var lastTime: TimeInterval?
    private var lastEffect: WallsFlowParticleEffect = .none
    private var lastSize: CGSize = .zero
    private var lastResetToken: Int = -1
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
        glassDrops.removeAll()
        surfaceCaps.removeAll()
        bottomDrift = Array(repeating: 0, count: bottomBins)

        if effect == .summerDrops {
            particles.removeAll()
            let count = dropCount(intensity: intensity)
            glassDrops = (0..<count).map { _ in spawnGlassDrop(size: size, randomY: true) }
        } else {
            let targetCount = particleCount(for: effect, intensity: intensity)
            particles = (0..<targetCount).map { _ in
                spawnParticle(effect: effect, size: size, anywhereY: true)
            }
        }
    }

    private func dropCount(intensity: Double) -> Int {
        let c = max(0.2, min(1.0, intensity))
        return Int(38 + c * 62)
    }

    private func particleCount(for effect: WallsFlowParticleEffect, intensity: Double) -> Int {
        let clamped = max(0.2, min(1.0, intensity))
        switch effect {
        case .none, .summerDrops: return 0
        case .springRain: return Int(56 + clamped * 76)
        case .autumnLeaves: return Int(22 + clamped * 34)
        case .winterSnow: return Int(48 + clamped * 76)
        }
    }

    private func spawnGlassDrop(size: CGSize, randomY: Bool) -> GlassDrop {
        let w = max(1, size.width)
        let h = max(1, size.height)
        let r = 1.6 + pow(nextUnit(), 1.8) * 4.6
        return GlassDrop(
            x: nextUnit() * w,
            y: randomY ? nextUnit() * h : -r * 2,
            radius: r,
            vy: r > 4.0 ? (18 + nextUnit() * 34) : 0,
            vx: 0,
            trailTimer: 0,
            isMicroTrail: false,
            alpha: 0.55 + Double(nextUnit()) * 0.35
        )
    }

    private func spawnParticle(effect: WallsFlowParticleEffect, size: CGSize, anywhereY: Bool) -> Particle {
        let w = max(1, size.width)
        let h = max(1, size.height)
        let y = anywhereY ? nextUnit() * h : -nextUnit() * 36 - 8
        switch effect {
        case .winterSnow:
            let depth = 0.35 + nextUnit() * 0.65
            let r = 1.0 + depth * 2.4
            return Particle(
                x: nextUnit() * w,
                y: y,
                vx: (nextUnit() - 0.5) * 12,
                vy: 22 + depth * 32 + nextUnit() * 14,
                impulseX: 0,
                impulseY: 0,
                radius: r,
                depth: depth,
                phase: nextUnit() * .pi * 2,
                rotation: 0,
                angularVelocity: 0,
                tilt: 0,
                colorVariant: 0,
                opacity: 0.34 + Double(depth) * 0.60
            )
        case .autumnLeaves:
            let depth = 0.45 + nextUnit() * 0.55
            let r = 5.4 + depth * 5.2
            return Particle(
                x: nextUnit() * w,
                y: y,
                vx: 14 + nextUnit() * 20,
                vy: 26 + depth * 24 + nextUnit() * 14,
                impulseX: 0,
                impulseY: 0,
                radius: r,
                depth: depth,
                phase: nextUnit() * .pi * 2,
                rotation: nextUnit() * .pi * 2,
                angularVelocity: (nextUnit() - 0.5) * 3.2,
                tilt: nextUnit() * .pi * 2,
                colorVariant: Int(nextUnit() * 4) % 4,
                opacity: 0.68 + Double(depth) * 0.28
            )
        case .springRain:
            let depth = 0.45 + nextUnit() * 0.55
            return Particle(
                x: nextUnit() * (w + 140) - 70,
                y: y,
                vx: -42 - depth * 22,
                vy: 380 + depth * 260,
                impulseX: 0,
                impulseY: 0,
                radius: 0.85 + depth * 0.65,
                depth: depth,
                phase: nextUnit() * .pi * 2,
                rotation: 0,
                angularVelocity: 0,
                tilt: 0,
                colorVariant: 0,
                opacity: 0.22 + Double(depth) * 0.30
            )
        case .none, .summerDrops:
            return Particle(x: 0, y: 0, vx: 0, vy: 0, impulseX: 0, impulseY: 0, radius: 1, depth: 1, phase: 0, rotation: 0, angularVelocity: 0, tilt: 0, colorVariant: 0, opacity: 0)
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
            // Windshield-wiper interaction: wipe droplets in path & launch micro mist
            let wipeRadius: CGFloat = 34 + min(22, speed * 0.04)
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
                    // Cleared by wiper!
                    continue
                } else if dist < wipeRadius * 1.45 {
                    // Edge droplets get nudged & start sliding
                    let push = (1.0 - dist / (wipeRadius * 1.45))
                    d.vx += clampedVx * 0.14 * push
                    d.vy = max(d.vy, 28 * push)
                }
                kept.append(d)
            }
            glassDrops = kept
            return

        case .springRain:
            // Part rain curtain around pointer & create delicate water splashes on fast swipes
            let wakeRadius: CGFloat = 62 + min(24, speed * 0.04)
            for i in particles.indices {
                let dx = particles[i].x - point.x
                let dy = particles[i].y - point.y
                let distSq = dx * dx + dy * dy
                if distSq < wakeRadius * wakeRadius {
                    let dist = max(6, sqrt(distSq))
                    let falloff = 1.0 - dist / wakeRadius
                    particles[i].impulseX += (clampedVx * 0.45 + (dx / dist) * 110) * falloff
                    particles[i].impulseY += (clampedVy * 0.18 + (dy / dist) * 40) * falloff
                }
            }
            if speed > 90 && nextUnit() < 0.45 {
                spawnRipple(at: point, maxRadius: 16 + min(14, speed * 0.02))
                spawnBurst(
                    at: point,
                    vx: clampedVx * 0.28 + (nextUnit() - 0.5) * 80,
                    vy: -55 - nextUnit() * 65,
                    radius: 1.3,
                    kind: .waterSplash
                )
            }
            return

        case .autumnLeaves, .winterSnow:
            let wakeRadius: CGFloat = 72 + min(28, speed * 0.05)
            for i in particles.indices {
                let dx = particles[i].x - point.x
                let dy = particles[i].y - point.y
                let distSq = dx * dx + dy * dy
                if distSq < wakeRadius * wakeRadius {
                    let dist = max(6, sqrt(distSq))
                    let falloff = (1.0 - dist / wakeRadius) * particles[i].depth
                    particles[i].impulseX = max(-280, min(280, particles[i].impulseX + (clampedVx * 0.44 + (dx / dist) * 64) * falloff))
                    particles[i].impulseY = max(-200, min(200, particles[i].impulseY + (clampedVy * 0.30 + (dy / dist) * 36 - 22) * falloff))
                }
            }

            let brushRadius: CGFloat = 42 + min(22, speed * 0.04)
            let burstKind: BurstParticle.Kind = effect == .autumnLeaves ? .sweptLeaf : .snowPuff

            // Sweep bottom accumulation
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

                        if removed > 0.4 && nextUnit() < (effect == .autumnLeaves ? 0.45 : 0.68) {
                            spawnSweptBurst(
                                at: CGPoint(x: binX, y: surfaceY),
                                velocity: CGVector(dx: clampedVx, dy: clampedVy),
                                kind: burstKind
                            )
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

                    if removed > 0.35 && nextUnit() < (effect == .autumnLeaves ? 0.50 : 0.72) {
                        spawnSweptBurst(
                            at: CGPoint(x: capX, y: capY),
                            velocity: CGVector(dx: clampedVx, dy: clampedVy),
                            kind: burstKind
                        )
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

    private func spawnSweptBurst(at point: CGPoint, velocity: CGVector, kind: BurstParticle.Kind) {
        let count = kind == .sweptLeaf ? 1 : 2
        for _ in 0..<count {
            let spreadX = (nextUnit() - 0.5) * 120
            let liftY = kind == .sweptLeaf ? (-85 - nextUnit() * 110) : (-55 - nextUnit() * 95)
            spawnBurst(
                at: CGPoint(x: point.x + (nextUnit() - 0.5) * 6, y: point.y - nextUnit() * 3),
                vx: velocity.dx * 0.42 + spreadX,
                vy: min(-28, velocity.dy * 0.24 + liftY),
                radius: kind == .sweptLeaf ? (4.8 + nextUnit() * 3.6) : (1.4 + nextUnit() * 2.1),
                kind: kind
            )
        }
    }

    private func spawnBurst(at point: CGPoint, vx: CGFloat, vy: CGFloat, radius: CGFloat, kind: BurstParticle.Kind) {
        guard bursts.count < 140 else { return }
        bursts.append(
            BurstParticle(
                x: point.x,
                y: point.y,
                vx: vx,
                vy: vy,
                radius: radius,
                rotation: nextUnit() * .pi * 2,
                angularVelocity: (nextUnit() - 0.5) * 6.5,
                colorVariant: Int(nextUnit() * 4) % 4,
                life: 0,
                maxLife: kind == .sweptLeaf ? (0.75 + nextUnit() * 0.50) : (0.34 + nextUnit() * 0.30),
                kind: kind
            )
        )
    }

    private func spawnRipple(at point: CGPoint, maxRadius: CGFloat) {
        guard ripples.count < 42 else { return }
        ripples.append(
            Ripple(x: point.x, y: point.y, radius: 1.5, maxRadius: maxRadius, life: 0, maxLife: 0.45 + nextUnit() * 0.25)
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
        pendingBrushes: [WallsFlowPhysicsController.BrushEvent] = []
    ) {
        guard size.width > 10, size.height > 10, effect != .none else { return }

        let sizeChanged = abs(size.width - lastSize.width) > 24 || abs(size.height - lastSize.height) > 24
        if effect != lastEffect || sizeChanged || resetToken != lastResetToken || bottomDrift.count != bottomBins {
            lastResetToken = resetToken
            lastTime = now
            reset(for: effect, size: size, intensity: intensity)
        }

        // Sync collider cap arrays starting from 0
        var activeIds = Set<String>()
        for surface in colliders {
            activeIds.insert(surface.id)
            if surfaceCaps[surface.id] == nil {
                surfaceCaps[surface.id] = Array(repeating: 0, count: surfaceBins)
            }
        }
        for key in surfaceCaps.keys where !activeIds.contains(key) {
            surfaceCaps.removeValue(forKey: key)
        }

        for event in pendingBrushes {
            brush(at: event.point, velocity: event.velocity, size: size, colliders: colliders, effect: effect)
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
            advanceBurstsAndRipples(dt: dt)
            return
        }

        // Sync particle count
        let desired = particleCount(for: effect, intensity: intensity)
        if particles.count < desired {
            for _ in particles.count..<desired {
                particles.append(spawnParticle(effect: effect, size: size, anywhereY: true))
            }
        } else if particles.count > desired {
            particles.removeLast(particles.count - desired)
        }

        let wind: CGFloat = effect == .autumnLeaves
            ? CGFloat(sin(now * 0.55) * 26.0 + cos(now * 1.35) * 14.0 + 10.0)
            : CGFloat(sin(now * 0.42) * 14.0 + cos(now * 1.08) * 6.0)
        let binWidth = size.width / CGFloat(bottomBins)
        let maxBottomHeight: CGFloat = effect == .winterSnow ? 24.0 : 14.0
        let impulseDecay = pow(0.08, Double(dt))

        for i in particles.indices {
            var p = particles[i]
            let prevY = p.y
            p.impulseX *= CGFloat(impulseDecay)
            p.impulseY *= CGFloat(impulseDecay)

            switch effect {
            case .winterSnow:
                let sway = sin(CGFloat(now) * (1.1 + p.depth * 0.6) + p.phase) * (12.0 + p.depth * 10.0)
                p.x += (p.vx + wind * p.depth + sway + p.impulseX) * dt
                p.y += (p.vy + p.impulseY) * dt
            case .autumnLeaves:
                let flutter = sin(CGFloat(now) * 2.4 + p.phase) * 32.0
                let lift = cos(CGFloat(now) * 2.0 + p.phase) * 12.0
                p.x += (p.vx + wind * p.depth + flutter + p.impulseX) * dt
                p.y += max(8, p.vy + lift + p.impulseY) * dt
                p.rotation += (p.angularVelocity + p.impulseX * 0.015) * dt
                p.tilt += (1.9 + p.depth * 0.8) * dt
            case .springRain:
                p.x += (p.vx + p.impulseX) * dt
                p.y += (p.vy + p.impulseY) * dt
            case .none, .summerDrops:
                continue
            }

            if p.x < -28 { p.x = size.width + 22 }
            if p.x > size.width + 28 { p.x = -22 }

            // 1. Check collision against TRUE geometry-aware collider contours
            var collided = false
            for surface in colliders {
                let left = surface.rect.minX + surface.insetX
                let right = surface.rect.maxX - surface.insetX
                guard right > left, p.x >= left, p.x <= right else { continue }
                let u = (p.x - left) / (right - left)
                guard let exactSurfaceY = surface.surfaceY(atNormalizedX: u) else { continue }

                let capIndex = max(0, min(surfaceBins - 1, Int(u * CGFloat(surfaceBins - 1))))
                let capHeight = surfaceCaps[surface.id]?[capIndex] ?? 0
                let hitY = exactSurfaceY - capHeight * 0.72

                if prevY <= exactSurfaceY + 5, p.y >= hitY, p.y <= exactSurfaceY + 14 {
                    if effect == .springRain {
                        spawnRipple(at: CGPoint(x: p.x, y: exactSurfaceY), maxRadius: 11)
                        spawnBurst(
                            at: CGPoint(x: p.x, y: exactSurfaceY),
                            vx: (nextUnit() - 0.5) * 75,
                            vy: -50 - nextUnit() * 65,
                            radius: 1.15,
                            kind: .waterSplash
                        )
                        collided = true
                        break
                    } else if nextUnit() < (0.45 * p.depth + 0.16) {
                        if var cap = surfaceCaps[surface.id] {
                            let deposit = effect == .winterSnow ? (0.34 + p.radius * 0.24) : 0.48
                            cap[capIndex] = min(surface.maxCapHeight, cap[capIndex] + deposit)
                            if capIndex > 0, surface.surfaceY(atNormalizedX: CGFloat(capIndex - 1) / CGFloat(surfaceBins - 1)) != nil {
                                cap[capIndex - 1] = min(surface.maxCapHeight, cap[capIndex - 1] + deposit * 0.58)
                            }
                            if capIndex + 1 < surfaceBins, surface.surfaceY(atNormalizedX: CGFloat(capIndex + 1) / CGFloat(surfaceBins - 1)) != nil {
                                cap[capIndex + 1] = min(surface.maxCapHeight, cap[capIndex + 1] + deposit * 0.58)
                            }
                            surfaceCaps[surface.id] = cap
                        }
                        collided = true
                        break
                    }
                }
            }

            if collided {
                particles[i] = spawnParticle(effect: effect, size: size, anywhereY: false)
                continue
            }

            // 2. Check collision with bottom floor / accumulation
            let bin = max(0, min(bottomBins - 1, Int(p.x / max(1, binWidth))))
            let floorY = size.height - bottomDrift[bin]
            if p.y >= floorY {
                if effect == .winterSnow || effect == .autumnLeaves {
                    let deposit: CGFloat = effect == .winterSnow ? (0.35 + p.radius * 0.28) : 0.56
                    bottomDrift[bin] = min(maxBottomHeight, bottomDrift[bin] + deposit)
                    if bin > 0 { bottomDrift[bin - 1] = min(maxBottomHeight, bottomDrift[bin - 1] + deposit * 0.65) }
                    if bin + 1 < bottomBins { bottomDrift[bin + 1] = min(maxBottomHeight, bottomDrift[bin + 1] + deposit * 0.65) }
                    if bin > 1 { bottomDrift[bin - 2] = min(maxBottomHeight, bottomDrift[bin - 2] + deposit * 0.28) }
                    if bin + 2 < bottomBins { bottomDrift[bin + 2] = min(maxBottomHeight, bottomDrift[bin + 2] + deposit * 0.28) }
                } else if effect == .springRain {
                    spawnRipple(at: CGPoint(x: p.x, y: size.height - 3), maxRadius: 15)
                    spawnBurst(
                        at: CGPoint(x: p.x, y: size.height - 2),
                        vx: (nextUnit() - 0.5) * 90,
                        vy: -65 - nextUnit() * 70,
                        radius: 1.25,
                        kind: .waterSplash
                    )
                }
                particles[i] = spawnParticle(effect: effect, size: size, anywhereY: false)
            } else {
                particles[i] = p
            }
        }

        // 3. Granular angle-of-repose relaxation respecting real surface gaps
        if effect == .winterSnow || effect == .autumnLeaves {
            relaxHeightfield(&bottomDrift, maxSlope: 1.35, cap: maxBottomHeight)
            for surface in colliders {
                if var cap = surfaceCaps[surface.id] {
                    relaxSurfaceCap(&cap, surface: surface, maxSlope: 0.95)
                    surfaceCaps[surface.id] = cap
                }
            }
        }

        advanceBurstsAndRipples(dt: dt)
    }

    private func stepSummerDrops(dt: CGFloat, size: CGSize, intensity: Double) {
        let targetMain = dropCount(intensity: intensity)
        let mainCount = glassDrops.reduce(0) { $0 + ($1.isMicroTrail ? 0 : 1) }
        if mainCount < targetMain && nextUnit() < 0.45 {
            glassDrops.append(spawnGlassDrop(size: size, randomY: nextUnit() < 0.85))
        }

        var nextDrops: [GlassDrop] = []
        nextDrops.reserveCapacity(glassDrops.count + 8)
        var spawnedTrails: [GlassDrop] = []

        for var d in glassDrops {
            if d.isMicroTrail {
                // Micro-trail beads slowly evaporate
                d.alpha -= Double(dt) * 0.14
                if d.alpha > 0.04 {
                    nextDrops.append(d)
                }
                continue
            }

            // Slow condensation growth until gravity overcomes surface tension
            d.radius += dt * (0.12 + CGFloat(intensity) * 0.18)
            let slipThreshold: CGFloat = 4.1
            if d.radius > slipThreshold {
                let excess = d.radius - slipThreshold
                let accel = 18 + excess * 46
                d.vy = min(220, d.vy + accel * dt)
                // Natural micro-wobble from glass surface imperfections
                d.vx += (nextUnit() - 0.5) * 28 * dt
                d.vx *= 0.92
                d.x += d.vx * dt
                d.y += d.vy * dt
                d.trailTimer += dt
                if d.trailTimer > 0.08 && spawnedTrails.count < 16 && glassDrops.count < 160 {
                    d.trailTimer = 0
                    let shedRadius = max(0.9, min(1.8, d.radius * 0.28))
                    d.radius = max(3.6, d.radius - 0.06)
                    spawnedTrails.append(
                        GlassDrop(
                            x: d.x + (nextUnit() - 0.5) * 1.4,
                            y: d.y - d.radius,
                            radius: shedRadius,
                            vy: 0,
                            vx: 0,
                            trailTimer: 0,
                            isMicroTrail: true,
                            alpha: 0.45
                        )
                    )
                }
            } else if abs(d.vx) > 0.5 || d.vy > 0.5 {
                d.x += d.vx * dt
                d.y += d.vy * dt
                d.vx *= 0.88
                d.vy *= 0.88
            }

            if d.y < size.height + d.radius * 2 && d.x > -20 && d.x < size.width + 20 {
                nextDrops.append(d)
            }
        }

        // Physical coalescence: sliding larger drops merge smaller drops in their path
        var mergedMask = Array(repeating: false, count: nextDrops.count)
        for i in nextDrops.indices where !mergedMask[i] && !nextDrops[i].isMicroTrail && nextDrops[i].vy > 10 {
            for j in nextDrops.indices where i != j && !mergedMask[j] {
                let dx = nextDrops[i].x - nextDrops[j].x
                let dy = nextDrops[i].y - nextDrops[j].y
                let minDist = nextDrops[i].radius + nextDrops[j].radius * 0.85
                if dx * dx + dy * dy < minDist * minDist {
                    let area = nextDrops[i].radius * nextDrops[i].radius + nextDrops[j].radius * nextDrops[j].radius
                    nextDrops[i].radius = min(8.2, sqrt(area))
                    nextDrops[i].vy = min(240, nextDrops[i].vy + 14)
                    mergedMask[j] = true
                }
            }
        }

        glassDrops = nextDrops.enumerated().compactMap { mergedMask[$0.offset] ? nil : $0.element } + spawnedTrails
    }

    private func advanceBurstsAndRipples(dt: CGFloat) {
        if !bursts.isEmpty {
            var remaining: [BurstParticle] = []
            remaining.reserveCapacity(bursts.count)
            for var b in bursts {
                b.life += dt
                if b.life < b.maxLife {
                    let drag: CGFloat = b.kind == .sweptLeaf ? 0.96 : (b.kind == .snowPuff ? 0.94 : 0.98)
                    let gravity: CGFloat = b.kind == .sweptLeaf ? 140 : (b.kind == .snowPuff ? 240 : 420)
                    b.vx *= drag
                    b.x += b.vx * dt
                    b.y += b.vy * dt
                    b.vy += gravity * dt
                    b.rotation += b.angularVelocity * dt
                    remaining.append(b)
                }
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

    private func relaxHeightfield(_ field: inout [CGFloat], maxSlope: CGFloat, cap: CGFloat) {
        guard field.count >= 3 else { return }
        for idx in 0..<(field.count - 1) {
            let diff = field[idx] - field[idx + 1]
            if abs(diff) > maxSlope {
                let transfer = (abs(diff) - maxSlope) * 0.36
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

    private func relaxSurfaceCap(_ field: inout [CGFloat], surface: WallsFlowColliderSurface, maxSlope: CGFloat) {
        guard field.count >= 3 else { return }
        let denom = CGFloat(max(1, field.count - 1))
        for idx in 0..<(field.count - 1) {
            let u0 = CGFloat(idx) / denom
            let u1 = CGFloat(idx + 1) / denom
            let valid0 = surface.surfaceY(atNormalizedX: u0) != nil
            let valid1 = surface.surfaceY(atNormalizedX: u1) != nil
            if !valid0 { field[idx] = 0; continue }
            if !valid1 { field[idx + 1] = 0; continue }
            let diff = field[idx] - field[idx + 1]
            if abs(diff) > maxSlope {
                let transfer = (abs(diff) - maxSlope) * 0.35
                if diff > 0 {
                    field[idx] -= transfer
                    field[idx + 1] = min(surface.maxCapHeight, field[idx + 1] + transfer)
                } else {
                    field[idx + 1] -= transfer
                    field[idx] = min(surface.maxCapHeight, field[idx] + transfer)
                }
            }
        }
        field[0] *= 0.65
        field[field.count - 1] *= 0.65
    }
}

// MARK: - SwiftUI Four-Season Physics Overlay View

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
                    if !effectivePaused {
                        let brushes = controller.drainBrushes()
                        simulation.step(
                            now: now,
                            size: size,
                            effect: effect,
                            intensity: intensity,
                            colliders: colliders,
                            resetToken: resetToken,
                            pendingBrushes: brushes
                        )
                    }

                    // 1. Surface & bottom accumulation for Autumn & Winter
                    if effect == .winterSnow || effect == .autumnLeaves {
                        for surface in colliders {
                            if let cap = simulation.surfaceCaps[surface.id] {
                                drawSurfaceCap(ctx: &ctx, surface: surface, cap: cap, effect: effect)
                            }
                        }
                        drawBottomDrift(ctx: &ctx, size: size, drift: simulation.bottomDrift, effect: effect)
                    }

                    // 2. Summer window droplets
                    if effect == .summerDrops {
                        for drop in simulation.glassDrops {
                            drawGlassDrop(ctx: &ctx, drop: drop)
                        }
                    }

                    // 3. Spring rain ripples
                    if effect == .springRain {
                        for ripple in simulation.ripples {
                            let fade = Double(max(0, 1.0 - ripple.life / ripple.maxLife))
                            let rect = CGRect(
                                x: ripple.x - ripple.radius,
                                y: ripple.y - ripple.radius * 0.32,
                                width: ripple.radius * 2,
                                height: ripple.radius * 0.64
                            )
                            let color = isLightTheme
                                ? Color(red: 0.25, green: 0.48, blue: 0.68).opacity(fade * 0.42)
                                : Color.white.opacity(fade * 0.48)
                            ctx.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 1.0)
                        }
                    }

                    // 4. Falling particles (Spring rain / Autumn leaves / Winter snow)
                    for p in simulation.particles {
                        switch effect {
                        case .winterSnow:
                            let tint = isLightTheme ? Color(red: 0.96, green: 0.98, blue: 1.0) : Color.white
                            if p.depth > 0.78 {
                                let halo = p.radius * 1.75
                                ctx.fill(
                                    Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo, width: halo * 2, height: halo * 2)),
                                    with: .color(tint.opacity(p.opacity * 0.24))
                                )
                            }
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: p.x - p.radius, y: p.y - p.radius, width: p.radius * 2, height: p.radius * 2)),
                                with: .color(tint.opacity(p.opacity))
                            )
                        case .autumnLeaves:
                            drawMapleLeaf(
                                ctx: &ctx,
                                x: p.x,
                                y: p.y,
                                radius: p.radius,
                                rotation: p.rotation,
                                tilt: p.tilt,
                                variant: p.colorVariant,
                                opacity: p.opacity
                            )
                        case .springRain:
                            var line = Path()
                            line.move(to: CGPoint(x: p.x, y: p.y))
                            line.addLine(to: CGPoint(x: p.x - 3.0, y: p.y + 16 * p.depth + 6))
                            let rainColor = isLightTheme
                                ? Color(red: 0.24, green: 0.46, blue: 0.64).opacity(p.opacity * 0.9)
                                : Color(red: 0.86, green: 0.95, blue: 1.0).opacity(p.opacity)
                            ctx.stroke(line, with: .color(rainColor), lineWidth: p.radius)
                        case .summerDrops, .none:
                            break
                        }
                    }

                    // 5. Ballistic bursts (snow puffs, water splashes, swept leaves)
                    for b in simulation.bursts {
                        let fade = Double(max(0, 1.0 - b.life / b.maxLife))
                        switch b.kind {
                        case .snowPuff:
                            let r = b.radius * (0.65 + 0.35 * CGFloat(fade))
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: r * 2, height: r * 2)),
                                with: .color(.white.opacity(fade * 0.88))
                            )
                        case .waterSplash:
                            let splashColor = isLightTheme
                                ? Color(red: 0.26, green: 0.50, blue: 0.72).opacity(fade * 0.65)
                                : Color.white.opacity(fade * 0.68)
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: b.x - b.radius, y: b.y - b.radius, width: b.radius * 2, height: b.radius * 2)),
                                with: .color(splashColor)
                            )
                        case .sweptLeaf:
                            drawMapleLeaf(
                                ctx: &ctx,
                                x: b.x,
                                y: b.y,
                                radius: b.radius,
                                rotation: b.rotation,
                                tilt: b.rotation * 1.4,
                                variant: b.colorVariant,
                                opacity: fade * 0.90
                            )
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func drawGlassDrop(ctx: inout GraphicsContext, drop: WallsFlowPhysicsSimulation.GlassDrop) {
        let rx = drop.radius
        let ry = drop.radius * (drop.vy > 20 ? 1.24 : 1.05)
        let bodyRect = CGRect(x: drop.x - rx, y: drop.y - ry, width: rx * 2, height: ry * 2)

        // Subtle shadow meniscus below the droplet
        let shadowRect = bodyRect.offsetBy(dx: 0.6, dy: 1.4)
        ctx.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(drop.alpha * 0.18)))

        // Refractive translucent droplet dome
        ctx.fill(
            Path(ellipseIn: bodyRect),
            with: .radialGradient(
                Gradient(colors: [
                    Color.white.opacity(drop.alpha * 0.48),
                    Color(red: 0.76, green: 0.89, blue: 0.98).opacity(drop.alpha * 0.22),
                    Color.white.opacity(drop.alpha * 0.36)
                ]),
                center: CGPoint(x: drop.x - rx * 0.25, y: drop.y - ry * 0.25),
                startRadius: 0,
                endRadius: max(rx, ry) * 1.15
            )
        )

        // Crisp refractive rim & specular pinpoint highlight
        ctx.stroke(Path(ellipseIn: bodyRect), with: .color(.white.opacity(drop.alpha * 0.34)), lineWidth: 0.6)
        if rx > 1.8 {
            let hl = max(0.8, rx * 0.26)
            ctx.fill(
                Path(ellipseIn: CGRect(x: drop.x - rx * 0.42, y: drop.y - ry * 0.45, width: hl * 2, height: hl * 1.6)),
                with: .color(.white.opacity(drop.alpha * 0.85))
            )
        }
    }

    private func autumnLeafColor(_ variant: Int) -> Color {
        switch variant % 4 {
        case 0: return Color(red: 0.88, green: 0.24, blue: 0.18) // Crimson maple
        case 1: return Color(red: 0.94, green: 0.46, blue: 0.16) // Burnt orange
        case 2: return Color(red: 0.96, green: 0.72, blue: 0.20) // Ginkgo gold
        default: return Color(red: 0.74, green: 0.26, blue: 0.16) // Russet autumn
        }
    }

    private func drawMapleLeaf(
        ctx: inout GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        radius: CGFloat,
        rotation: CGFloat,
        tilt: CGFloat,
        variant: Int,
        opacity: Double
    ) {
        let scaleY = 0.38 + 0.62 * abs(cos(tilt))
        var leaf = Path()
        leaf.move(to: CGPoint(x: 0, y: -radius))
        leaf.addQuadCurve(to: CGPoint(x: radius * 0.88, y: -radius * 0.15), control: CGPoint(x: radius * 0.35, y: -radius * 0.65))
        leaf.addQuadCurve(to: CGPoint(x: radius * 0.42, y: radius * 0.65), control: CGPoint(x: radius * 0.78, y: radius * 0.35))
        leaf.addLine(to: CGPoint(x: 0, y: radius * 0.45))
        leaf.addLine(to: CGPoint(x: -radius * 0.42, y: radius * 0.65))
        leaf.addQuadCurve(to: CGPoint(x: -radius * 0.88, y: -radius * 0.15), control: CGPoint(x: -radius * 0.78, y: radius * 0.35))
        leaf.addQuadCurve(to: CGPoint(x: 0, y: -radius), control: CGPoint(x: -radius * 0.35, y: -radius * 0.65))
        leaf.closeSubpath()

        let transform = CGAffineTransform(translationX: x, y: y)
            .rotated(by: rotation)
            .scaledBy(x: 1.0, y: scaleY)
        ctx.fill(leaf.applying(transform), with: .color(autumnLeafColor(variant).opacity(opacity)))
    }

    private func drawBottomDrift(ctx: inout GraphicsContext, size: CGSize, drift: [CGFloat], effect: WallsFlowParticleEffect) {
        guard drift.count >= 2, (drift.max() ?? 0) > 0.2 else { return }
        let stepX = size.width / CGFloat(drift.count - 1)
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height + 2))
        path.addLine(to: CGPoint(x: 0, y: size.height - drift[0]))
        for idx in 1..<drift.count {
            let prev = CGPoint(x: CGFloat(idx - 1) * stepX, y: size.height - drift[idx - 1])
            let curr = CGPoint(x: CGFloat(idx) * stepX, y: size.height - drift[idx])
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height - (drift.last ?? 0)))
        path.addLine(to: CGPoint(x: size.width, y: size.height + 2))
        path.closeSubpath()

        let topColor = effect == .winterSnow
            ? Color.white.opacity(0.96)
            : Color(red: 0.94, green: 0.46, blue: 0.18).opacity(0.88)
        let bottomColor = effect == .winterSnow
            ? Color(red: 0.80, green: 0.89, blue: 0.98).opacity(0.94)
            : Color(red: 0.64, green: 0.20, blue: 0.14).opacity(0.92)

        ctx.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [topColor, bottomColor]),
                startPoint: CGPoint(x: 0, y: size.height - 22),
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )
    }

    /// Renders accumulated snow/leaves following the EXACT physical surface
    /// contour (curved circle arcs, rounded corners, or separated clock digit
    /// caps — breaking cleanly across any gap!).
    private func drawSurfaceCap(
        ctx: inout GraphicsContext,
        surface: WallsFlowColliderSurface,
        cap: [CGFloat],
        effect: WallsFlowParticleEffect
    ) {
        guard cap.count >= 3, (cap.max() ?? 0) > 0.35 else { return }
        let left = surface.rect.minX + surface.insetX
        let right = surface.rect.maxX - surface.insetX
        guard right > left else { return }
        let denom = CGFloat(cap.count - 1)

        // Split into contiguous valid segments (essential for clock digits with `:` gaps!)
        var segments: [[(x: CGFloat, baseY: CGFloat, h: CGFloat)]] = []
        var current: [(x: CGFloat, baseY: CGFloat, h: CGFloat)] = []

        for idx in 0..<cap.count {
            let u = CGFloat(idx) / denom
            if let baseY = surface.surfaceY(atNormalizedX: u), cap[idx] > 0.08 {
                let x = left + u * (right - left)
                current.append((x, baseY + 0.8, cap[idx]))
            } else if !current.isEmpty {
                if current.count >= 2 { segments.append(current) }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= 2 { segments.append(current) }

        let topColor = effect == .winterSnow
            ? Color.white.opacity(0.96)
            : Color(red: 0.95, green: 0.50, blue: 0.18).opacity(0.90)
        let baseColor = effect == .winterSnow
            ? Color(red: 0.84, green: 0.92, blue: 0.99).opacity(0.88)
            : Color(red: 0.70, green: 0.24, blue: 0.15).opacity(0.86)

        for seg in segments {
            guard let first = seg.first, let last = seg.last else { continue }
            var path = Path()
            path.move(to: CGPoint(x: first.x, y: first.baseY))
            // Trace upper accumulated ridge
            for i in seg.indices {
                let pt = CGPoint(x: seg[i].x, y: seg[i].baseY - seg[i].h)
                if i == 0 {
                    path.addLine(to: pt)
                } else {
                    let prev = CGPoint(x: seg[i - 1].x, y: seg[i - 1].baseY - seg[i - 1].h)
                    let mid = CGPoint(x: (prev.x + pt.x) * 0.5, y: (prev.y + pt.y) * 0.5)
                    path.addQuadCurve(to: mid, control: prev)
                }
            }
            path.addLine(to: CGPoint(x: last.x, y: last.baseY - last.h))
            // Trace back along the EXACT physical bottom contour (circle arc / corner curve / digit cap!)
            for i in seg.indices.reversed() {
                path.addLine(to: CGPoint(x: seg[i].x, y: seg[i].baseY))
            }
            path.closeSubpath()

            let minTopY = seg.map { $0.baseY - $0.h }.min() ?? first.baseY
            let maxBaseY = seg.map(\.baseY).max() ?? first.baseY
            ctx.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [topColor, baseColor]),
                    startPoint: CGPoint(x: first.x, y: minTopY),
                    endPoint: CGPoint(x: first.x, y: maxBaseY)
                )
            )
        }
    }
}
