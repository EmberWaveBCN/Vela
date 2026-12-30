//
//  WebMediaSnifferView.swift
//  Vela
//
//  On-demand media resource sniffer UI: scans the active WKWebView for direct
//  video / audio URLs (e.g. live wallpaper MP4s on wallsflow.com) and offers
//  one-tap downloading into Vela's download manager.
//

import SwiftUI
import UIKit
import WebKit

public struct SniffedWebMedia: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case video
        case audio
        case file

        var symbolName: String {
            switch self {
            case .video: return "film.fill"
            case .audio: return "waveform"
            case .file: return "arrow.down.doc.fill"
            }
        }

        var badgeTitle: String {
            switch self {
            case .video: return "视频"
            case .audio: return "音频"
            case .file: return "文件"
            }
        }
    }

    public var id: String { url.absoluteString }
    public let url: URL
    public let kind: Kind
    public let title: String
    public let mimeType: String

    public init(url: URL, kind: Kind, title: String, mimeType: String) {
        self.url = url
        self.kind = kind
        self.title = title
        self.mimeType = mimeType
    }

    public var suggestedFileName: String {
        let last = url.lastPathComponent
        if !last.isEmpty && last != "/" && last.contains(".") {
            return last
        }
        let cleanedTitle = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "_")
        let base = cleanedTitle.isEmpty ? "media-\(Int(Date().timeIntervalSince1970))" : String(cleanedTitle.prefix(60))
        switch kind {
        case .video: return "\(base).mp4"
        case .audio: return "\(base).mp3"
        case .file: return base
        }
    }
}

struct WebMediaSnifferView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.browserPalette) private var palette

    let webView: WKWebView
    let tab: BrowserTabState?

    @State private var items: [SniffedWebMedia] = []
    @State private var isScanning = true
    @State private var toast: String? = nil

    var body: some View {
        List {
            if isScanning {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("正在扫描页面中的视频与媒体资源…")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .padding(.vertical, 6)
                }
            } else if items.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "film.stack")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(palette.secondaryText)
                        Text("暂未嗅探到可下载的视频或音频")
                            .font(.headline)
                            .foregroundStyle(palette.primaryText)
                        Text("如果页面视频尚未加载，可先点击播放预览 1 秒后再点右上角重新扫描。")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            } else {
                Section {
                    ForEach(items) { item in
                        HStack(spacing: 12) {
                            Image(systemName: item.kind.symbolName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(
                                    item.kind == .video ? Color.purple : (item.kind == .audio ? Color.indigo : palette.accent),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(item.suggestedFileName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(2)
                                }
                                Text("\(item.kind.badgeTitle) · \(item.url.host ?? item.url.absoluteString)")
                                    .font(.caption)
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer(minLength: 8)

                            Button {
                                startDownload(item)
                            } label: {
                                Text("下载")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(palette.accent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 2)
                        .contextMenu {
                            Button("下载此资源", systemImage: "arrow.down.circle") {
                                startDownload(item)
                            }
                            Button("复制媒体链接", systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = item.url.absoluteString
                                toast = "已复制媒体链接"
                            }
                        }
                    }
                } header: {
                    Text("已发现 \(items.count) 个媒体资源")
                } footer: {
                    Text("下载完成后，可在「下载管理」中将视频或图片一键设为 WallsFlow 动态壁纸。")
                }
            }
        }
        .settingsList()
        .navigationTitle("网页媒体嗅探")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await scan() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isScanning)
            }
        }
        .browserToast($toast)
        .task {
            await scan()
        }
    }

    private func scan() async {
        isScanning = true
        let found = await env.webCoordinator.sniffMedia(in: webView)
        items = found
        isScanning = false
    }

    private func startDownload(_ item: SniffedWebMedia) {
        let boundary: BrowserDataBoundary
        if let tab {
            boundary = env.webCoordinator.downloadBoundary(for: tab)
        } else {
            boundary = BrowserDataBoundary(
                profileId: browserMainProfileId,
                dataScope: .profilePersistent,
                privacyMode: .regular,
                windowId: env.windowId,
                privateSessionId: nil
            )
        }
        env.downloads.handleWebDownload(
            request: URLRequest(url: item.url),
            boundary: boundary,
            webView: webView,
            suggestedFileName: item.suggestedFileName,
            mimeType: item.mimeType,
            totalBytes: -1
        )
        toast = "已加入下载：\(item.suggestedFileName)"
    }
}
