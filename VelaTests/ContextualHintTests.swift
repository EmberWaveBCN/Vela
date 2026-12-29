//
//  ContextualHintTests.swift
//  VelaTests
//
//  Unit & rendering tests for the contextual just-in-time animated hint system
//  (`ContextualHintStore` and `ContextualHintCard`).
//

import SwiftUI
import UIKit
import XCTest
@testable import Vela

@MainActor
final class ContextualHintTests: XCTestCase {
    private func makeIsolatedStore() -> (ContextualHintStore, UserDefaults, String) {
        let suiteName = "ContextualHintTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (ContextualHintStore(defaults: defaults), defaults, suiteName)
    }

    func testHintsStartUnseenPersistAndResetCleanly() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(store.unseenCount, ContextualHintKind.allCases.count)
        for kind in ContextualHintKind.allCases {
            XCTAssertTrue(store.shouldShow(kind))
            XCTAssertFalse(store.isSeen(kind))
        }

        store.markSeen(.searchEngineSwitch)
        store.markSeen(.tabDeckGestures)

        XCTAssertFalse(store.shouldShow(.searchEngineSwitch))
        XCTAssertTrue(store.isSeen(.searchEngineSwitch))
        XCTAssertFalse(store.shouldShow(.tabDeckGestures))
        XCTAssertTrue(store.shouldShow(.toolbarGestures))
        XCTAssertEqual(store.unseenCount, ContextualHintKind.allCases.count - 2)

        // Reload from same UserDefaults to verify persistence
        let reloaded = ContextualHintStore(defaults: defaults)
        XCTAssertTrue(reloaded.isSeen(.searchEngineSwitch))
        XCTAssertTrue(reloaded.isSeen(.tabDeckGestures))
        XCTAssertFalse(reloaded.isSeen(.toolbarGestures))

        // Reset restores all contextual hints
        reloaded.resetAll()
        XCTAssertEqual(reloaded.unseenCount, ContextualHintKind.allCases.count)
        XCTAssertTrue(reloaded.shouldShow(.searchEngineSwitch))
        XCTAssertTrue(reloaded.shouldShow(.tabDeckGestures))
    }

    func testWebShellHintsPaceProgressivelyOneAtATime() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // First webpage visit shows toolbar gesture hint even when back is available
        XCTAssertEqual(
            store.eligibleWebShellHint(canShowToolbarHint: true, canShowEdgeSwipeHint: true),
            .toolbarGestures
        )

        // Once toolbar gesture hint is seen, edge swipe back hint becomes eligible
        store.markSeen(.toolbarGestures)
        XCTAssertEqual(
            store.eligibleWebShellHint(canShowToolbarHint: true, canShowEdgeSwipeHint: true),
            .edgeSwipeBack
        )

        // If back is not available yet, edge swipe hint waits quietly
        XCTAssertNil(
            store.eligibleWebShellHint(canShowToolbarHint: true, canShowEdgeSwipeHint: false)
        )

        // Once both are seen, no web shell hint displays
        store.markSeen(.edgeSwipeBack)
        XCTAssertNil(
            store.eligibleWebShellHint(canShowToolbarHint: true, canShowEdgeSwipeHint: true)
        )
    }

    func testContextualHintCardRendersForAllKindsAndSchemes() {
        for kind in ContextualHintKind.allCases {
            for usesTop in [false, true] {
                for scheme in [ColorScheme.light, .dark] {
                    let host = UIHostingController(
                        rootView: ContextualHintCard(hint: kind, usesTopToolbar: usesTop, onDismiss: {})
                            .environment(\.browserPalette, .default)
                            .environment(\.colorScheme, scheme)
                            .padding()
                    )
                    host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 120)
                    host.view.setNeedsLayout()
                    host.view.layoutIfNeeded()
                    XCTAssertEqual(host.view.bounds.width, 390)
                }
            }
        }
    }
}
