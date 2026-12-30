//
//  WallsFlowPhysicsLayer.swift
//  Vela
//
//  Real-time 2D physics particle & surface accumulation overlay:
//  - Winter Snow: wind-drifted flakes that physically deposit into a granular
//    heightfield snowdrift along the bottom edge (with angle-of-repose
//    avalanche smoothing) AND accumulate organic snow caps on top of real UI
//    elements (clock, search bar, circular corner icons, right drawer tab).
//  - Sakura Petals: fluttering, rotating petals that settle and pile up softly
//    along the bottom edge and on top of the search bar.
//  - Rain: angled rain streaks that spawn ballistic splash droplets on impact
//    with the bottom edge and UI element tops.
//  - Fireflies: warm glowing wandering particles.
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

// MARK: - Stateful Physics Simulation

final class WallsFlowPhysicsSimulation: @unchecked Sendable {
    struct Particle {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var radius: CGFloat
        var phase: CGFloat
        var rotation: CGFloat
        var angularVelocity: CGFloat
        var opacity: Double
    }

    struct Splash {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var life: CGFloat
        var maxLife: CGFloat
    }

    private let bottomBins = 128
    private let surfaceBins = 28

    var particles: [Particle] = []
    var splashes: [Splash] = []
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
        splashes.removeAll()
        surfaceCaps.removeAll()

        // Seed a delicate initial organic snow/petal dusting at the very bottom
        // so accumulation looks alive right away and visibly grows as flakes land.
        bottomDrift = (0..<bottomBins).map { idx in
            guard effect == .snow || effect == .petals else { return 0 }
            let n = CGFloat(idx) / CGFloat(max(1, bottomBins - 1))
            let wave = sin(n * .pi * 9.0) * 1.4 + cos(n * .pi * 17.0) * 0.9
            let base: CGFloat = effect == .snow ? 4.2 : 2.2
            return max(1.0, base + wave)
        }

