//
//  DownloadFileOpener.swift
//  Vela
//
//  Reliable file preview, "Open In" external app handoff, Files app reveal,
//  and share presentation that always anchor to the topmost view controller
//  (so they work equally well from the browser shell and inside a sheet).
//

import Foundation
import QuickLook
import UIKit

@MainActor
final class DownloadFileOpener: NSObject {
    static let shared = DownloadFileOpener()

    #if !targetEnvironment(macCatalyst)
    /// Retained while the system Open-In / Options sheet is visible.
    private var activeController: UIDocumentInteractionController?
    #endif

    /// Returns whether QuickLook can render the file natively.
    static func canQuickLook(url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        #if targetEnvironment(macCatalyst)
        return url.isFileURL
        #else
        return QLPreviewController.canPreview(url as NSURL)
        #endif
    }

    /// Presents iOS's native "Open In / 拷贝到其他 App" menu (`UIDocumentInteractionController`),
    /// falling back to the full options menu and then `UIActivityViewController` if no single-app
    /// handler is registered for the UTI. On Mac Catalyst, opens the file with its default app
    /// and falls back to the share sheet.
    @discardableResult
    func presentOpenInOtherApp(url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return false
        }
        #if targetEnvironment(macCatalyst)
        UIApplication.shared.open(url, options: [:]) { [weak self] opened in
            if !opened {
                Task { @MainActor in
                    self?.presentShareSheet(url: url)
                }
            }
        }
        return true
        #else
        guard let host = Self.topMostViewController() else {
            return false
        }
        let controller = UIDocumentInteractionController(url: url)
        controller.delegate = self
        activeController = controller

        let anchorRect = CGRect(
            x: host.view.bounds.midX,
            y: max(80, host.view.bounds.maxY - 120),
            width: 1,
            height: 1
        )
        if controller.presentOpenInMenu(from: anchorRect, in: host.view, animated: true) {
            return true
        }
        if controller.presentOptionsMenu(from: anchorRect, in: host.view, animated: true) {
            return true
        }
        activeController = nil
        presentShareSheet(url: url)
        return true
        #endif
    }

    /// Presents the system share / "Save to Files" sheet from the topmost view controller.
    func presentShareSheet(url: URL) {
        guard FileManager.default.fileExists(atPath: url.path),
              let host = Self.topMostViewController() else {
            return
        }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = host.view
            popover.sourceRect = CGRect(
                x: host.view.bounds.midX,
                y: host.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        host.present(activity, animated: true)
    }

    /// Opens Vela's `Documents/Downloads` directory in the iOS Files app (or Finder on Mac Catalyst).
    static func openDownloadsFolder(directory: URL) {
        #if targetEnvironment(macCatalyst)
        UIApplication.shared.open(directory)
        #else
        let path = directory.path
        if let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let url = URL(string: "shareddocuments://\(encoded)"),
           UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return
        }
        if let root = URL(string: "shareddocuments://"), UIApplication.shared.canOpenURL(root) {
            UIApplication.shared.open(root)
        }
        #endif
    }

    static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = activeScene?.windows.first(where: \.isKeyWindow) ?? activeScene?.windows.first
        var current = window?.rootViewController
        while let presented = current?.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }
}

#if !targetEnvironment(macCatalyst)
extension DownloadFileOpener: UIDocumentInteractionControllerDelegate {
    func documentInteractionControllerViewControllerForPreview(
        _ controller: UIDocumentInteractionController
    ) -> UIViewController {
        Self.topMostViewController() ?? UIViewController()
    }

    func documentInteractionControllerDidDismissOpenInMenu(
        _ controller: UIDocumentInteractionController
    ) {
        if activeController === controller {
            activeController = nil
        }
    }

    func documentInteractionControllerDidDismissOptionsMenu(
        _ controller: UIDocumentInteractionController
    ) {
        if activeController === controller {
            activeController = nil
        }
    }
}
#endif
