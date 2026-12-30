//
//  WallsFlowTests.swift
//  VelaTests
//
//  Verifies WallsFlow live-homepage persistence, legacy scene migration to
//  Misty Forest, gradual snow physics + interactive brushing, Content-Disposition
//  attachment parsing, and Cloud Gaming high-performance host detection.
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
        XCTAssertEqual(store.preferences.glassPalette, .tide)
        XCTAssertEqual(store.preferences.particleEffect, .snow)
        XCTAssertTrue(store.preferences.showsPomodoroDial)
        XCTAssertTrue(store.preferences.showsTopCornerTools)
        XCTAssertEqual(
            WallsFlowWallpaperKind.downloadMoreURL.absoluteString,
            "https://wallsflow.com/?utm_source=wallsflow_extension&utm_medium=referral&utm_campaign=newtab&utm_content=download_more"
        )

        store.preferences.glassPalette = .ember
        store.preferences.particleEffect = .petals
        store.preferences.rotationInterval = .fifteenMinutes
        store.preferences.dimOpacity = 0.35
        store.preferences.blurRadius = 8
        store.preferences.weatherCity = "武汉"
        store.preferences.dailyMessage = "保持专注，稳步前行"
        store.preferences.quickNote = "测试便签内容"

        let reloaded = WallsFlowStore(defaults: defaults)
        XCTAssertEqual(reloaded.preferences.wallpaper, .mistyForest)
        XCTAssertEqual(reloaded.preferences.glassPalette, .ember)
        XCTAssertEqual(reloaded.preferences.particleEffect, .petals)
        XCTAssertEqual(reloaded.preferences.rotationInterval, .fifteenMinutes)
        XCTAssertEqual(reloaded.preferences.dimOpacity, 0.35, accuracy: 0.001)
        XCTAssertEqual(reloaded.preferences.blurRadius, 8, accuracy: 0.001)
        XCTAssertEqual(reloaded.preferences.weatherCity, "武汉")
        XCTAssertEqual(reloaded.preferences.dailyMessage, "保持专注，稳步前行")
        XCTAssertEqual(reloaded.preferences.quickNote, "测试便签内容")
    }

    func testLegacyRetiredScenesMigrateCleanlyToMistyForest() throws {
        let legacyJSON = #"{"wallpaper":"blackHole","useWallsFlowHome":true}"#
        let decoded = try JSONDecoder().decode(WallsFlowPreferences.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.wallpaper, .mistyForest)

        let auroraJSON = #"{"wallpaper":"aurora"}"#
        let decodedAurora = try JSONDecoder().decode(WallsFlowPreferences.self, from: Data(auroraJSON.utf8))
        XCTAssertEqual(decodedAurora.wallpaper, .mistyForest)
    }

    func testTodoCRUDAndClearCompleted() {
        let store = WallsFlowStore(defaults: defaults)
        store.addTodo("   ")
        XCTAssertTrue(store.preferences.todos.isEmpty)

        store.addTodo("阅读论文")
        store.addTodo("整理书签")
        XCTAssertEqual(store.preferences.todos.count, 2)
        XCTAssertEqual(store.preferences.todos.first?.text, "整理书签")

        let firstId = store.preferences.todos[0].id
        store.toggleTodo(id: firstId)
        XCTAssertTrue(store.preferences.todos[0].isCompleted)

        store.clearCompletedTodos()
        XCTAssertEqual(store.preferences.todos.count, 1)
        XCTAssertEqual(store.preferences.todos[0].text, "阅读论文")

        store.removeTodo(id: store.preferences.todos[0].id)
        XCTAssertTrue(store.preferences.todos.isEmpty)
    }

    func testRejectsUnsupportedMediaExtensionAndClearsAccumulation() {
        let store = WallsFlowStore(defaults: defaults)
        let bogus = URL(fileURLWithPath: "/tmp/not-a-wallpaper.txt")
        store.importMedia(from: bogus)
        XCTAssertNotNil(store.lastImportError)
        XCTAssertEqual(store.preferences.wallpaper, .mistyForest)

        let beforeToken = store.accumulationResetToken
        store.clearAccumulation()
        XCTAssertEqual(store.accumulationResetToken, beforeToken + 1)
    }

    func testSnowStartsAtZeroGraduallyAccumulatesAndBrushesCleanly() {
        let sim = WallsFlowPhysicsSimulation()
        let size = CGSize(width: 1024, height: 768)
        let searchBar = WallsFlowColliderSurface(
            id: "search-bar",
            rect: CGRect(x: 252, y: 360, width: 520, height: 44),
            maxCapHeight: 7.5,
            insetX: 12
        )

        sim.reset(for: .snow, size: size, intensity: 0.9)
        XCTAssertEqual(sim.bottomDrift.reduce(0, +), 0, accuracy: 0.0001)

        var now: TimeInterval = 1000
        for _ in 0..<300 {
            now += 1.0 / 30.0
            sim.step(now: now, size: size, effect: .snow, intensity: 0.95, colliders: [searchBar], resetToken: 0)
        }

        let accumulatedBottom = sim.bottomDrift.reduce(0, +)
        XCTAssertGreaterThan(accumulatedBottom, 10.0)
        XCTAssertGreaterThan(sim.surfaceCaps["search-bar"]?.max() ?? 0, 0.5)

        // Brush across the bottom drift where snow accumulated and verify snow is cleared + puffs spawn.
        let peakIndex = sim.bottomDrift.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
        let peakX = (CGFloat(peakIndex) + 0.5) * (size.width / CGFloat(sim.bottomDrift.count))
        let beforePeak = sim.bottomDrift[peakIndex]
        sim.brush(
            at: CGPoint(x: peakX, y: size.height - 2),
            velocity: CGVector(dx: 240, dy: -60),
            size: size,
            colliders: [searchBar],
            effect: .snow
        )
        XCTAssertLessThan(sim.bottomDrift[peakIndex], beforePeak)
        XCTAssertFalse(sim.bursts.isEmpty)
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
        // WebRTC guard defaults to off so real-time streams and cloud games work out-of-the-box.
        XCTAssertFalse(settings.webRTCProtectionEnabled)

        // Built-in Cloud Genshin & cloud gaming hosts default to High-Performance Mode.
        XCTAssertTrue(settings.isHighPerformanceSite(host: "ys.mihoyo.com"))
        XCTAssertTrue(settings.isHighPerformanceSite(host: "sub.cg.mihoyo.com"))
        XCTAssertFalse(settings.isHighPerformanceSite(host: "example.com"))

        // User can toggle High-Performance Mode for any site or override built-in sites.
        settings.setHighPerformanceSite(true, host: "example.com")
        XCTAssertTrue(settings.isHighPerformanceSite(host: "example.com"))

        settings.setHighPerformanceSite(false, host: "ys.mihoyo.com")
        XCTAssertFalse(settings.isHighPerformanceSite(host: "ys.mihoyo.com"))
    }
}
