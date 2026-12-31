//
//  WallsFlowWidgets.swift
//  Vela
//
//  Polished WallsFlow panels and right-edge settings drawer across iPhone, iPad,
//  and macOS:
//  - Adaptive Light & Dark glass aesthetic
//  - Natural recorded Focus Soundscape mixer + local audio import
//  - To-Do & Quick Notes popover/sheet
//  - Refined Right Settings Drawer (Wallpapers with aspect ratio mode &
//    download-more CTA / Widgets with fast weather city chips & split top-icon
//    toggles / Settings with 4-season physics, light/dark mode & language picker)
//

import CoreTransferable
import Observation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - PhotosPicker Video Transferable

struct WallsFlowPickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("wallsflow-picked-\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: temp.path) {
                try? FileManager.default.removeItem(at: temp)
            }
            try FileManager.default.copyItem(at: received.file, to: temp)
            return WallsFlowPickedMovie(url: temp)
        }
    }
}

// MARK: - Adaptive Sheet (iPhone) / Popover (iPad & Mac) Presentation

struct WallsFlowAdaptivePanel<PanelContent: View>: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @Binding var isPresented: Bool
    let arrowEdge: Edge
    let detents: Set<PresentationDetent>
    @ViewBuilder let panelContent: () -> PanelContent

    func body(content: Content) -> some View {
        if horizontalSizeClass == .compact {
            content.sheet(isPresented: $isPresented) {
                panelContent()
                    .presentationDetents(detents)
                    .presentationDragIndicator(.visible)
            }
        } else {
            content.popover(isPresented: $isPresented, arrowEdge: arrowEdge) {
                panelContent()
            }
        }
    }
}

extension View {
    func wallsFlowPanel<PanelContent: View>(
        isPresented: Binding<Bool>,
        arrowEdge: Edge = .top,
        detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder content: @escaping () -> PanelContent
    ) -> some View {
        modifier(
            WallsFlowAdaptivePanel(
                isPresented: isPresented,
                arrowEdge: arrowEdge,
                detents: detents,
                panelContent: content
            )
        )
    }
}

// MARK: - Ambient Soundscape Mixer Popover / Sheet (Presets + Toggle Cards)

