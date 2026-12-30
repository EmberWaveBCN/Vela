//
//  WallsFlowTests.swift
//  VelaTests
//
//  Verifies WallsFlow live-homepage persistence, to-do CRUD, and media validation
//  across iPhone and iPad simulator suites.
//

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
        XCTAssertEqual(store.preferences.wallpaper, .aurora)
        XCTAssertEqual(store.preferences.glassPalette, .tide)
        XCTAssertEqual(store.preferences.particleEffect, .none)

        store.preferences.wallpaper = .ember
        store.preferences.glassPalette = .ember
        store.preferences.particleEffect = .snow
        store.preferences.dimOpacity = 0.35
        store.preferences.blurRadius = 8
        store.preferences.dailyMessage = "保持专注，稳步前行"
        store.preferences.quickNote = "测试便签内容"

        let reloaded = WallsFlowStore(defaults: defaults)
        XCTAssertEqual(reloaded.preferences.wallpaper, .ember)
        XCTAssertEqual(reloaded.preferences.glassPalette, .ember)
        XCTAssertEqual(reloaded.preferences.particleEffect, .snow)
        XCTAssertEqual(reloaded.preferences.dimOpacity, 0.35, accuracy: 0.001)
        XCTAssertEqual(reloaded.preferences.blurRadius, 8, accuracy: 0.001)
        XCTAssertEqual(reloaded.preferences.dailyMessage, "保持专注，稳步前行")
        XCTAssertEqual(reloaded.preferences.quickNote, "测试便签内容")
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

    func testRejectsUnsupportedMediaExtension() {
        let store = WallsFlowStore(defaults: defaults)
        let bogus = URL(fileURLWithPath: "/tmp/not-a-wallpaper.txt")
        store.importMedia(from: bogus)
        XCTAssertNotNil(store.lastImportError)
        XCTAssertEqual(store.preferences.wallpaper, .aurora)
    }
}