        let targetCount = particleCount(for: effect, intensity: intensity)
        particles = (0..<targetCount).map { _ in
            spawnParticle(effect: effect, size: size, anywhereY: true)
        }
    }

    private func particleCount(for effect: WallsFlowParticleEffect, intensity: Double) -> Int {
        let clamped = max(0.2, min(1.0, intensity))
        switch effect {
        case .none: return 0
        case .snow: return Int(40 + clamped * 65)
        case .petals: return Int(24 + clamped * 36)
        case .rain: return Int(55 + clamped * 70)
        case .fireflies: return Int(18 + clamped * 26)
        }
    }

    private func spawnParticle(effect: WallsFlowParticleEffect, size: CGSize, anywhereY: Bool) -> Particle {
        let w = max(1, size.width)
        let h = max(1, size.height)
        let y = anywhereY ? nextUnit() * h : -nextUnit() * 36 - 6
        switch effect {
        case .snow:
            let r = 1.3 + nextUnit() * 2.8
            return Particle(
                x: nextUnit() * w,
                y: y,
                vx: (nextUnit() - 0.5) * 14,
                vy: 26 + r * 14 + nextUnit() * 18,
                radius: r,
                phase: nextUnit() * .pi * 2,
                rotation: 0,
                angularVelocity: 0,
                opacity: 0.45 + Double(nextUnit()) * 0.50
            )
        case .petals:
            let r = 4.2 + nextUnit() * 4.2
            return Particle(
                x: nextUnit() * w,
                y: y,
                vx: 10 + nextUnit() * 18,
                vy: 24 + nextUnit() * 28,
                radius: r,
                phase: nextUnit() * .pi * 2,
                rotation: nextUnit() * .pi * 2,
                angularVelocity: (nextUnit() - 0.5) * 2.8,
                opacity: 0.62 + Double(nextUnit()) * 0.32
            )
        case .rain:
            return Particle(
                x: nextUnit() * (w + 120) - 60,
                y: y,
                vx: -48 - nextUnit() * 24,
                vy: 420 + nextUnit() * 240,
                radius: 1.0 + nextUnit() * 0.6,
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
                radius: 2.0 + nextUnit() * 2.6,
                phase: nextUnit() * .pi * 2,
                rotation: 0,
                angularVelocity: 0,
                opacity: 0.55 + Double(nextUnit()) * 0.40
            )
        case .none:
            return Particle(x: 0, y: 0, vx: 0, vy: 0, radius: 1, phase: 0, rotation: 0, angularVelocity: 0, opacity: 0)
        }
    }

    func step(
        now: TimeInterval,
        size: CGSize,
        effect: WallsFlowParticleEffect,
        intensity: Double,
        colliders: [WallsFlowColliderSurface],
        resetToken: Int
    ) {
        guard size.width > 10, size.height > 10, effect != .none else { return }

        let sizeChanged = abs(size.width - lastSize.width) > 24 || abs(size.height - lastSize.height) > 24
        if effect != lastEffect || sizeChanged || resetToken != lastResetToken || bottomDrift.count != bottomBins {
            lastResetToken = resetToken
            lastTime = now
            reset(for: effect, size: size, intensity: intensity)
        }

        // Sync collider cap arrays & seed delicate initial snow lip on top of surfaces
        var activeIds = Set<String>()
        for surface in colliders {
            activeIds.insert(surface.id)
            if surfaceCaps[surface.id] == nil {
                if effect == .snow {
                    surfaceCaps[surface.id] = (0..<surfaceBins).map { idx in
                        let t = CGFloat(idx) / CGFloat(max(1, surfaceBins - 1))
                        let edgeTaper = sin(t * .pi)
                        let ripple = 0.65 + 0.35 * sin(t * .pi * 5.0 + CGFloat(surface.id.count))
                        return min(surface.maxCapHeight * 0.48, edgeTaper * ripple * 3.4)
                    }
                } else {
                    surfaceCaps[surface.id] = Array(repeating: 0, count: surfaceBins)
                }
            }
        }
        for key in surfaceCaps.keys where !activeIds.contains(key) {
            surfaceCaps.removeValue(forKey: key)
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

        let wind = CGFloat(sin(now * 0.45) * 16.0 + cos(now * 1.15) * 7.0)
        let binWidth = size.width / CGFloat(bottomBins)
        let maxBottomHeight: CGFloat = effect == .snow ? 22.0 : 12.0

        for i in particles.indices {
            var p = particles[i]
            let prevY = p.y

            switch effect {
            case .snow:
                let sway = sin(CGFloat(now) * 1.4 + p.phase) * 18.0
                p.x += (p.vx + wind + sway) * dt
                p.y += p.vy * dt
            case .petals:
                let flutter = sin(CGFloat(now) * 2.2 + p.phase) * 26.0
                p.x += (p.vx + wind * 0.9 + flutter) * dt
                p.y += (p.vy + cos(CGFloat(now) * 1.8 + p.phase) * 8.0) * dt
                p.rotation += p.angularVelocity * dt
            case .rain:
                p.x += p.vx * dt
                p.y += p.vy * dt
            case .fireflies:
                p.vx += sin(CGFloat(now) * 0.9 + p.phase) * 12 * dt
                p.vy += cos(CGFloat(now) * 0.8 + p.phase * 1.3) * 10 * dt
                p.vx = max(-22, min(22, p.vx))
                p.vy = max(-18, min(18, p.vy))
                p.x += p.vx * dt
                p.y += p.vy * dt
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

            // 1. Check collision with UI element top surfaces
            var collided = false
            if effect == .snow || effect == .petals || effect == .rain {
                for surface in colliders {
                    let left = surface.rect.minX + surface.insetX
                    let right = surface.rect.maxX - surface.insetX
                    guard right > left, p.x >= left, p.x <= right else { continue }
                    let localRatio = (p.x - left) / (right - left)
                    let capIndex = max(0, min(surfaceBins - 1, Int(localRatio * CGFloat(surfaceBins - 1))))
                    let capHeight = surfaceCaps[surface.id]?[capIndex] ?? 0
                    let hitY = surface.rect.minY - capHeight * 0.55

                    if prevY <= surface.rect.minY + 4, p.y >= hitY, p.y <= surface.rect.minY + 14 {
                        if effect == .rain {
                            spawnSplash(at: CGPoint(x: p.x, y: surface.rect.minY))
                            collided = true
                            break
                        } else if nextUnit() < 0.34 {
                            // Physically deposit snow/petal volume on top of the element
                            if var cap = surfaceCaps[surface.id] {
                                let edgeTaper = sin(localRatio * .pi)
                                let deposit = (effect == .snow ? p.radius * 0.36 : 0.45) * max(0.25, edgeTaper)
                                cap[capIndex] = min(surface.maxCapHeight, cap[capIndex] + deposit)
                                if capIndex > 0 {
                                    cap[capIndex - 1] = min(surface.maxCapHeight, cap[capIndex - 1] + deposit * 0.55)
                                }
                                if capIndex + 1 < surfaceBins {
                                    cap[capIndex + 1] = min(surface.maxCapHeight, cap[capIndex + 1] + deposit * 0.55)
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
                    let deposit: CGFloat = effect == .snow ? p.radius * 0.42 : 0.55
                    bottomDrift[bin] = min(maxBottomHeight, bottomDrift[bin] + deposit)
                    if bin > 0 {
                        bottomDrift[bin - 1] = min(maxBottomHeight, bottomDrift[bin - 1] + deposit * 0.6)
                    }
                    if bin + 1 < bottomBins {
                        bottomDrift[bin + 1] = min(maxBottomHeight, bottomDrift[bin + 1] + deposit * 0.6)
                    }
                } else if effect == .rain {
                    spawnSplash(at: CGPoint(x: p.x, y: size.height - 2))
                }
                particles[i] = spawnParticle(effect: effect, size: size, anywhereY: false)
            } else {
                particles[i] = p
            }
        }

        // 3. Granular avalanche relaxation (angle of repose) on bottom snowdrift & caps
        if effect == .snow || effect == .petals {
            relaxHeightfield(&bottomDrift, maxSlope: 1.55, cap: maxBottomHeight)
            for surface in colliders {
                if var cap = surfaceCaps[surface.id] {
                    relaxHeightfield(&cap, maxSlope: 1.15, cap: surface.maxCapHeight)
                    // Keep edges naturally tapered
                    cap[0] *= 0.72
                    cap[surfaceBins - 1] *= 0.72
                    surfaceCaps[surface.id] = cap
                }
            }
        }

        // 4. Advance ballistic rain splashes
        if !splashes.isEmpty {
            var remaining: [Splash] = []
            remaining.reserveCapacity(splashes.count)
            for var s in splashes {
                s.life += dt
                if s.life < s.maxLife {
                    s.x += s.vx * dt
                    s.y += s.vy * dt
                    s.vy += 420 * dt
                    remaining.append(s)
                }
            }
            splashes = remaining
        }
    }

    private func spawnSplash(at point: CGPoint) {
        guard splashes.count < 80 else { return }
        for _ in 0..<2 {
            splashes.append(
                Splash(
                    x: point.x,
                    y: point.y,
                    vx: (nextUnit() - 0.5) * 90,
                    vy: -65 - nextUnit() * 75,
                    life: 0,
                    maxLife: 0.22 + nextUnit() * 0.16
                )
            )
        }
    }

    private func relaxHeightfield(_ field: inout [CGFloat], maxSlope: CGFloat, cap: CGFloat) {
        guard field.count >= 3 else { return }
        for idx in 0..<(field.count - 1) {
            let diff = field[idx] - field[idx + 1]
            if abs(diff) > maxSlope {
                let transfer = (abs(diff) - maxSlope) * 0.35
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
                        simulation.step(
                            now: now,
                            size: size,
                            effect: effect,
                            intensity: intensity,
                            colliders: colliders,
                            resetToken: resetToken
                        )
                    }

                    // 1. Draw accumulated snow/petal caps on UI element tops
                    if effect == .snow || effect == .petals {
                        for surface in colliders {
                            if let cap = simulation.surfaceCaps[surface.id] {
                                drawSurfaceCap(ctx: &ctx, surface: surface, cap: cap, effect: effect)
                            }
                        }

                        // 2. Draw accumulated bottom snowdrift / petal pile
                        drawBottomDrift(ctx: &ctx, size: size, drift: simulation.bottomDrift, effect: effect)
                    }

                    // 3. Draw falling particles
                    for p in simulation.particles {
                        switch effect {
                        case .snow:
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

                    // 4. Draw rain impact splashes
                    if effect == .rain {
                        for s in simulation.splashes {
                            let alpha = Double(max(0, 1.0 - s.life / s.maxLife)) * 0.55
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: s.x - 1.2, y: s.y - 1.2, width: 2.4, height: 2.4)),
                                with: .color(.white.opacity(alpha))
                            )
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func drawBottomDrift(ctx: inout GraphicsContext, size: CGSize, drift: [CGFloat], effect: WallsFlowParticleEffect) {
        guard drift.count >= 2 else { return }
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
            ? Color(red: 0.84, green: 0.91, blue: 0.98).opacity(0.96)
            : Color(red: 0.92, green: 0.64, blue: 0.76).opacity(0.92)

        ctx.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [topColor, bottomColor]),
                startPoint: CGPoint(x: 0, y: size.height - 20),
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
        guard maxH > 0.6 else { return }

        let left = surface.rect.minX + surface.insetX
        let right = surface.rect.maxX - surface.insetX
        guard right > left else { return }
        let stepX = (right - left) / CGFloat(cap.count - 1)
        let baseY = surface.rect.minY + 1.5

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

        let fillColor = effect == .snow
            ? Color.white.opacity(0.92)
            : Color(red: 1.0, green: 0.84, blue: 0.90).opacity(0.84)
        ctx.fill(path, with: .color(fillColor))
    }
}
