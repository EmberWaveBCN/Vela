//
//  AppearanceAndZoomTests.swift
//  VelaTests
//
//  The pure parts of the appearance, forced-zoom and automatic identity work.
//

import SwiftUI
import XCTest
import UIKit
@testable import Vela

final class AppearanceAndZoomTests: XCTestCase {
    func testAppearanceModeMapsToAWindowStyle() {
        XCTAssertEqual(AppearanceMode.system.userInterfaceStyle, .unspecified)
        XCTAssertEqual(AppearanceMode.light.userInterfaceStyle, .light)
        XCTAssertEqual(AppearanceMode.dark.userInterfaceStyle, .dark)
    }

    func testGestureZoomScriptRemovesTheViewportLock() {
        let enabled = WebPageScripts.gestureZoomViewportScript(enabled: true)
        XCTAssertTrue(enabled.contains("user-scalable=yes"))
        XCTAssertTrue(enabled.contains("maximum-scale=3"))
        XCTAssertTrue(enabled.contains("if (true)"))

        let disabled = WebPageScripts.gestureZoomViewportScript(enabled: false)
        XCTAssertTrue(disabled.contains("if (false)"))
    }

    func testTheAutomaticIdentityPresetIsFirstAndStoresNoString() {
        let first = BrowserUserAgentPreset.all[0]
        XCTAssertEqual(first.id, "auto")
        XCTAssertNil(first.userAgent)
        XCTAssertTrue(first.claimedSummary.contains("当前设备"))
    }

    func testTheIPadIdentifierClaimsATablet() {
        XCTAssertTrue(BrowserUserAgent.padIdentifier.contains("(iPad;"))
        XCTAssertTrue(BrowserUserAgent.padIdentifier.contains("Safari/604.1"))
    }

    func testAppearancePreviewIconRadiusMatchesAllThreeShapes() {
        let iconSize: CGFloat = 24
        let rounded = AppearanceLiveBrowserPreview.resolvedPreviewIconRadius(shape: "rounded", scaledIconSize: iconSize)
        let circle = AppearanceLiveBrowserPreview.resolvedPreviewIconRadius(shape: "circle", scaledIconSize: iconSize)
        let square = AppearanceLiveBrowserPreview.resolvedPreviewIconRadius(shape: "square", scaledIconSize: iconSize)

        XCTAssertEqual(circle, iconSize / 2, accuracy: 0.01)
        XCTAssertEqual(rounded, iconSize * BrowserSiteIconStyle.cornerRatio, accuracy: 0.01)
        XCTAssertLessThan(square, rounded)
        XCTAssertLessThan(rounded, circle)
    }

    @MainActor
    func testAppearanceSettingsRendersAcrossModesCustomHomeAndTilePreferences() {
        let env = AppEnvironment(services: AppServices(), windowId: "AppearancePreview-\(UUID().uuidString)")
        for mode in HomePageMode.allCases {
            env.settings.updateCustomHome {
                $0.mode = mode
                $0.customURL = "https://start.vela.example"
                $0.transparentBackground = (mode == .customHTML)
            }
            env.settings.update {
                $0.homeTileShape = mode == .native ? "rounded" : "circle"
                $0.homeTileShowsTitle = true
                $0.homeTileIconSize = 52
                $0.homeTileSpacing = 20
            }
            let host = UIHostingController(
                rootView: NavigationStack { AppearanceSettingsView() }
                    .environment(env)
                    .environment(\.browserPalette, BrowserPalette.all.first { $0.id == "jade" } ?? .default)
                    .environment(\.browserBackgroundStyle, .forest)
            )
            host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            XCTAssertEqual(host.view.bounds.size, CGSize(width: 393, height: 852))
        }
    }

}
