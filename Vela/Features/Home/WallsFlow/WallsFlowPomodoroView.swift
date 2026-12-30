//
//  WallsFlowPomodoroView.swift
//  Vela
//
//  Browser-native Liquid Glass Pomodoro timer suite:
//  - Sleek horizontal frosted glass pill matching Vela's minimalist aesthetic
//    (replacing the heavy black mechanical watch-dial)
//  - Click-to-expand immersive Focus Modal with editable task label, preset
//    picker, and live progress ring
//  - Persistent Study & Focus Records detail view (today/week/streak cards,
//    7-day trend bar chart, and filterable history timeline)
//

import Observation
import SwiftUI

// MARK: - Focus Timer Engine (with Automatic Study Session Logging)

@MainActor
@Observable
public final class WallsFlowFocusTimer {
    public static let shared = WallsFlowFocusTimer()

    public enum Preset: String, CaseIterable, Identifiable {
        case focus = "专注"
        case shortBreak = "短休"
        case longBreak = "长休"

        public var id: String { rawValue }
        public var minutes: Int {
            switch self {
            case .focus: return 25
            case .shortBreak: return 5
            case .longBreak: return 15
            }
        }

        public var symbolName: String {
            switch self {
            case .focus: return "flame.fill"
            case .shortBreak: return "cup.and.saucer.fill"
            case .longBreak: return "leaf.fill"
            }
        }

        public var next: Preset {
            switch self {
            case .focus: return .shortBreak
            case .shortBreak: return .longBreak
            case .longBreak: return .focus
            }
        }
    }

    public private(set) var activePreset: Preset = .focus
    public private(set) var totalSeconds: Int = 25 * 60
    public private(set) var remainingSeconds: Int = 25 * 60
    public private(set) var isRunning: Bool = false
    public private(set) var completedSessions: Int = 0
    public var currentTaskLabel: String = ""

    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var sessionStartDate: Date?

    public var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return max(0, min(1, 1.0 - (Double(remainingSeconds) / Double(totalSeconds))))
    }

    public var elapsedSeconds: Int {
        max(0, totalSeconds - remainingSeconds)
    }

    public var formattedTime: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    public func selectPreset(_ preset: Preset) {
        pause()
        activePreset = preset
        totalSeconds = preset.minutes * 60
        remainingSeconds = totalSeconds
        sessionStartDate = nil
    }

    public func advancePreset() {
        selectPreset(activePreset.next)
    }

    public func setCustomMinutes(_ minutes: Int) {
        pause()
        let clamped = max(1, min(120, minutes))
        totalSeconds = clamped * 60
        remainingSeconds = totalSeconds
        sessionStartDate = nil
    }

    public func toggleRunning() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }

    public func start() {
        guard !isRunning else { return }
        if remainingSeconds <= 0 {
            remainingSeconds = totalSeconds
        }
        if sessionStartDate == nil {
            sessionStartDate = Date()
        }
        isRunning = true
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isRunning {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, self.isRunning else { break }
                if self.remainingSeconds > 0 {
                    self.remainingSeconds -= 1
                }
                if self.remainingSeconds == 0 {
                    self.finishCurrentSession(early: false)
                    break
                }
            }
        }
    }

    public func pause() {
        isRunning = false
        tickTask?.cancel()
        tickTask = nil
    }

    public func reset() {
        pause()
        remainingSeconds = totalSeconds
        sessionStartDate = nil
    }

    /// Saves the current session to study history (used both on natural 00:00
    /// completion and when the user manually clicks "提前完成并记录").
    public func finishCurrentSession(early: Bool) {
        pause()
        let elapsedMins = early
            ? max(1, Int((Double(elapsedSeconds) / 60.0).rounded()))
            : max(1, totalSeconds / 60)
        if !early || elapsedSeconds >= 60 {
            let record = WallsFlowFocusSessionRecord(
                startedAt: sessionStartDate ?? Date().addingTimeInterval(TimeInterval(-elapsedMins * 60)),
                completedAt: Date(),
                durationMinutes: elapsedMins,
                presetName: activePreset.rawValue,
                taskTitle: currentTaskLabel.trimmingCharacters(in: .whitespacesAndNewlines),
                isFocusSession: activePreset == .focus
            )
            WallsFlowStore.shared.recordFocusSession(record)
            if activePreset == .focus {
                completedSessions += 1
            }
        }
        remainingSeconds = totalSeconds
        sessionStartDate = nil
    }
}