struct WallsFlowSoundPopover: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let audio: WallsFlowAmbientAudio
    let glassPalette: WallsFlowGlassPalette
    var isLightTheme: Bool = false

    @State private var showAudioImporter = false

    private var statusSummary: String {
        if !audio.isPlaying {
            return "点击情景或声道卡片即可开始播放"
        }
        let activeCount = WallsFlowSoundChannel.allCases.filter { audio.isChannelActive($0) }.count
        if let preset = audio.selectedPreset {
            return "正在播放「\(preset.displayName)」· \(activeCount) 个声道"
        }
        return "播放中 · \(max(1, activeCount)) 个声道混音"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Header with clear status & master Play/Stop button
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: audio.isPlaying ? "waveform" : "music.note")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(audio.isPlaying ? glassPalette.tintColor : .primary)
                            Text("专注自然声")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        Text(statusSummary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 6)

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            audio.togglePlay()
                        }
                    } label: {
                        Label(
                            audio.isPlaying ? "停止" : "播放",
                            systemImage: audio.isPlaying ? "stop.fill" : "play.fill"
                        )
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(audio.isPlaying ? .white : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(audio.isPlaying ? glassPalette.tintColor : Color.primary.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                }

                if let error = audio.lastError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }

                // Section 1: One-tap curated ambient presets
                VStack(alignment: .leading, spacing: 8) {
                    Text("一键氛围场景")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(WallsFlowSoundPreset.allCases) { preset in
                            let selected = audio.isPlaying && audio.selectedPreset == preset
                            Button {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                                    audio.applyPreset(preset)
                                }
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: preset.symbolName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(selected ? .white : glassPalette.tintColor)
                                        .frame(width: 22)
                                    Text(preset.displayName)
                                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? .white : .primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    if selected {
                                        Image(systemName: "waveform")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundStyle(.white.opacity(0.92))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(selected ? glassPalette.tintColor : Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(
                                            selected ? Color.white.opacity(0.26) : Color.primary.opacity(0.08),
                                            lineWidth: 0.75
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Section 2: Clickable sound channel cards (volume slider unfolds ONLY when enabled)
                VStack(alignment: .leading, spacing: 8) {
                    Text("自由组合声道（点按开启，再微调音量）")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    VStack(spacing: 8) {
                        ForEach(WallsFlowSoundChannel.builtInChannels) { channel in
                            channelCard(channel, title: channel.displayName, subtitle: channel.subtitle, removable: false)
                        }

                        if audio.hasCustomAudio {
                            channelCard(
                                .custom,
                                title: audio.customTrackName ?? "本地音频",
                                subtitle: "自定义循环音源",
                                removable: true
                            )
                        }
                    }
                }

                // Section 3: Explicit Global Master Volume Control
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: audio.masterVolume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(glassPalette.tintColor)
                        Text("全局总音量")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text("\(Int((audio.masterVolume * 100).rounded()))%")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "speaker.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { audio.masterVolume },
                                set: { audio.setMasterVolume($0) }
                            ),
                            in: 0...1
                        )
                        .tint(glassPalette.tintColor)
                        Image(systemName: "speaker.wave.3.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(11)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Section 4: Local audio import
                Button {
                    showAudioImporter = true
                } label: {
                    Label("导入本地音频（MP3 / M4A / WAV / AAC）", systemImage: "waveform.badge.plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(glassPalette.tintColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(glassPalette.tintColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
        .frame(
            width: horizontalSizeClass == .compact ? nil : 346,
            maxHeight: horizontalSizeClass == .compact ? nil : 520
        )
        .preferredColorScheme(isLightTheme ? .light : .dark)
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                audio.importCustomAudio(from: url)
            }
        }
    }

    private func channelCard(
        _ channel: WallsFlowSoundChannel,
        title: String,
        subtitle: String,
        removable: Bool
    ) -> some View {
        let isActive = audio.isChannelActive(channel)
        let downloading = audio.isDownloading(channel)
        let cached = audio.isCached(channel)
        let currentVol = audio.volume(for: channel)
        let volBinding = Binding<Double>(
            get: { audio.volume(for: channel) },
            set: { audio.setVolume($0, for: channel) }
        )

        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        audio.toggleChannel(channel)
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isActive ? glassPalette.tintColor : Color.primary.opacity(0.08))
                                .frame(width: 34, height: 34)
                            if downloading {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(isActive ? .white : glassPalette.tintColor)
                            } else {
                                Image(systemName: channel.symbolName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(isActive ? .white : .secondary)
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if cached && !downloading {
                                    Text("已缓存")
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.07), in: Capsule())
                                }
                            }
                            Text(
                                downloading
                                    ? "正在下载自然音源…"
                                    : (isActive ? "播放中 · 声道音量 \(Int((currentVol * 100).rounded()))%" : subtitle)
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(isActive ? glassPalette.tintColor : .secondary)
                            .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        // Clear ON/OFF pill indicator
                        Text(isActive ? "开启" : "关闭")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isActive ? .white : .secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(isActive ? glassPalette.tintColor : Color.primary.opacity(0.08))
                            )
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if removable {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            audio.removeCustomAudio()
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .help("移除本地音频")
                }
            }

            // Unfold an explicit, clearly labeled volume bar ONLY for active channels
            if isActive {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.wave.1.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(glassPalette.tintColor)
                    Text("音量")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Slider(value: volBinding, in: 0.05...1.0)
                        .tint(glassPalette.tintColor)
                    Text("\(Int((currentVol * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isActive ? glassPalette.tintColor.opacity(0.11) : Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isActive ? glassPalette.tintColor.opacity(0.45) : Color.primary.opacity(0.07),
                    lineWidth: isActive ? 1.0 : 0.7
                )
        )
    }
}

// MARK: - To-Do & Multi-Note Quick Notes Popover / Sheet

