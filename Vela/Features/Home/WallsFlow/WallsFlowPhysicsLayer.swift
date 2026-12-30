//
//  WallsFlowPhysicsLayer.swift
//  Vela
//
//  Real-time 2D physics particle & gradual accumulation overlay with
//  interactive snow-brushing:
//  - Starts at exact 0 accumulation and gradually builds organic layered
//    snowdrifts along the bottom edge and flush on top of solid UI surfaces
//    (search bar, top corner circles, drawer tab — never floating over text).
//  - Moving the mouse cursor (Mac/iPad) or swiping a finger (iPhone/iPad)
//    carves away accumulated snow, launches physically propelled snow-puff
//    particles into the air, and blows nearby falling flakes aside.
//

import SwiftUI

struct WallsFlowColliderSurface: Equatable {
    let id: String
    let rect: CGRect
    let maxCapHeight: CGFloat
    let insetX: CGFloat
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
        maxCapHeight: CGFloat = 7.5,
        insetX: CGFloat = 6
    ) -> some View {
        background {
            GeometryReader { geo in
                let frame = geo.frame(in: .named(coordinateSpaceName))
                Color.clear.preference(
                    key: WallsFlowColliderPreferenceKey.self,
                    value: frame.width > 12 && frame.height > 12
                        ? [WallsFlowColliderSurface(id: id, rect: frame, maxCapHeight: maxCapHeight, insetX: insetX)]
                        : []
                )
            }
        }
    }
}

// MARK: - Pointer / Touch Brush Bridge

final class WallsFlowPhysicsController: @unchecked Sendable {
    struct BrushEvent {
        let point: CGPoint
        let velocity: CGVector
    }

    private let lock = NSLock()
    private var pendingBrushes: [BrushEvent] = []