// MARK: - Compact Browser Glass Pill Pomodoro (On-Canvas Widget)

struct WallsFlowPomodoroPill: View {
    let timer: WallsFlowFocusTimer
    let glassPalette: WallsFlowGlassPalette
    let isLightTheme: Bool
    let compact: Bool
    let onExpand: () -> Void
    let onOpenHistory: () -> Void

    private var primaryInk: Color { isLightTheme ? Color(red: 0.10, green: 0.12, blue: 0.16) : .white }
    private var secondaryInk: Color { isLightTheme ? Color(red: 0.10, green: 0.12, blue: 0.16).opacity(0.62) : Color.white.opacity(0.68) }

    var body: some View {
        HStack(spacing: compact ? 8 : 11) {
            // Smooth liquid-glass circular progress ring
            Button(action: onExpand) {
                ZStack {
                    Circle()
                        .stroke(primaryInk.opacity(0.14), lineWidth: 2.8)
                    Circle()
                        .trim(from: 0, to: max(0.03, timer.progress))
                        .stroke(
                            AngularGradient(
                                colors: [glassPalette.tintColor, glassPalette.accentColor, glassPalette.tintColor],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.35), value: timer.progress)

                    Image(systemName: timer.activePreset.symbolName)
                        .font(.system(size: compact ? 11 : 12.5, weight: .semibold))
                        .foregroundStyle(timer.isRunning ? glassPalette.accentColor : primaryInk.opacity(0.84))
                }
                .frame(width: compact ? 30 : 34, height: compact ? 30 : 34)
            }
            .buttonStyle(.plain)
            .help("放大进入专注模式")

            // Monospaced countdown & subtitle
            Button(action: onExpand) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(timer.formattedTime)
                        .font(.system(size: compact ? 16 : 19, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(primaryInk)

                    let subtitle = timer.currentTaskLabel.isEmpty
                        ? "\(timer.activePreset.rawValue) · \(timer.isRunning ? "进行中" : "点击放大")"
                        : timer.currentTaskLabel
                    Text(subtitle)
                        .font(.system(size: compact ? 9.5 : 10.5, weight: .medium))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                        .frame(maxWidth: compact ? 74 : 108, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            .help("放大进入沉浸专注界面")

            // Crisp browser-style action icons
            HStack(spacing: compact ? 4 : 6) {
                pillButton(
                    symbol: timer.isRunning ? "pause.fill" : "play.fill",
                    highlighted: timer.isRunning,
                    help: timer.isRunning ? "暂停计时" : "开始专注"
                ) {
                    timer.toggleRunning()
                }

                pillButton(
                    symbol: "arrow.up.left.and.arrow.down.right",
                    highlighted: false,
                    help: "放大专注视图"
                ) {
                    onExpand()
                }

                pillButton(
                    symbol: "chart.bar.xaxis",
                    highlighted: false,
                    help: "查看学习记录详情"
                ) {
                    onOpenHistory()
                }
            }
        }
        .padding(.leading, compact ? 10 : 12)
        .padding(.trailing, compact ? 8 : 10)
        .frame(height: compact ? 46 : 54)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, isLightTheme ? .light : .dark)
            Capsule(style: .continuous)
                .fill(isLightTheme ? Color.white.opacity(0.42) : Color.black.opacity(0.36))
            Capsule(style: .continuous)
                .strokeBorder(
                    isLightTheme ? Color.white.opacity(0.75) : Color.white.opacity(0.18),
                    lineWidth: 0.9
                )
        }
        .shadow(color: Color.black.opacity(isLightTheme ? 0.12 : 0.30), radius: 14, y: 5)
    }

    private func pillButton(
        symbol: String,
        highlighted: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .foregroundStyle(highlighted ? .white : primaryInk.opacity(0.86))
                .frame(width: compact ? 28 : 30, height: compact ? 28 : 30)
                .background(
                    Circle()
                        .fill(highlighted ? glassPalette.tintColor : primaryInk.opacity(isLightTheme ? 0.08 : 0.12))
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Expanded Immersive Focus Modal

struct WallsFlowPomodoroExpandedSheet: View {
    @Environment(\.dismiss) private var dismiss

    let timer: WallsFlowFocusTimer
    let store: WallsFlowStore
    let glassPalette: WallsFlowGlassPalette
    let isLightTheme: Bool

    @State private var selectedPage: Int = 0
    @State private var customMinutes: Double = 25

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $selectedPage) {
                    Text("沉浸专注").tag(0)
                    Text("学习记录").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 12)

                if selectedPage == 0 {
                    focusStage
                } else {
                    WallsFlowStudyHistoryContent(
                        store: store,
                        glassPalette: glassPalette
                    )
                }
            }
            .navigationTitle(selectedPage == 0 ? "专注番茄钟" : "学习记录详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(isLightTheme ? .light : .dark)
        .onAppear {
            customMinutes = Double(max(5, min(90, timer.totalSeconds / 60)))
        }
    }

    private var focusStage: some View {
        ScrollView {
            VStack(spacing: 22) {
                // Preset selector pills
                HStack(spacing: 8) {
                    ForEach(WallsFlowFocusTimer.Preset.allCases) { preset in
                        let active = timer.activePreset == preset
                        Button {
                            timer.selectPreset(preset)
                            customMinutes = Double(preset.minutes)
                        } label: {
                            Label(preset.rawValue, systemImage: preset.symbolName)
                                .font(.system(size: 13, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? .white : .primary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(active ? glassPalette.tintColor : Color.primary.opacity(0.08))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)

                // Large serene glass progress ring
                ZStack {
                    Circle()
                        .fill(glassPalette.tintColor.opacity(0.06))
                    Circle()
                        .stroke(Color.primary.opacity(0.10), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: max(0.015, timer.progress))
                        .stroke(
                            AngularGradient(
                                colors: [glassPalette.tintColor, glassPalette.accentColor, glassPalette.tintColor],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.35), value: timer.progress)

                    VStack(spacing: 6) {
                        Text(timer.formattedTime)
                            .font(.system(size: 54, weight: .bold, design: .rounded).monospacedDigit())
                        Text(timer.activePreset.rawValue + (timer.isRunning ? "进行中" : "已暂停"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("今日已专注 \(store.todayFocusMinutes) 分钟")
                            .font(.caption)
                            .foregroundStyle(glassPalette.tintColor)
                            .padding(.top, 2)
                    }
                }
                .frame(width: 240, height: 240)

                // Editable current study/focus task label
                HStack(spacing: 10) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(glassPalette.tintColor)
                    TextField(
                        "输入本次专注任务（如：刷题、阅读、写代码）",
                        text: Binding(
                            get: { timer.currentTaskLabel },
                            set: { timer.currentTaskLabel = $0 }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(maxWidth: 380)

                // Primary controls
                HStack(spacing: 16) {
                    Button {
                        timer.reset()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 48, height: 48)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("重置计时")

                    Button {
                        timer.toggleRunning()
                    } label: {
                        Label(timer.isRunning ? "暂停专注" : "开始专注", systemImage: timer.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 28)
                            .frame(height: 50)
                            .background(glassPalette.tintColor, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        timer.finishCurrentSession(early: true)
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(timer.elapsedSeconds >= 60 ? glassPalette.tintColor : .secondary)
                            .frame(width: 48, height: 48)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(timer.elapsedSeconds < 60)
                    .help("提前完成并写入学习记录（需至少专注 1 分钟）")
                }

                // Custom duration slider
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("自定义时长")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(customMinutes)) 分钟")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(glassPalette.tintColor)
                    }
                    Slider(value: $customMinutes, in: 5...90, step: 5) { editing in
                        if !editing {
                            timer.setCustomMinutes(Int(customMinutes))
                        }
                    }
                    .tint(glassPalette.tintColor)
                }
                .padding(14)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .frame(maxWidth: 380)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Study Records Detail Sheet & Reusable Content

struct WallsFlowStudyHistorySheet: View {
    @Environment(\.dismiss) private var dismiss

    let store: WallsFlowStore
    let glassPalette: WallsFlowGlassPalette
    let isLightTheme: Bool

    var body: some View {
        NavigationStack {
            WallsFlowStudyHistoryContent(store: store, glassPalette: glassPalette)
                .navigationTitle("学习记录详情")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                    }
                }
        }
        .preferredColorScheme(isLightTheme ? .light : .dark)
    }
}

struct WallsFlowStudyHistoryContent: View {
    let store: WallsFlowStore
    let glassPalette: WallsFlowGlassPalette

    @State private var filterFocusOnly: Bool = false

    private var filteredRecords: [WallsFlowFocusSessionRecord] {
        filterFocusOnly
            ? store.preferences.focusHistory.filter(\.isFocusSession)
            : store.preferences.focusHistory
    }

    var body: some View {
        let buckets = store.last7DaysStudyBuckets()
        let maxBucket = max(25, buckets.map(\.minutes).max() ?? 25)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 3 summary metric cards
                HStack(spacing: 10) {
                    metricCard(title: "今日专注", value: "\(store.todayFocusMinutes)", unit: "分钟", symbol: "sun.max.fill")
                    metricCard(title: "近 7 天", value: "\(store.weekFocusMinutes)", unit: "分钟", symbol: "calendar")
                    metricCard(title: "连续打卡", value: "\(store.currentStudyStreakDays)", unit: "天", symbol: "flame.fill")
                }

                // 7-day trend bar chart
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("最近 7 天学习趋势")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("累计 \(store.totalFocusMinutes) 分钟")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(buckets) { bucket in
                            VStack(spacing: 6) {
                                if bucket.minutes > 0 {
                                    Text("\(bucket.minutes)m")
                                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(bucket.isToday ? glassPalette.tintColor : .secondary)
                                } else {
                                    Text(" ")
                                        .font(.system(size: 10))
                                }

                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        bucket.minutes > 0
                                            ? (bucket.isToday ? glassPalette.tintColor : glassPalette.tintColor.opacity(0.45))
                                            : Color.primary.opacity(0.08)
                                    )
                                    .frame(
                                        maxWidth: .infinity,
                                        minHeight: 8,
                                        maxHeight: max(8, CGFloat(bucket.minutes) / CGFloat(maxBucket) * 86)
                                    )

                                Text(bucket.label)
                                    .font(.system(size: 11, weight: bucket.isToday ? .semibold : .regular))
                                    .foregroundStyle(bucket.isToday ? .primary : .secondary)
                            }
                        }
                    }
                    .frame(height: 128, alignment: .bottom)
                }
                .padding(14)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Filter & clear bar
                HStack {
                    Text("专注记录明细（\(filteredRecords.count)）")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Toggle("仅看专注", isOn: $filterFocusOnly)
                        .toggleStyle(.button)
                        .controlSize(.mini)
                        .tint(glassPalette.tintColor)
                }

                if filteredRecords.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("还没有学习记录")
                            .font(.subheadline.weight(.medium))
                        Text("完成一次番茄钟专注（或在放大面板中专注满 1 分钟后点击「完成」）就会自动记录在这里。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredRecords) { item in
                            HStack(spacing: 12) {
                                Image(systemName: item.isFocusSession ? "flame.fill" : "cup.and.saucer.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(item.isFocusSession ? glassPalette.tintColor : .secondary)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        (item.isFocusSession ? glassPalette.tintColor : Color.primary).opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.taskTitle.isEmpty ? "\(item.presetName)时段" : item.taskTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text("\(item.presetName) · \(item.completedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Text("\(item.durationMinutes) 分钟")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(glassPalette.tintColor)

                                Button {
                                    store.removeFocusSession(id: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private func metricCard(title: String, value: String, unit: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(glassPalette.tintColor)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}
