//
//  ContextualHintStore.swift
//  Vela
//
//  Tracks contextual, just-in-time usage hints so gesture and workflow
//  animations appear right when the user encounters each surface instead of
//  being front-loaded into first-launch onboarding.
//

import Foundation
import Observation

public enum ContextualHintKind: String, CaseIterable, Identifiable, Sendable {
    /// Shown on the Omnibox search page when multiple engines are enabled.
    case searchEngineSwitch
    /// Shown after loading a webpage to teach dragging the toolbar (collapse / return home).
    case toolbarGestures
    /// Shown when browsing a webpage with back navigation available (after toolbar hint).
    case edgeSwipeBack
    /// Shown in the Tab Overview deck when browsing open tabs.
    case tabDeckGestures
    /// Shown on the native Home shelf once the user has multiple icons to organize.
    case homeFavoritesDrag
    /// Shown inside the Menu Panel to highlight long-press reorder & settings deep-links.
    case menuCustomize

    public var id: String { rawValue }
}

@MainActor
@Observable
public final class ContextualHintStore {
    private static let storageKey = "org.vela.browser.contextual-hints.seen"

    private let defaults: UserDefaults
    public private(set) var seenHints: Set<ContextualHintKind>

    /// Hints already dismissed during the current app session without needing
    /// to show again in the same surface, even if triggered by rapid state updates.
    @ObservationIgnored private var sessionSuppressed: Set<ContextualHintKind> = []

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.stringArray(forKey: Self.storageKey) ?? []
        self.seenHints = Set(stored.compactMap(ContextualHintKind.init(rawValue:)))
    }

    public func shouldShow(_ hint: ContextualHintKind) -> Bool {
        #if targetEnvironment(macCatalyst)
        switch hint {
        case .toolbarGestures, .edgeSwipeBack, .tabDeckGestures, .homeFavoritesDrag, .menuCustomize:
            return false
        case .searchEngineSwitch:
            break
        }
        #endif
        return !seenHints.contains(hint) && !sessionSuppressed.contains(hint)
    }

    public func isSeen(_ hint: ContextualHintKind) -> Bool {
        seenHints.contains(hint)
    }

    /// Marks a hint as completed (either explicitly dismissed or satisfied by
    /// the user naturally performing the gesture).
    public func markSeen(_ hint: ContextualHintKind) {
        sessionSuppressed.insert(hint)
        guard !seenHints.contains(hint) else { return }
        seenHints.insert(hint)
        persist()
    }

    /// Resolves which single page-level shell hint (if any) is eligible right now.
    /// Ensures at most one hint is presented at a time with progressive pacing.
    public func eligibleWebShellHint(
        canShowToolbarHint: Bool,
        canShowEdgeSwipeHint: Bool
    ) -> ContextualHintKind? {
        if canShowToolbarHint && shouldShow(.toolbarGestures) {
            return .toolbarGestures
        }
        if canShowEdgeSwipeHint && isSeen(.toolbarGestures) && shouldShow(.edgeSwipeBack) {
            return .edgeSwipeBack
        }
        return nil
    }

    /// Resets all contextual hints so users can replay them across the app
    /// from Settings ▸ About.
    public func resetAll() {
        seenHints.removeAll()
        sessionSuppressed.removeAll()
        defaults.removeObject(forKey: Self.storageKey)
    }

    public var unseenCount: Int {
        ContextualHintKind.allCases.count - seenHints.count
    }

    private func persist() {
        defaults.set(seenHints.map(\.rawValue).sorted(), forKey: Self.storageKey)
    }
}