    func enqueueBrush(at point: CGPoint, velocity: CGVector) {
        lock.lock()
        if pendingBrushes.count >= 24 {
            pendingBrushes.removeFirst(pendingBrushes.count - 23)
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

// MARK: - Stateful Physics Simulation

final class WallsFlowPhysicsSimulation: @unchecked Sendable {
    struct Particle {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var impulseX: CGFloat
        var impulseY: CGFloat
        var radius: CGFloat
        var depth: CGFloat // 0.35 (far) ... 1.0 (near)
        var phase: CGFloat
        var rotation: CGFloat
        var angularVelocity: CGFloat
        var opacity: Double
    }

    struct BurstParticle {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var radius: CGFloat
        var life: CGFloat
        var maxLife: CGFloat
        var isSnowPuff: Bool
    }

    private let bottomBins = 144
    private let surfaceBins = 32

    var particles: [Particle] = []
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
        surfaceCaps.removeAll()
        // True gradual accumulation: start cleanly from exact zero!
        bottomDrift = Array(repeating: 0, count: bottomBins)

        let targetCount = particleCount(for: effect, intensity: intensity)
        particles = (0..<targetCount).map { _ in
            spawnParticle(effect: effect, size: size, anywhereY: true)
        }
    }

    private func particleCount(for effect: WallsFlowParticleEffect, intensity: Double) -> Int {
        let clamped = max(0.2, min(1.0, intensity))
        switch effect {
        case .none: return 0
        case .snow: return Int(48 + clamped * 76)
        case .petals: return Int(26 + clamped * 40)
        case .rain: return Int(55 + clamped * 70)
        case .fireflies: return Int(18 + clamped * 26)
        }
    }

    private func spawnParticle(effect: WallsFlowParticleEffect, size: CGSize, anywhereY: Bool) -> Particle {
        let w = max(1, size.width)
        let h = max(1, size.height)
        let y = anywhereY ? nextUnit() * h : -nextUnit() * 34 - 6
        switch effect {
        case .snow:
            let depth = 0.35 + nextUnit() * 0.65
            let r = 1.0 + depth * 2.5
            return Particle(
                x: nextUnit() * w,
                y: y,
                vx: (nextUnit() - 0.5) * 12,
                vy: (22 + depth * 32 + nextUnit() * 14),
                impulseX: 0,
                impulseY: 0,
                radius: r,
                depth: depth,
                phase: nextUnit() * .pi * 2,
                rotation: 0,
                angularVelocity: 0,
                opacity: 0.32 + Double(depth) * 0.62
            )
        case .petals:
            let depth = 0.45 + nextUnit() * 0.55
            let r = 3.8 + depth * 4.2
            return Particle(
                x: nextUnit() * w,
                y: y,
                vx: 10 + nextUnit() * 16,
                vy: 22 + depth * 24 + nextUnit() * 12,
                impulseX: 0,
                impulseY: 0,
                radius: r,
                depth: depth,
                phase: nextUnit() * .pi * 2,
                rotation: nextUnit() * .pi * 2,
                angularVelocity: (nextUnit() - 0.5) * 2.8,
                opacity: 0.55 + Double(depth) * 0.38
            )
        case .rain:
            return Particle(
                x: nextUnit() * (w + 120) - 60,
                y: y,
                vx: -48 - nextUnit() * 24,
                vy: 420 + nextUnit() * 240,
                impulseX: 0,
                impulseY: 0,
                radius: 1.0 + nextUnit() * 0.6,
                depth: 1.0,
                phase: 0,
                rotation: 0,
                angularVelocity: 0,
                opacity: 0.24 + Double(nextUnit()) * 0.26
            )
        case .fireflies:
            return Particle(
                x: nextUnit() * w,
                y: nextUnit() * h,
                vx: (nextUnit() - 0.5) * 18,
                vy: (nextUnit() - 0.5) * 14,
                impulseX: 0,
                impulseY: 0,
                radius: 2.0 + nextUnit() * 2.6,
                depth: 1.0,
                phase: nextUnit() * .pi * 2,
                rotation: 0,
                angularVelocity: 0,
                opacity: 0.55 + Double(nextUnit()) * 0.40
            )
        case .none:
            return Particle(x: 0, y: 0, vx: 0, vy: 0, impulseX: 0, impulseY: 0, radius: 1, depth: 1, phase: 0, rotation: 0, angularVelocity: 0, opacity: 0)
        }
    }

    /// Interactive brush: sweeps away bottom snowdrift, carves UI element snow
    /// caps, kicks up ballistic snow-puff bursts, and nudges nearby falling flakes.
    func brush(
        at point: CGPoint,
        velocity: CGVector,
        size: CGSize,
        colliders: [WallsFlowColliderSurface],
        effect: WallsFlowParticleEffect
    ) {
        guard size.width > 10, size.height > 10, effect != .none else { return }

        let speed = hypot(velocity.dx, velocity.dy)
        let clampedVx = max(-360, min(360, velocity.dx))
        let clampedVy = max(-260, min(260, velocity.dy))
        let wakeRadius: CGFloat = 68 + min(28, speed * 0.05)

        // 1. Blow nearby falling particles along the cursor/finger wake
        for i in particles.indices {
            let dx = particles[i].x - point.x
            let dy = particles[i].y - point.y
            let distSq = dx * dx + dy * dy
            if distSq < wakeRadius * wakeRadius {
                let dist = max(6, sqrt(distSq))
                let falloff = (1.0 - dist / wakeRadius) * particles[i].depth
                let pushX = clampedVx * 0.42 + (dx / dist) * 58
                let pushY = clampedVy * 0.28 + (dy / dist) * 32 - 18
                particles[i].impulseX = max(-260, min(260, particles[i].impulseX + pushX * falloff))
                particles[i].impulseY = max(-180, min(180, particles[i].impulseY + pushY * falloff))
            }
        }

        guard effect == .snow || effect == .petals else { return }

        let brushRadius: CGFloat = 42 + min(22, speed * 0.04)

        // 2. Sweep accumulated bottom snowdrift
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
                    let removed = min(currentH, max(1.2, currentH * (0.45 + factor * 0.50)))
                    bottomDrift[bin] = max(0, currentH - removed)

                    if removed > 0.4 && nextUnit() < 0.65 {
                        spawnSnowPuff(
                            at: CGPoint(x: binX, y: surfaceY),
                            velocity: CGVector(dx: clampedVx, dy: clampedVy),
                            strength: removed
                        )
                    }
                }
            }
        }

