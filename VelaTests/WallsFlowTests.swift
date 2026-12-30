//
//  WallsFlowTests.swift
//  VelaTests
//
//  Verifies WallsFlow persistence, legacy migrations, 4-season physics with
//  exact contour surface fitting (circle domes + clock digit caps), interactive
//  brushing/wiping, Pomodoro study history & analytics, Content-Disposition
//  parsing, and Cloud Gaming high-performance host detection.
//

import CoreGraphics
import XCTest
@testable import Vela

@MainActor
final class WallsFlowTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "org.vela.tests.wallsflow.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testDefaultsAndPersistenceAcrossReload() {
        let store = WallsFlowStore(defaults: defaults)
        XCTAssertTrue(store.preferences.useWallsFlowHome)
        XCTAssertEqual(WallsFlowWallpaperKind.builtInScenes, [.mistyForest])
        XCTAssertEqual(store.preferences.wallpaper, .mistyForest)
        XCTAssertEqual(store.preferences.wallpaperScaleMode, .smartFit)
        XCTAssertEqual(store.preferences.appearanceMode, .followApp)
        XCTAssertEqual(store.preferences.glassPalette, .tide)
        XCTAssertEqual(store.preferences.particleEffect, .winterSnow)
        XCTAssertTrue(store.preferences.showsPomodoroDial)
        XCTAssertTrue(store.preferences.showsMusicButton)
        XCTAssertTrue(store.preferences.showsNotesButton)
        XCTAssertTrue(store.preferences.showsBookmarkButton)
        XCTAssertEqual(
            WallsFlowWallpaperKind.downloadMoreURL.absoluteString,
            "https://wallsflow.com/?utm_source=wallsflow_extension&utm_medium=referral&utm_campaign=newtab&utm_content=download_more"
        )

        store.preferences.wallpaperScaleMode = .fit
        store.preferences.appearanceMode = .light
        store.preferences.glassPalette = .ember
        store.preferences.particleEffect = .autumnLeaves
        store.preferences.showsMusicButton = false
        store.preferences.showsNotesButton = true
        store.preferences.showsBookmarkButton = false
        store.preferences.dimOpacity = 0.35
        store.preferences.blurRadius = 8
        store.preferences.weatherCity = "武汉"
        store.preferences.dailyMessage = "保持专注，稳步前行"
        store.preferences.quickNote = "测试便签内容"

        let reloaded = WallsFlowStore(defaults: defaults)
        XCTAssertEqual(reloaded.preferences.wallpaper, .mistyForest)
        XCTAssertEqual(reloaded.preferences.wallpaperScaleMode, .fit)
        XCTAssertEqual(reloaded.preferences.appearanceMode, .light)
        XCTAssertEqual(reloaded.preferences.glassPalette, .ember)
        XCTAssertEqual(reloaded.preferences.particleEffect, .autumnLeaves)
        XCTAssertFalse(reloaded.preferences.showsMusicButton)
        XCTAssertTrue(reloaded.preferences.showsNotesButton)
        XCTAssertFalse(reloaded.preferences.showsBookmarkButton)
        XCTAssertEqual(reloaded.preferences.dimOpacity, 0.35, accuracy: 0.001)
        XCTAssertEqual(reloaded.preferences.blurRadius, 8, accuracy: 0.001)
        XCTAssertEqual(reloaded.preferences.weatherCity, "武汉")
        XCTAssertEqual(reloaded.preferences.dailyMessage, "保持专注，稳步前行")
        XCTAssertEqual(reloaded.preferences.quickNote, "测试便签内容")
    }

    func testLegacySceneAndParticleEffectsMigrateToFourSeasons() throws {
        let legacySnow = #"{"wallpaper":"blackHole","particleEffect":"snow","showsTopCornerTools":false}"#
        let d1 = try JSONDecoder().decode(WallsFlowPreferences.self, from: Data(legacySnow.utf8))
        XCTAssertEqual(d1.wallpaper, .mistyForest)
        XCTAssertEqual(d1.particleEffect, .winterSnow)
        XCTAssertFalse(d1.showsMusicButton)
        XCTAssertFalse(d1.showsNotesButton)
        XCTAssertFalse(d1.showsBookmarkButton)

        let legacyPetals = #"{"particleEffect":"petals"}"#
        let d2 = try JSONDecoder().decode(WallsFlowPreferences.self, from: Data(legacyPetals.utf8))
        XCTAssertEqual(d2.particleEffect, .autumnLeaves)

        let legacyFireflies = #"{"particleEffect":"fireflies"}"#
        let d3 = try JSONDecoder().decode(WallsFlowPreferences.self, from: Data(legacyFireflies.utf8))
        XCTAssertEqual(d3.particleEffect, .none)

        let legacyRain = #"{"particleEffect":"rain"}"#
        let d4 = try JSONDecoder().decode(WallsFlowPreferences.self, from: Data(legacyRain.utf8))
        XCTAssertEqual(d4.particleEffect, .springRain)
    }

    func testGeometryAwareColliderSurfaceContoursFitCirclesAndClockDigits() {
        // Circle dome: center top is highest (lowest Y), sides curve downward
        let circleSurface = WallsFlowColliderSurface(
            id: "top-music",
            rect: CGRect(x: 20, y: 20, width: 36, height: 36),
            shape: .circle,
            maxCapHeight: 5.5,
            insetX: 2
        )
        let topMid = circleSurface.surfaceY(atNormalizedX: 0.5)
        let sideY = circleSurface.surfaceY(atNormalizedX: 0.15)
        XCTAssertNotNil(topMid)
        XCTAssertNotNil(sideY)
        XCTAssertLessThan(topMid!, sideY!) // Curved dome drops lower on the sides

        // Clock digits: spans skip the ":" colon so snow never floats across the gap
        let spans = WallsFlowColliderSurface.clockGlyphSpans(for: "19:25")
        XCTAssertEqual(spans.count, 4)
        let clockSurface = WallsFlowColliderSurface(
            id: "clock-digits",
            rect: CGRect(x: 300, y: 100, width: 240, height: 96),
            shape: .clockDigits(capTopRatio: 0.165, glyphSpans: spans),
            maxCapHeight: 5.5,
            insetX: 6
        )
        XCTAssertNil(clockSurface.surfaceY(atNormalizedX: 0.50)) // Center ":" gap has no surface!
        let digitCapY = clockSurface.surfaceY(atNormalizedX: 0.12)
        XCTAssertNotNil(digitCapY)
        XCTAssertGreaterThan(digitCapY!, 112.0) // Shifted down from frame.minY (100) onto numeral cap!
    }

    func testFourSeasonPhysicsGradualSnowAndBrushingAndSummerDropsWiping() {
        let sim = WallsFlowPhysicsSimulation()
        let size = CGSize(width: 1024, height: 768)
        let searchBar = WallsFlowColliderSurface(
            id: "search-bar",
            rect: CGRect(x: 252, y: 360, width: 520, height: 44),
            shape: .roundedRect(cornerRadius: 13),
            maxCapHeight: 7.5,
            insetX: 6
        )

        // 1. Winter Snow starts at exact 0, accumulates gradually, and brushes cleanly
        sim.reset(for: .winterSnow, size: size, intensity: 0.9)
        XCTAssertEqual(sim.bottomDrift.reduce(0, +), 0, accuracy: 0.0001)

        var now: TimeInterval = 1000
        for _ in 0..<300 {
            now += 1.0 / 30.0
            sim.step(now: now, size: size, effect: .winterSnow, intensity: 0.95, colliders: [searchBar], resetToken: 0)
        }

        let accumulatedBottom = sim.bottomDrift.reduce(0, +)
        XCTAssertGreaterThan(accumulatedBottom, 10.0)
        XCTAssertGreaterThan(sim.surfaceCaps["search-bar"]?.max() ?? 0, 0.5)

        let peakIndex = sim.bottomDrift.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
        let peakX = (CGFloat(peakIndex) + 0.5) * (size.width / CGFloat(sim.bottomDrift.count))
        let beforePeak = sim.bottomDrift[peakIndex]
        sim.brush(
            at: CGPoint(x: peakX, y: size.height - 2),
            velocity: CGVector(dx: 240, dy: -60),
            size: size,
            colliders: [searchBar],
            effect: .winterSnow
        )
        XCTAssertLessThan(sim.bottomDrift[peakIndex], beforePeak)
        XCTAssertFalse(sim.bursts.isEmpty)

        // 2. Summer Glass Drops populate and wipe cleanly on pointer swipe
        sim.reset(for: .summerDrops, size: size, intensity: 0.8)
        XCTAssertGreaterThan(sim.glassDrops.count, 30)
        let targetDrop = sim.glassDrops[0]
        let countBeforeWipe = sim.glassDrops.count
        sim.brush(
            at: CGPoint(x: targetDrop.x, y: targetDrop.y),
            velocity: CGVector(dx: 260, dy: 40),
            size: size,
            colliders: [],
            effect: .summerDrops
        )
        XCTAssertLessThan(sim.glassDrops.count, countBeforeWipe)
    }

    func testStudyHistoryLoggingAndAnalytics() {
        let store = WallsFlowStore(defaults: defaults)
        XCTAssertEqual(store.todayFocusMinutes, 0)
        XCTAssertEqual(store.currentStudyStreakDays, 0)

        let now = Date()
        store.recordFocusSession(
            WallsFlowFocusSessionRecord(
                startedAt: now.addingTimeInterval(-1500),
                completedAt: now,
                durationMinutes: 25,
                presetName: "专注",
                taskTitle: "复习算法",
                isFocusSession: true
            )
        )
        store.recordFocusSession(
            WallsFlowFocusSessionRecord(
                startedAt: now.addingTimeInterval(-300),
                completedAt: now,
                durationMinutes: 5,
                presetName: "短休",
                taskTitle: "",
                isFocusSession: false
            )
        )

        XCTAssertEqual(store.preferences.focusHistory.count, 2)
        XCTAssertEqual(store.todayFocusMinutes, 25)
        XCTAssertEqual(store.weekFocusMinutes, 25)
        XCTAssertEqual(store.currentStudyStreakDays, 1)
        XCTAssertEqual(store.last7DaysStudyBuckets().count, 7)

        let reloaded = WallsFlowStore(defaults: defaults)
        XCTAssertEqual(reloaded.todayFocusMinutes, 25)
        XCTAssertEqual(reloaded.preferences.focusHistory.first?.presetName, "短休")
    }

    func testTodoCRUDAndClearCompleted() {
        let store = WallsFlowStore(defaults: defaults)
        store.addTodo("   ")
        XCTAssertTrue(store.preferences.todos.isEmpty)

        store.addTodo("阅读论文")
        store.addTodo("整理书签")
        XCTAssertEqual(store.preferences.todos.count, 2)

        let firstId = store.preferences.todos[0].id
        store.toggleTodo(id: firstId)
        store.clearCompletedTodos()
        XCTAssertEqual(store.preferences.todos.count, 1)
        XCTAssertEqual(store.preferences.todos[0].text, "阅读论文")
    }

    func testContentDispositionAttachmentParsing() {
        let plain = BrowserWebCoordinator.parseContentDispositionHeader("attachment; filename=\"wallpaper-2416.mp4\"")
        XCTAssertTrue(plain.isAttachment)
        XCTAssertEqual(plain.filename, "wallpaper-2416.mp4")

        let rfc5987 = BrowserWebCoordinator.parseContentDispositionHeader(
            "attachment; filename=\"fallback.mp4\"; filename*=UTF-8''%E6%99%A8%E9%9B%BE.mp4"
        )
        XCTAssertTrue(rfc5987.isAttachment)
        XCTAssertEqual(rfc5987.filename, "晨雾.mp4")

        let inline = BrowserWebCoordinator.parseContentDispositionHeader("inline; filename=\"preview.mp4\"")
        XCTAssertFalse(inline.isAttachment)
        XCTAssertNil(inline.filename)
    }

    func testHighPerformanceCloudGamingModeAndWebRTCDefault() {
        let settings = SettingsService(defaults: defaults)
        XCTAssertFalse(settings.webRTCProtectionEnabled)
        XCTAssertTrue(settings.isHighPerformanceSite(host: "ys.mihoyo.com"))
        XCTAssertTrue(settings.isHighPerformanceSite(host: "sub.cg.mihoyo.com"))
        XCTAssertFalse(settings.isHighPerformanceSite(host: "example.com"))

        settings.setHighPerformanceSite(true, host: "example.com")
        XCTAssertTrue(settings.isHighPerformanceSite(host: "example.com"))

        settings.setHighPerformanceSite(false, host: "ys.mihoyo.com")
        XCTAssertFalse(settings.isHighPerformanceSite(host: "ys.mihoyo.com"))
    }
}