struct WallsFlowNotesPopover: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let store: WallsFlowStore
    let glassPalette: WallsFlowGlassPalette
    var isLightTheme: Bool = false

    @State private var tab: Int = 0
    @State private var draftTodo: String = ""

    // Isolated local editor state so typing NEVER re-renders WallsFlowHomeView
    // or drops keyboard focus inside iPad/Mac popovers and iPhone sheets.
    @State private var selectedNoteId: String = ""
    @State private var draftTitle: String = ""
    @State private var draftContent: String = ""
    @State private var isDirty: Bool = false
    @State private var copiedFeedback: Bool = false
    @State private var saveDebounceTask: Task<Void, Never>? = nil
    @FocusState private var isNoteBodyFocused: Bool

    private var activeNote: WallsFlowQuickNoteItem? {
        store.sortedQuickNotes.first { $0.id == selectedNoteId } ?? store.sortedQuickNotes.first
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $tab) {
                Text("待办清单").tag(0)
                Text("快捷便签").tag(1)
            }
            .pickerStyle(.segmented)

            if tab == 0 {
                todoTab
            } else {
                noteTab
            }
        }
        .padding(16)
        .frame(
            width: horizontalSizeClass == .compact ? nil : 352,
            height: horizontalSizeClass == .compact ? nil : 426
        )
        .preferredColorScheme(isLightTheme ? .light : .dark)
        .onAppear {
            loadInitialNoteIfNeeded()
        }
        .onChange(of: tab) { oldTab, newTab in
            if oldTab == 1 {
                flushNoteDraft()
            } else if newTab == 1 {
                loadInitialNoteIfNeeded()
            }
        }
        .onDisappear {
            saveDebounceTask?.cancel()
            saveDebounceTask = nil
            flushNoteDraft()
        }
    }

    private var todoTab: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField("添加一条待办，回车保存…", text: $draftTodo)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onSubmit(submitTodo)

                Button(action: submitTodo) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(glassPalette.tintColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(draftTodo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if store.preferences.todos.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "checklist")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text("暂无待办事项")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(store.preferences.todos) { item in
                            HStack(spacing: 8) {
                                Button {
                                    store.toggleTodo(id: item.id)
                                } label: {
                                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 16))
                                        .foregroundStyle(item.isCompleted ? glassPalette.tintColor : .secondary)
                                }
                                .buttonStyle(.plain)

                                Text(item.text)
                                    .font(.system(size: 13))
                                    .strikethrough(item.isCompleted)
                                    .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button {
                                    store.removeTodo(id: item.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }

                if store.preferences.todos.contains(where: \.isCompleted) {
                    HStack {
                        Spacer()
                        Button("清除已完成") {
                            store.clearCompletedTodos()
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var noteTab: some View {
        let notes = store.sortedQuickNotes
        let currentPinned = activeNote?.isPinned ?? false

        return VStack(alignment: .leading, spacing: 10) {
            // Multi-note pill switcher + "+ 新建" button
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button {
                        createNewNote()
                    } label: {
                        Label("新建", systemImage: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(glassPalette.tintColor)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(glassPalette.tintColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("新建一条快捷便签")

                    ForEach(notes) { note in
                        let selected = note.id == selectedNoteId
                        Button {
                            selectNote(note)
                        } label: {
                            HStack(spacing: 4) {
                                if note.isPinned {
                                    Image(systemName: "pin.fill")
                                        .font(.system(size: 9))
                                }
                                Text(note.displayTitle)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? .white : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(selected ? glassPalette.tintColor : Color.primary.opacity(0.07))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Title input + quick pin/copy/delete bar
            HStack(spacing: 6) {
                TextField("便签标题（可选）", text: $draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .onChange(of: draftTitle) { _, _ in
                        markDirtyAndScheduleSave()
                    }

                Button {
                    flushNoteDraft()
                    if !selectedNoteId.isEmpty {
                        store.togglePinQuickNote(id: selectedNoteId)
                    }
                } label: {
                    Image(systemName: currentPinned ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(currentPinned ? .white : .secondary)
                        .frame(width: 30, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(currentPinned ? glassPalette.tintColor : Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .help(currentPinned ? "取消置顶便签" : "置顶该便签")

                Button {
                    UIPasteboard.general.string = draftContent
                    copiedFeedback = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.4))
                        copiedFeedback = false
                    }
                } label: {
                    Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(copiedFeedback ? glassPalette.tintColor : .secondary)
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(draftContent.isEmpty)
                .help("复制便签内容")

                Button {
                    deleteOrClearCurrentNote()
                } label: {
                    Image(systemName: notes.count > 1 ? "trash" : "eraser")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(notes.count > 1 ? "删除当前便签" : "清空当前便签")
            }

            // Focusable multi-line editor with visible placeholder & focus border
            ZStack(alignment: .topLeading) {
                if draftContent.isEmpty {
                    Text("在这里输入便签内容、灵感或临时链接…")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary.opacity(0.75))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $draftContent)
                    .focused($isNoteBodyFocused)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 168, maxHeight: .infinity)
                    .onChange(of: draftContent) { _, _ in
                        markDirtyAndScheduleSave()
                    }
            }
            .frame(maxWidth: .infinity, minHeight: 174, maxHeight: .infinity)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isNoteBodyFocused ? glassPalette.tintColor.opacity(0.70) : Color.primary.opacity(0.09),
                        lineWidth: isNoteBodyFocused ? 1.2 : 0.8
                    )
                    .allowsHitTesting(false)
            )
            .simultaneousGesture(
                TapGesture().onEnded {
                    if !isNoteBodyFocused {
                        isNoteBodyFocused = true
                    }
                }
            )

            // Footer: live character count & explicit save/saved indicator
            HStack(spacing: 8) {
                Text("\(draftContent.count) 字")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                if isDirty {
                    Button {
                        flushNoteDraft()
                    } label: {
                        Label("保存", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(glassPalette.tintColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Label("已自动保存", systemImage: "checkmark.circle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func loadInitialNoteIfNeeded() {
        let note = store.ensureInitialQuickNote()
        if selectedNoteId.isEmpty || !store.preferences.quickNotes.contains(where: { $0.id == selectedNoteId }) {
            selectedNoteId = note.id
            draftTitle = note.title
            draftContent = note.content
            isDirty = false
        }
    }

    private func selectNote(_ note: WallsFlowQuickNoteItem) {
        guard note.id != selectedNoteId else { return }
        flushNoteDraft()
        selectedNoteId = note.id
        draftTitle = note.title
        draftContent = note.content
        isDirty = false
    }

    private func createNewNote() {
        flushNoteDraft()
        let created = store.createQuickNote()
        selectedNoteId = created.id
        draftTitle = ""
        draftContent = ""
        isDirty = false
        isNoteBodyFocused = true
    }

    private func deleteOrClearCurrentNote() {
        saveDebounceTask?.cancel()
        saveDebounceTask = nil
        if store.preferences.quickNotes.count > 1, !selectedNoteId.isEmpty {
            store.removeQuickNote(id: selectedNoteId)
            let next = store.ensureInitialQuickNote()
            selectedNoteId = next.id
            draftTitle = next.title
            draftContent = next.content
            isDirty = false
        } else {
            draftTitle = ""
            draftContent = ""
            if !selectedNoteId.isEmpty {
                store.updateQuickNote(id: selectedNoteId, title: "", content: "")
            }
            isDirty = false
        }
    }

    private func markDirtyAndScheduleSave() {
        isDirty = true
        saveDebounceTask?.cancel()
        let targetId = selectedNoteId
        let titleSnapshot = draftTitle
        let contentSnapshot = draftContent
        saveDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            guard targetId == selectedNoteId else { return }
            store.updateQuickNote(id: targetId, title: titleSnapshot, content: contentSnapshot)
            if draftTitle == titleSnapshot && draftContent == contentSnapshot {
                isDirty = false
            }
        }
    }

    private func flushNoteDraft() {
        saveDebounceTask?.cancel()
        saveDebounceTask = nil
        guard !selectedNoteId.isEmpty else { return }
        store.updateQuickNote(id: selectedNoteId, title: draftTitle, content: draftContent)
        isDirty = false
    }

    private func submitTodo() {
        store.addTodo(draftTodo)
        draftTodo = ""
    }
}

// MARK: - Refined Light/Dark Right Settings Drawer

struct WallsFlowRightDrawer: View {
    let settings: SettingsService
    let store: WallsFlowStore
    let timer: WallsFlowFocusTimer
    let weather: WallsFlowWeatherService
    let isLightTheme: Bool
    let onRequestFileImport: () -> Void
    let onNavigateURL: (URL) -> Void
    let onOpenStudyHistory: () -> Void
    let onOpenBrowserAppearance: () -> Void
    let onClose: () -> Void

    @State private var selectedTab: Int = 0
    @State private var showMoreWallpaperOptions = false
    @State private var pickedPhotoItem: PhotosPickerItem? = nil
    @State private var isImportingPhoto = false
    @State private var draftCity: String = ""
    @State private var cityDebounceTask: Task<Void, Never>? = nil
    @State private var draftMantra: String = ""
    @State private var focusMinutes: Double = 25

    private var accent: Color { store.preferences.glassPalette.accentColor }
    private var tint: Color { store.preferences.glassPalette.tintColor }

    private var primaryInk: Color {
        isLightTheme ? Color(red: 0.10, green: 0.13, blue: 0.18) : .white
    }

    private var secondaryInk: Color {
        isLightTheme ? Color(red: 0.10, green: 0.13, blue: 0.18).opacity(0.64) : Color.white.opacity(0.68)
    }

    private var cardFill: Color {
        isLightTheme ? Color.white.opacity(0.34) : Color.white.opacity(0.08)
    }

    private var cardStroke: Color {
        isLightTheme ? Color.white.opacity(0.55) : Color.white.opacity(0.14)
    }

    private var subtleFill: Color {
        isLightTheme ? Color.black.opacity(0.06) : Color.white.opacity(0.10)
    }

    private var dividerColor: Color {
        isLightTheme ? Color.black.opacity(0.09) : Color.white.opacity(0.12)
    }

    var body: some View {
        let _ = settings.appLanguage
        let drawerShape = RoundedRectangle(cornerRadius: BrowserRadius.floating, style: .continuous)

        VStack(spacing: 0) {
            // Refined Header with Close button
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("WallsFlow")
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(primaryInk)
                        Text(isLightTheme ? "浅色" : "深色")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.16), in: Capsule())
                    }
                    Text("Vela 动态主页控制台")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(secondaryInk)
                }

                Spacer()

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)
                        .frame(width: 28, height: 28)
                        .background(subtleFill, in: Circle())
                }
                .buttonStyle(.plain)
                .help("收起设置面板")
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // Segmented glass pill tab switcher
            HStack(spacing: 4) {
                drawerTabPill("壁纸", symbol: "photo.fill", index: 0)
                drawerTabPill("小组件", symbol: "square.grid.2x2.fill", index: 1)
                drawerTabPill("设置", symbol: "slider.horizontal.3", index: 2)
            }
            .padding(4)
            .background(subtleFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Rectangle()
                .fill(dividerColor)
                .frame(height: 0.6)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    switch selectedTab {
                    case 0: wallpapersTab
                    case 1: widgetsTab
                    default: settingsTab
                    }
                }
                .padding(16)
            }
        }
        .clipShape(drawerShape)
        .browserFloatingChrome(
            radius: BrowserRadius.floating,
            material: .thinMaterial,
            tintStrength: 0.20,
            elevation: .floating,
            interactive: false
        )
        .luminousSheen(shape: drawerShape)
        .environment(\.colorScheme, isLightTheme ? .light : .dark)
        .onAppear {
            draftCity = store.preferences.weatherCity
            draftMantra = store.preferences.dailyMessage
            focusMinutes = Double(max(5, min(90, timer.totalSeconds / 60)))
        }
        .onDisappear {
            cityDebounceTask?.cancel()
        }
        .onChange(of: pickedPhotoItem) { _, item in
            guard let item else { return }
            pickedPhotoItem = nil
            importFromPhotosPicker(item)
        }
    }

    private func drawerTabPill(_ title: String, symbol: String, index: Int) -> some View {
        let active = selectedTab == index
        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                selectedTab = index
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
            }
            .foregroundStyle(active ? .white : secondaryInk)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? tint : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: 壁纸

    private var wallpapersTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Upload / Import Wallpaper CTA
            HStack(spacing: 8) {
                PhotosPicker(
                    selection: $pickedPhotoItem,
                    matching: .any(of: [.images, .videos])
                ) {
                    HStack(spacing: 6) {
                        if isImportingPhoto {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "photo.on.rectangle.angled")
                        }
                        Text(isImportingPhoto ? "导入中…" : "相册导入")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(cardStroke, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isImportingPhoto)

                Button(action: onRequestFileImport) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.doc")
                        Text("上传本地文件")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(cardStroke, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }

            if let error = store.lastImportError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            // Aspect-ratio & scaling mode card (fixes cropped live wallpapers!)
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("动态壁纸画面比例")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryInk)
                        Text(store.preferences.wallpaperScaleMode.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryInk)
                    }

                    HStack(spacing: 6) {
                        ForEach(WallsFlowWallpaperScaleMode.allCases) { mode in
                            let active = store.preferences.wallpaperScaleMode == mode
                            Button {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    store.preferences.wallpaperScaleMode = mode
                                }
                            } label: {
                                Text(mode.displayName)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? .white : primaryInk.opacity(0.8))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(active ? tint : subtleFill)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Display & motion tuning card
            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    Toggle(
                        "动态壁纸动画",
                        isOn: Binding(
                            get: { !store.preferences.isAnimationPaused },
                            set: { store.preferences.isAnimationPaused = !$0 }
                        )
                    )
                    .font(.system(size: 13, weight: .medium))
                    .tint(tint)

                    Divider().overlay(dividerColor)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            showMoreWallpaperOptions.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("遮罩与模糊微调")
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Image(systemName: showMoreWallpaperOptions ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(tint)
                    }
                    .buttonStyle(.plain)

                    if showMoreWallpaperOptions {
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("亮度遮罩")
                                        .font(.system(size: 11))
                                        .foregroundStyle(secondaryInk)
                                    Spacer()
                                    Text("\(Int((store.preferences.dimOpacity * 100).rounded()))%")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(secondaryInk)
                                }
                                Slider(
                                    value: Binding(
                                        get: { store.preferences.dimOpacity },
                                        set: { store.preferences.dimOpacity = $0 }
                                    ),
                                    in: 0...0.72
                                )
                                .tint(tint)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("背景模糊")
                                        .font(.system(size: 11))
                                        .foregroundStyle(secondaryInk)
                                    Spacer()
                                    Text("\(Int(store.preferences.blurRadius.rounded())) pt")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(secondaryInk)
                                }
                                Slider(
                                    value: Binding(
                                        get: { store.preferences.blurRadius },
                                        set: { store.preferences.blurRadius = $0 }
                                    ),
                                    in: 0...24
                                )
                                .tint(tint)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }

            if store.customVideoURL != nil {
                wallpaperRowCard(
                    title: "已导入本地视频",
                    subtitle: "循环静音动态背景",
                    colors: WallsFlowWallpaperKind.customVideo.previewColors,
                    isActive: store.preferences.wallpaper == .customVideo,
                    onSelect: { store.preferences.wallpaper = .customVideo },
                    onDelete: { store.removeCustomVideo() }
                )
            }
            if store.customImageURL != nil {
                wallpaperRowCard(
                    title: "已导入本地图片",
                    subtitle: "自定义高清壁纸",
                    colors: WallsFlowWallpaperKind.customImage.previewColors,
                    isActive: store.preferences.wallpaper == .customImage,
                    onSelect: { store.preferences.wallpaper = .customImage },
                    onDelete: { store.removeCustomImage() }
                )
            }

            Text("内置动态场景")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(secondaryInk)
                .padding(.top, 2)

            ForEach(WallsFlowWallpaperKind.builtInScenes) { scene in
                wallpaperRowCard(
                    title: scene.displayName,
                    subtitle: scene.subtitle,
                    colors: scene.previewColors,
                    isActive: store.preferences.wallpaper == scene,
                    onSelect: { store.preferences.wallpaper = scene },
                    onDelete: nil
                )
            }

            Button {
                onClose()
                onNavigateURL(WallsFlowWallpaperKind.downloadMoreURL)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles.tv")
                        .font(.system(size: 13, weight: .semibold))
                    Text("下载更多动态壁纸")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .semibold))
                        .opacity(0.75)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(tint)
                )
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .help("前往 WallsFlow 官方壁纸库浏览并下载更多动态壁纸")
        }
    }

    private func wallpaperRowCard(
        title: String,
        subtitle: String,
        colors: [Color],
        isActive: Bool,
        onSelect: @escaping () -> Void,
        onDelete: (() -> Void)?
    ) -> some View {
        HStack(spacing: 12) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(width: 64, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(cardStroke, lineWidth: 0.7)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryInk)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryInk)
            }

            Spacer(minLength: 4)

            Button(action: onSelect) {
                Image(systemName: isActive ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isActive ? .white : secondaryInk)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isActive ? tint : subtleFill)
                    )
            }
            .buttonStyle(.plain)

            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(secondaryInk)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(subtleFill)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isActive ? tint.opacity(0.85) : cardStroke, lineWidth: isActive ? 1.3 : 0.8)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }

    // MARK: - Tab 2: 小组件

    private var widgetsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Clock & Responsive Weather
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("时钟与天气")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    Toggle("大时钟与日期", isOn: binding(\.showsClock))
                    if store.preferences.showsClock {
                        Toggle("24 小时制", isOn: binding(\.uses24HourClock))
                        Toggle("显示秒数", isOn: binding(\.showsSeconds))
                    }

                    Divider().overlay(dividerColor)

                    Toggle("实时天气显示", isOn: binding(\.showsWeather))
                    if store.preferences.showsWeather {
                        HStack(spacing: 8) {
                            TextField("输入城市（即时搜索，如 武汉 / 北京）", text: $draftCity)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .onSubmit { applyCity(draftCity, immediate: true) }
                                .onChange(of: draftCity) { _, newValue in
                                    scheduleCityDebounce(newValue)
                                }

                            Button {
                                applyCity(draftCity, immediate: true)
                            } label: {
                                Group {
                                    if weather.isLoading {
                                        ProgressView().controlSize(.mini).tint(.white)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 30, height: 30)
                                .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("立即更新城市天气")
                        }

                        // Quick one-tap city chips for instant switching
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(WallsFlowWeatherService.quickCities, id: \.self) { city in
                                    let selected = store.preferences.weatherCity == city
                                    Button {
                                        draftCity = city
                                        applyCity(city, immediate: true)
                                    } label: {
                                        Text(city)
                                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                            .foregroundStyle(selected ? .white : primaryInk.opacity(0.8))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule()
                                                    .fill(selected ? tint : subtleFill)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if let err = weather.lastError, !err.isEmpty {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                        } else if let snap = weather.snapshot {
                            Text("当前已同步：\(snap.cityDisplayName) · \(snap.temperatureCelsius)°C \(snap.conditionText)")
                                .font(.system(size: 11))
                                .foregroundStyle(secondaryInk)
                        }
                    }
                }
                .font(.system(size: 13))
                .tint(tint)
            }

            // Independent Top Corner Tool Buttons
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("顶部快捷功能按钮（独立显隐）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    Toggle(isOn: binding(\.showsMusicButton)) {
                        Label("专注自然声（音乐）", systemImage: "music.note")
                    }
                    Toggle(isOn: binding(\.showsNotesButton)) {
                        Label("待办与快捷便签", systemImage: "doc.text")
                    }
                    Toggle(isOn: binding(\.showsBookmarkButton)) {
                        Label("书签快捷入口", systemImage: "bookmark.fill")
                    }
                }
                .font(.system(size: 13))
                .tint(tint)
            }

            // Main Homepage Modules
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("主页核心模块")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    Toggle("居中玻璃搜索栏", isOn: binding(\.showsSearchBar))
                    Toggle("快捷网站入口", isOn: binding(\.showsShortcuts))
                    Toggle("左下角问候与每日一句", isOn: binding(\.showsGreeting))

                    if store.preferences.showsGreeting {
                        TextField("自定义每日一句（留空自动按时段问候）", text: $draftMantra)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .onSubmit {
                                store.preferences.dailyMessage = draftMantra.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                            .onChange(of: draftMantra) { _, val in
                                store.preferences.dailyMessage = val.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                    }
                }
                .font(.system(size: 13))
                .tint(tint)
            }

            // Redesigned Pomodoro Pill & Study Log Card
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("番茄钟与学习记录")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(secondaryInk)
                        Spacer()
                        Text("今日 \(store.todayFocusMinutes) 分钟")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(tint)
                    }

                    Toggle("显示液态玻璃番茄钟", isOn: binding(\.showsPomodoroDial))
                        .font(.system(size: 13))
                        .tint(tint)

                    if store.preferences.showsPomodoroDial {
                        HStack {
                            Text("专注时长")
                                .font(.system(size: 12))
                                .foregroundStyle(secondaryInk)
                            Spacer()
                            Text("\(Int(focusMinutes)) 分钟")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(tint)
                        }
                        Slider(value: $focusMinutes, in: 5...90, step: 5) { editing in
                            if !editing {
                                timer.setCustomMinutes(Int(focusMinutes))
                            }
                        }
                        .tint(tint)
                    }

                    Button {
                        onOpenStudyHistory()
                    } label: {
                        HStack {
                            Label("查看学习记录详情与趋势", systemImage: "chart.bar.xaxis")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 3: 设置

    private var settingsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Four-Season Realistic Physics Effects
            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("四季物理环境特效")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryInk)
                        Text("贴合数字与图标真实轮廓，移动鼠标或滑动可交互清扫")
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryInk)
                    }

                    VStack(spacing: 6) {
                        ForEach(WallsFlowParticleEffect.allCases) { effect in
                            let active = store.preferences.particleEffect == effect
                            Button {
                                store.preferences.particleEffect = effect
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: effect.symbolName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(active ? tint : secondaryInk)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(effect.displayName)
                                            .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                                            .foregroundStyle(primaryInk)
                                        Text(effect.subtitle)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(secondaryInk)
                                            .lineLimit(2)
                                    }
                                    Spacer()
                                    if active {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(tint)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(active ? tint.opacity(0.16) : subtleFill)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if store.preferences.particleEffect != .none {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("环境强度")
                                    .font(.system(size: 12))
                                    .foregroundStyle(secondaryInk)
                                Spacer()
                                Text("\(Int((store.preferences.particleIntensity * 100).rounded()))%")
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(secondaryInk)
                            }
                            Slider(
                                value: Binding(
                                    get: { store.preferences.particleIntensity },
                                    set: { store.preferences.particleIntensity = $0 }
                                ),
                                in: 0.2...1.0
                            )
                            .tint(tint)
                        }

                        if store.preferences.particleEffect.supportsManualClear {
                            Button {
                                store.clearAccumulation()
                            } label: {
                                Label(store.preferences.particleEffect.clearActionLabel, systemImage: "wind")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(primaryInk)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Light / Dark Appearance & Accent Glass Palette
            drawerCard {
                VStack(alignment: .leading, spacing: 11) {
                    Text("深色 / 浅色外观")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    HStack(spacing: 6) {
                        ForEach(WallsFlowAppearanceMode.allCases) { mode in
                            let selected = store.preferences.appearanceMode == mode
                            Button {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    store.preferences.appearanceMode = mode
                                }
                            } label: {
                                Text(mode.displayName)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? .white : primaryInk.opacity(0.82))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selected ? tint : subtleFill)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider().overlay(dividerColor)

                    Text("强调色与玻璃质感")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryInk)

                    HStack(spacing: 8) {
                        ForEach(WallsFlowGlassPalette.allCases) { option in
                            let selected = store.preferences.glassPalette == option
                            Button {
                                store.preferences.glassPalette = option
                            } label: {
                                VStack(spacing: 5) {
                                    Circle()
                                        .fill(option.tintColor)
                                        .frame(width: 18, height: 18)
                                    Text(option.displayName.components(separatedBy: " ").first ?? option.displayName)
                                        .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(primaryInk)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected ? option.tintColor.opacity(0.18) : subtleFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(selected ? option.tintColor : Color.clear, lineWidth: 1.2)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // In-Drawer Language Switcher synced immediately with Vela AppLanguage
            drawerCard {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Label("语言切换", systemImage: "globe")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryInk)
                        Spacer()
                        Picker(
                            "语言",
                            selection: Binding<AppLanguage>(
                                get: { settings.appLanguage },
                                set: { settings.setAppLanguage($0) }
                            )
                        ) {
                            Text("跟随系统").tag(AppLanguage.system)
                            ForEach(AppLanguage.bundledLanguages) { lang in
                                Text(lang.nativeName).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .tint(tint)
                    }

                    Text("切换后立即同步至整个 Vela 浏览器与 WallsFlow 界面，无需重启。")
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryInk)
                }
            }

            // Classic mode & browser settings
            drawerCard {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("启用 WallsFlow 动态主页", isOn: binding(\.useWallsFlowHome))
                        .font(.system(size: 13, weight: .medium))
                        .tint(tint)

                    Text("关闭后将切回 Vela 经典极简收藏主页，也可在「设置 ▸ 外观」中随时切换。")
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryInk)

                    Button {
                        onClose()
                        onOpenBrowserAppearance()
                    } label: {
                        HStack {
                            Text("打开浏览器外观设置")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(tint)
                        .padding(.top, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func drawerCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(cardStroke, lineWidth: 0.8)
            )
    }

    private func scheduleCityDebounce(_ raw: String) {
        cityDebounceTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != store.preferences.weatherCity else { return }
        cityDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            applyCity(trimmed, immediate: false)
        }
    }

    private func applyCity(_ raw: String, immediate: Bool) {
        cityDebounceTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.preferences.weatherCity = trimmed
        weather.refreshIfNeeded(city: trimmed, force: immediate)
    }

    private func importFromPhotosPicker(_ item: PhotosPickerItem) {
        isImportingPhoto = true
        Task {
            defer {
                Task { @MainActor in isImportingPhoto = false }
            }
            if let movie = try? await item.loadTransferable(type: WallsFlowPickedMovie.self) {
                await MainActor.run {
                    store.importMedia(from: movie.url)
                    try? FileManager.default.removeItem(at: movie.url)
                }
                return
            }
            if let data = try? await item.loadTransferable(type: Data.self) {
                await MainActor.run {
                    store.importImageData(data, fileExtension: "jpg")
                }
                return
            }
            await MainActor.run {
                store.lastImportError = "无法读取所选相册项目，请改选其他图片或视频。"
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<WallsFlowPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.preferences[keyPath: keyPath] },
            set: { store.preferences[keyPath: keyPath] = $0 }
        )
    }
}
