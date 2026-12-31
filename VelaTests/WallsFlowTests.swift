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
import UIKit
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

        // 2. Summer Glass Drops populate, wipe cleanly on pointer swipe, and create mist wipe trails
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
        XCTAssertFalse(sim.mistWipes.isEmpty)
    }

    func testCoreTextSampledClockContourAndSidebarSnowplowPreserveExistingSnow() {
        // 1. CoreText real glyph contour skips ":" colon and captures real digit caps
        let offsets = WallsFlowColliderSurface.sampledClockContour(
            for: "19:25",
            fontSize: 88,
            samples: 96
        )
        XCTAssertEqual(offsets.count, 96)
        let clockSurface = WallsFlowColliderSurface(
            id: "clock-digits",
            rect: CGRect(x: 300, y: 100, width: 260, height: 105),
            shape: .sampledContour(topOffsets: offsets),
            maxCapHeight: 5.5,
            insetX: 6
        )
        XCTAssertNil(clockSurface.surfaceY(atNormalizedX: 0.50)) // Colon gap has no shelf
        let digit9Y = clockSurface.surfaceY(atNormalizedX: 0.34)
        XCTAssertNotNil(digit9Y)
        XCTAssertGreaterThan(digit9Y!, 100)
        XCTAssertLessThan(digit9Y!, 180)

        // 2. Sidebar snowplow sweeps occupied right zone leftward WITHOUT resetting existing snow
        let sim = WallsFlowPhysicsSimulation()
        let size = CGSize(width: 1024, height: 768)
        sim.reset(for: .winterSnow, size: size, intensity: 0.9)
        for i in sim.bottomDrift.indices {
            sim.bottomDrift[i] = 10.0
        }
        let farLeftBefore = sim.bottomDrift[10]

        // Animate sidebar advancing from right edge to x = 680 in 4 frames
        var prevRect: CGRect? = nil
        for stepX in [940.0, 860.0, 770.0, 680.0] {
            let curr = CGRect(x: stepX, y: 12, width: 332, height: 744)
            sim.applySidebarPlow(previousRect: prevRect, currentRect: curr, size: size, effect: .winterSnow)
            prevRect = curr
        }

        // Far-left snow outside the sidebar zone remains intact (not wiped/reset!)
        XCTAssertEqual(sim.bottomDrift[10], farLeftBefore, accuracy: 0.001)
        // Occupied right floor zone under sidebar is swept clear
        let binWidth = size.width / CGFloat(sim.bottomDrift.count)
        let insideBin = Int(800.0 / binWidth)
        XCTAssertEqual(sim.bottomDrift[insideBin], 0, accuracy: 0.01)
        // Snow immediately to the left of the sidebar leading edge (x = 680) heaped higher than 10pt!
        let ridgeBin = max(0, Int(680.0 / binWidth) - 2)
        XCTAssertGreaterThan(sim.bottomDrift[ridgeBin], 14.0)
        XCTAssertFalse(sim.bursts.isEmpty)
    }

    func testAutumnSettlesIndividualLeavesAndBookmarksHideOnWallsFlowHome() {
        let sim = WallsFlowPhysicsSimulation()
        let size = CGSize(width: 1024, height: 768)
        sim.reset(for: .autumnLeaves, size: size, intensity: 0.9)

        var now: TimeInterval = 500
        for _ in 0..<240 {
            now += 1.0 / 30.0
            sim.step(now: now, size: size, effect: .autumnLeaves, intensity: 0.9, colliders: [], resetToken: 0)
        }
        XCTAssertFalse(sim.settledLeaves.isEmpty)
        // Autumn uses individual leaves rather than painting bottomDrift paste
        XCTAssertEqual(sim.bottomDrift.reduce(0, +), 0, accuracy: 0.001)

        // Top bookmarks bar hides only when actually displaying the WallsFlow homepage
        XCTAssertTrue(
            BookmarksBarView.shouldHideForHomeSurface(
                isHomeSurface: true,
                usesCustomHome: false,
                usesWallsFlowHome: true
            )
        )
        XCTAssertFalse(
            BookmarksBarView.shouldHideForHomeSurface(
                isHomeSurface: false,
                usesCustomHome: false,
                usesWallsFlowHome: true
            )
        )
        XCTAssertFalse(
            BookmarksBarView.shouldHideForHomeSurface(
                isHomeSurface: true,
                usesCustomHome: false,
                usesWallsFlowHome: false
            )
        )
        XCTAssertFalse(
            BookmarksBarView.shouldHideForHomeSurface(
                isHomeSurface: true,
                usesCustomHome: true,
                usesWallsFlowHome: true
            )
        )

        // Regression check: fullscreen bridge touch listeners must remain passive so web scrolling never stalls
        XCTAssertTrue(WebPageScripts.fullscreenBridge.contains("passive: true"))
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

    func testMultiNoteQuickNotesCRUDPinningAndLegacyMigration() throws {
        // Legacy single quickNote string migrates cleanly into quickNotes array
        let legacyJSON = #"{"quickNote":"旧版单条便签内容"}"#
        let migrated = try JSONDecoder().decode(WallsFlowPreferences.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(migrated.quickNotes.count, 1)
        XCTAssertEqual(migrated.quickNotes[0].content, "旧版单条便签内容")
        XCTAssertTrue(migrated.quickNotes[0].isPinned)

        let store = WallsFlowStore(defaults: defaults)
        let first = store.ensureInitialQuickNote()
        store.updateQuickNote(id: first.id, title: "会议要点", content: "1. 发布节奏\n2. 性能验收")
        XCTAssertEqual(store.preferences.quickNote, "1. 发布节奏\n2. 性能验收")

        let second = store.createQuickNote(title: "灵感", content: "玻璃态推雪动效")
        XCTAssertEqual(store.sortedQuickNotes.count, 2)

        store.togglePinQuickNote(id: first.id)
        XCTAssertEqual(store.sortedQuickNotes.first?.id, first.id)
        XCTAssertTrue(store.sortedQuickNotes.first?.isPinned == true)

        let reloaded = WallsFlowStore(defaults: defaults)
        XCTAssertEqual(reloaded.sortedQuickNotes.count, 2)
        XCTAssertEqual(reloaded.sortedQuickNotes.first?.title, "会议要点")

        reloaded.removeQuickNote(id: second.id)
        XCTAssertEqual(reloaded.sortedQuickNotes.count, 1)
    }

    func testAmbientAudioPresetsToggleCardsAndMasterVolume() {
        let audio = WallsFlowAmbientAudio(defaults: defaults)
        defer { audio.stop() }

        XCTAssertFalse(audio.isPlaying)
        XCTAssertEqual(audio.masterVolume, 0.85, accuracy: 0.001)

        // Applying a curated preset activates its mix channels immediately
        audio.applyPreset(.rainyStudy)
        XCTAssertTrue(audio.isPlaying)
        XCTAssertEqual(audio.selectedPreset, .rainyStudy)
        XCTAssertTrue(audio.isChannelActive(.rain))
        XCTAssertTrue(audio.isChannelActive(.campfire))
        XCTAssertFalse(audio.isChannelActive(.waves))

        // Toggling a channel off remembers its volume and clears preset lock
        audio.toggleChannel(.campfire)
        XCTAssertFalse(audio.isChannelActive(.campfire))
        XCTAssertNil(audio.selectedPreset)

        // Toggling back on restores remembered non-zero loudness
        audio.toggleChannel(.campfire)
        XCTAssertTrue(audio.isChannelActive(.campfire))
        XCTAssertGreaterThan(audio.volume(for: .campfire), 0.20)

        // Master volume clamps cleanly
        audio.setMasterVolume(0.5)
        XCTAssertEqual(audio.masterVolume, 0.5, accuracy: 0.001)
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

    func testPerformanceAndConflictRegressionGuards() {
        // 1. Forced pinch-zoom must preserve Desktop Viewport rewrite instead of reverting it
        XCTAssertTrue(WebPageScripts.desktopViewportScript.contains("__velaDesktopViewportApplied"))
        XCTAssertTrue(WebPageScripts.gestureZoomViewportScript(enabled: true).contains("__velaDesktopViewportApplied"))

        // 2. Native prototype patches must be cloaked and resize background sampling throttled
        XCTAssertTrue(WebPageScripts.blobDownloadBridge.contains("velaNative"))
        XCTAssertTrue(WebPageScripts.fullscreenBridge.contains("velaNative"))
        XCTAssertTrue(WebPageScripts.pageBackgroundReporter.contains("scheduleResizeReport"))

        // 3. Multi-window ContentBlocker observers must notify every window independently
        let settings = SettingsService(defaults: defaults)
        let blocker = ContentBlocker(settings: settings)
        var firstWindowHits = 0
        var secondWindowHits = 0
        let token1 = blocker.addObserver { firstWindowHits += 1 }
        let token2 = blocker.addObserver { secondWindowHits += 1 }
        blocker.noteSettingsChanged()
        XCTAssertEqual(firstWindowHits, 1)
        XCTAssertEqual(secondWindowHits, 1)

        blocker.removeObserver(token1)
        blocker.noteSettingsChanged()
        XCTAssertEqual(firstWindowHits, 1)
        XCTAssertEqual(secondWindowHits, 2)
        blocker.removeObserver(token2)

        // 4. Device-tiered live WebView cap matches idiom cleanly
        let idiom = UIDevice.current.userInterfaceIdiom
        let expectedCap = (idiom == .pad || idiom == .mac) ? 12 : 8
        XCTAssertEqual(TabManager.maximumLiveWebViews, expectedCap)
    }
}