        // 3. Sweep snow caps on top of solid UI elements
        for surface in colliders {
            guard var cap = surfaceCaps[surface.id], cap.count == surfaceBins else { continue }
            let left = surface.rect.minX + surface.insetX
            let right = surface.rect.maxX - surface.insetX
            guard right > left else { continue }
            guard point.x >= left - brushRadius,
                  point.x <= right + brushRadius,
                  abs(point.y - surface.rect.minY) <= brushRadius + surface.maxCapHeight else {
                continue
            }

            let stepX = (right - left) / CGFloat(surfaceBins - 1)
            var modified = false
            for idx in 0..<surfaceBins {
                let currentH = cap[idx]
                guard currentH > 0.15 else { continue }
                let capX = left + CGFloat(idx) * stepX
                let capY = surface.rect.minY - currentH * 0.6
                let dist = hypot(capX - point.x, capY - point.y)
                guard dist <= brushRadius else { continue }
                let factor = max(0, 1.0 - dist / brushRadius)
                let removed = min(currentH, max(1.0, currentH * (0.50 + factor * 0.48)))
                cap[idx] = max(0, currentH - removed)
                modified = true

                if removed > 0.35 && nextUnit() < 0.72 {
                    spawnSnowPuff(
                        at: CGPoint(x: capX, y: capY),
                        velocity: CGVector(dx: clampedVx, dy: clampedVy),
                        strength: removed
                    )
                }
            }
            if modified {
                surfaceCaps[surface.id] = cap
            }
        }
    }

    private func spawnSnowPuff(at point: CGPoint, velocity: CGVector, strength: CGFloat) {
        guard bursts.count < 140 else { return }
        let count = strength > 3.0 ? 2 : 1
        for _ in 0..<count {
            let spreadX = (nextUnit() - 0.5) * 110
            let liftY = -55 - nextUnit() * 95
            bursts.append(
                BurstParticle(
                    x: point.x + (nextUnit() - 0.5) * 6,
                    y: point.y - nextUnit() * 3,
                    vx: velocity.dx * 0.38 + spreadX,
                    vy: min(-25, velocity.dy * 0.22 + liftY),
                    radius: 1.4 + nextUnit() * 2.1,
                    life: 0,
                    maxLife: 0.42 + nextUnit() * 0.36,
                    isSnowPuff: true
                )
            )
        }
    }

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

        // Sync collider cap arrays — start cleanly from 0 so snow accumulates naturally!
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

        // Apply interactive cursor/finger brush strokes
        for event in pendingBrushes {
            brush(at: event.point, velocity: event.velocity, size: size, colliders: colliders, effect: effect)
        }

        // Keep particle count synced with intensity slider
        let desired = particleCount(for: effect, intensity: intensity)
        if particles.count < desired {
            for _ in particles.count..<desired {
                particles.append(spawnParticle(effect: effect, size: size, anywhereY: true))
            }
        } else if particles.count > desired {
            particles.removeLast(particles.count - desired)
        }

        let dt: CGFloat
        if let prev = lastTime {
            dt = CGFloat(max(0.004, min(0.055, now - prev)))
        } else {
            dt = 1.0 / 30.0
        }
        lastTime = now

        let wind = CGFloat(sin(now * 0.42) * 14.0 + cos(now * 1.08) * 6.0)
        let binWidth = size.width / CGFloat(bottomBins)
        let maxBottomHeight: CGFloat = effect == .snow ? 24.0 : 12.0
        let impulseDecay = pow(0.08, Double(dt))

        for i in particles.indices {
            var p = particles[i]
            let prevY = p.y

            // Dampen aerodynamic wake impulse smoothly
            p.impulseX *= CGFloat(impulseDecay)
            p.impulseY *= CGFloat(impulseDecay)

            switch effect {
            case .snow:
                let sway = sin(CGFloat(now) * (1.1 + p.depth * 0.6) + p.phase) * (12.0 + p.depth * 10.0)
                p.x += (p.vx + wind * p.depth + sway + p.impulseX) * dt
                p.y += (p.vy + p.impulseY) * dt
            case .petals:
                let flutter = sin(CGFloat(now) * 2.1 + p.phase) * 24.0
                p.x += (p.vx + wind * 0.85 + flutter + p.impulseX) * dt
                p.y += (p.vy + cos(CGFloat(now) * 1.8 + p.phase) * 8.0 + p.impulseY) * dt
                p.rotation += (p.angularVelocity + p.impulseX * 0.02) * dt
            case .rain:
                p.x += (p.vx + p.impulseX * 0.2) * dt
                p.y += p.vy * dt
            case .fireflies:
                p.vx += sin(CGFloat(now) * 0.9 + p.phase) * 12 * dt
                p.vy += cos(CGFloat(now) * 0.8 + p.phase * 1.3) * 10 * dt
                p.vx = max(-22, min(22, p.vx))
                p.vy = max(-18, min(18, p.vy))
                p.x += (p.vx + p.impulseX * 0.4) * dt
                p.y += (p.vy + p.impulseY * 0.4) * dt
                if p.x < -12 { p.x = size.width + 12 }
                if p.x > size.width + 12 { p.x = -12 }
                if p.y < -12 { p.y = size.height + 12 }
                if p.y > size.height + 12 { p.y = -12 }
                particles[i] = p
                continue
            case .none:
                continue
            }

            // Wrap horizontally
            if p.x < -24 { p.x = size.width + 20 }
            if p.x > size.width + 24 { p.x = -20 }

            // 1. Check collision with solid UI element top surfaces
            var collided = false
            if effect == .snow || effect == .petals || effect == .rain {
                for surface in colliders {
                    let left = surface.rect.minX + surface.insetX
                    let right = surface.rect.maxX - surface.insetX
                    guard right > left, p.x >= left, p.x <= right else { continue }
                    let localRatio = (p.x - left) / (right - left)
                    let capIndex = max(0, min(surfaceBins - 1, Int(localRatio * CGFloat(surfaceBins - 1))))
                    let capHeight = surfaceCaps[surface.id]?[capIndex] ?? 0
                    let hitY = surface.rect.minY - capHeight * 0.65

                    if prevY <= surface.rect.minY + 3, p.y >= hitY, p.y <= surface.rect.minY + 12 {
                        if effect == .rain {
                            spawnRainSplash(at: CGPoint(x: p.x, y: surface.rect.minY))
                            collided = true
                            break
                        } else if nextUnit() < (0.42 * p.depth + 0.14) {
                            if var cap = surfaceCaps[surface.id] {
                                let edgeTaper = sin(localRatio * .pi)
                                let deposit = (effect == .snow ? (0.34 + p.radius * 0.24) : 0.44) * max(0.22, edgeTaper)
                                cap[capIndex] = min(surface.maxCapHeight, cap[capIndex] + deposit)
                                if capIndex > 0 {
                                    cap[capIndex - 1] = min(surface.maxCapHeight, cap[capIndex - 1] + deposit * 0.62)
                                }
                                if capIndex + 1 < surfaceBins {
                                    cap[capIndex + 1] = min(surface.maxCapHeight, cap[capIndex + 1] + deposit * 0.62)
                                }
                                surfaceCaps[surface.id] = cap
                            }
                            collided = true
                            break
                        }
                    }
                }
            }

            if collided {
                particles[i] = spawnParticle(effect: effect, size: size, anywhereY: false)
                continue
            }

            // 2. Check collision with bottom snowdrift / floor
            let bin = max(0, min(bottomBins - 1, Int(p.x / max(1, binWidth))))
            let floorY = size.height - bottomDrift[bin]
            if p.y >= floorY {
                if effect == .snow || effect == .petals {
                    let deposit: CGFloat = effect == .snow ? (0.35 + p.radius * 0.28) : 0.50
                    bottomDrift[bin] = min(maxBottomHeight, bottomDrift[bin] + deposit)
                    if bin > 0 {
                        bottomDrift[bin - 1] = min(maxBottomHeight, bottomDrift[bin - 1] + deposit * 0.68)
                    }
                    if bin + 1 < bottomBins {
                        bottomDrift[bin + 1] = min(maxBottomHeight, bottomDrift[bin + 1] + deposit * 0.68)
                    }
                    if bin > 1 {
                        bottomDrift[bin - 2] = min(maxBottomHeight, bottomDrift[bin - 2] + deposit * 0.30)
                    }
                    if bin + 2 < bottomBins {
                        bottomDrift[bin + 2] = min(maxBottomHeight, bottomDrift[bin + 2] + deposit * 0.30)
                    }
                } else if effect == .rain {
                    spawnRainSplash(at: CGPoint(x: p.x, y: size.height - 2))
                }
                particles[i] = spawnParticle(effect: effect, size: size, anywhereY: false)
            } else {
                particles[i] = p
            }
        }

        // 3. Granular avalanche relaxation (angle of repose) on bottom snowdrift & caps
        if effect == .snow || effect == .petals {
            relaxHeightfield(&bottomDrift, maxSlope: 1.35, cap: maxBottomHeight)
            for surface in colliders {
                if var cap = surfaceCaps[surface.id] {
                    relaxHeightfield(&cap, maxSlope: 1.0, cap: surface.maxCapHeight)
                    cap[0] *= 0.68
                    cap[surfaceBins - 1] *= 0.68
                    surfaceCaps[surface.id] = cap
                }
            }
        }

        // 4. Advance ballistic bursts (snow-puffs from brushing + rain splashes)
        if !bursts.isEmpty {
            var remaining: [BurstParticle] = []
            remaining.reserveCapacity(bursts.count)
            for var b in bursts {
                b.life += dt
                if b.life < b.maxLife {
                    let drag: CGFloat = b.isSnowPuff ? 0.94 : 0.98
                    let gravity: CGFloat = b.isSnowPuff ? 240 : 420
                    b.vx *= drag
                    b.x += b.vx * dt
                    b.y += b.vy * dt
                    b.vy += gravity * dt
                    remaining.append(b)
                }
            }
            bursts = remaining
        }
    }

    private func spawnRainSplash(at point: CGPoint) {
        guard bursts.count < 100 else { return }
        for _ in 0..<2 {
            bursts.append(
                BurstParticle(
                    x: point.x,
                    y: point.y,
                    vx: (nextUnit() - 0.5) * 90,
                    vy: -65 - nextUnit() * 75,
                    radius: 1.2,
                    life: 0,
                    maxLife: 0.22 + nextUnit() * 0.16,
                    isSnowPuff: false
                )
            )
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
}

// MARK: - SwiftUI Physics Overlay View

struct WallsFlowPhysicsOverlay: View {
    let effect: WallsFlowParticleEffect
    let intensity: Double
    let isPaused: Bool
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

                    // 1. Draw accumulated snow/petal caps flush on solid UI element tops
                    if effect == .snow || effect == .petals {
                        for surface in colliders {
                            if let cap = simulation.surfaceCaps[surface.id] {
                                drawSurfaceCap(ctx: &ctx, surface: surface, cap: cap, effect: effect)
                            }
                        }

                        // 2. Draw accumulated bottom snowdrift / petal pile (only where > 0)
                        drawBottomDrift(ctx: &ctx, size: size, drift: simulation.bottomDrift, effect: effect)
                    }

                    // 3. Draw falling particles with subtle depth shading
                    for p in simulation.particles {
                        switch effect {
                        case .snow:
                            if p.depth > 0.78 {
                                let halo = p.radius * 1.75
                                ctx.fill(
                                    Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo, width: halo * 2, height: halo * 2)),
                                    with: .color(.white.opacity(p.opacity * 0.22))
                                )
                            }
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: p.x - p.radius, y: p.y - p.radius, width: p.radius * 2, height: p.radius * 2)),
                                with: .color(.white.opacity(p.opacity))
                            )
                        case .petals:
                            var petal = Path(ellipseIn: CGRect(x: -p.radius, y: -p.radius * 0.55, width: p.radius * 2, height: p.radius * 1.1))
                            petal = petal.applying(CGAffineTransform(translationX: p.x, y: p.y).rotated(by: p.rotation))
                            ctx.fill(petal, with: .color(Color(red: 1.0, green: 0.80, blue: 0.88).opacity(p.opacity)))
                        case .rain:
                            var line = Path()
                            line.move(to: CGPoint(x: p.x, y: p.y))
                            line.addLine(to: CGPoint(x: p.x - 3.5, y: p.y + 18))
                            ctx.stroke(line, with: .color(.white.opacity(p.opacity)), lineWidth: p.radius)
                        case .fireflies:
                            let glow = p.opacity * (0.45 + 0.55 * sin(now * 2.1 + Double(p.phase)))
                            let halo = p.radius * 2.4
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo, width: halo * 2, height: halo * 2)),
                                with: .color(Color(red: 1.0, green: 0.92, blue: 0.55).opacity(glow * 0.28))
                            )
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: p.x - p.radius, y: p.y - p.radius, width: p.radius * 2, height: p.radius * 2)),
                                with: .color(Color(red: 1.0, green: 0.96, blue: 0.72).opacity(glow))
                            )
                        case .none:
                            break
                        }
                    }

                    // 4. Draw brushed snow-puff bursts & rain impact splashes
                    for b in simulation.bursts {
                        let fade = Double(max(0, 1.0 - b.life / b.maxLife))
                        let color: Color = b.isSnowPuff
                            ? (effect == .petals
                                ? Color(red: 1.0, green: 0.82, blue: 0.90).opacity(fade * 0.82)
                                : Color.white.opacity(fade * 0.86))
                            : Color.white.opacity(fade * 0.55)
                        let r = b.radius * (b.isSnowPuff ? (0.65 + 0.35 * CGFloat(fade)) : 1.0)
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: r * 2, height: r * 2)),
                            with: .color(color)
                        )
                    }
                }
            }
            .allowsHitTesting(false)
        }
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

        let topColor = effect == .snow
            ? Color.white.opacity(0.95)
            : Color(red: 1.0, green: 0.84, blue: 0.90).opacity(0.88)
        let bottomColor = effect == .snow
            ? Color(red: 0.80, green: 0.89, blue: 0.98).opacity(0.94)
            : Color(red: 0.92, green: 0.64, blue: 0.76).opacity(0.92)

        ctx.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [topColor, bottomColor]),
                startPoint: CGPoint(x: 0, y: size.height - 22),
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )
    }

    private func drawSurfaceCap(
        ctx: inout GraphicsContext,
        surface: WallsFlowColliderSurface,
        cap: [CGFloat],
        effect: WallsFlowParticleEffect
    ) {
        guard cap.count >= 3 else { return }
        let maxH = cap.max() ?? 0
        guard maxH > 0.35 else { return }

        let left = surface.rect.minX + surface.insetX
        let right = surface.rect.maxX - surface.insetX
        guard right > left else { return }
        let stepX = (right - left) / CGFloat(cap.count - 1)
        let baseY = surface.rect.minY + 1.0

        var path = Path()
        path.move(to: CGPoint(x: left, y: baseY))
        for idx in 0..<cap.count {
            let x = left + CGFloat(idx) * stepX
            let y = baseY - cap[idx]
            if idx == 0 {
                path.addLine(to: CGPoint(x: x, y: y))
            } else {
                let prevX = left + CGFloat(idx - 1) * stepX
                let prevY = baseY - cap[idx - 1]
                let mid = CGPoint(x: (prevX + x) * 0.5, y: (prevY + y) * 0.5)
                path.addQuadCurve(to: mid, control: CGPoint(x: prevX, y: prevY))
            }
        }
        path.addLine(to: CGPoint(x: right, y: baseY))
        path.closeSubpath()

        let topColor = effect == .snow
            ? Color.white.opacity(0.95)
            : Color(red: 1.0, green: 0.85, blue: 0.91).opacity(0.88)
        let baseColor = effect == .snow
            ? Color(red: 0.84, green: 0.92, blue: 0.99).opacity(0.86)
            : Color(red: 0.94, green: 0.68, blue: 0.78).opacity(0.82)
        ctx.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [topColor, baseColor]),
                startPoint: CGPoint(x: left, y: baseY - maxH),
                endPoint: CGPoint(x: left, y: baseY)
            )
        )
    }
}
