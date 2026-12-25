import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SpectreloWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        StartFocusWidget()
        FocusLiveActivity()
    }
}

private let mint = Color(red: 0.49, green: 0.91, blue: 0.82)
private let brand = Color(red: 0.08, green: 0.1, blue: 0.3)
private typealias FocusTime = FocusAttributes.ContentState

struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusAttributes.self) { context in
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "timer").font(.title2.weight(.semibold)).foregroundStyle(mint)
                    Title(state: context.state, over: context.isStale)
                    Spacer(minLength: 8)
                    Clock(state: context.state).font(.system(size: 34, weight: .semibold, design: .rounded)).frame(maxWidth: 130, alignment: .trailing)
                }
                Progress(state: context.state)
                if !context.isStale { Buttons(state: context.state) }
            }
            .padding(16)
            .foregroundStyle(.white)
            .activityBackgroundTint(brand.opacity(0.72))
            .activitySystemActionForegroundColor(.white)
            .modifier(Language(state: context.state))
            .widgetURL(URL(string: "spectrelo://focus"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Title(state: context.state, over: context.isStale).padding(.leading, 6) }
                DynamicIslandExpandedRegion(.trailing) {
                    Clock(state: context.state).font(.system(.title, design: .rounded, weight: .semibold)).foregroundStyle(mint).frame(maxWidth: 110, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        Progress(state: context.state)
                        if !context.isStale { Buttons(state: context.state) }
                    }.modifier(Language(state: context.state))
                }
            } compactLeading: {
                Image(systemName: context.state.pausedAt == nil ? "timer" : "pause.fill").foregroundStyle(mint)
            } compactTrailing: {
                Clock(state: context.state).font(.system(.body, design: .rounded, weight: .semibold)).foregroundStyle(mint).frame(maxWidth: 56)
            } minimal: {
                Image(systemName: context.state.pausedAt == nil ? "timer" : "pause.fill").foregroundStyle(mint)
            }
            .keylineTint(mint)
            .widgetURL(URL(string: "spectrelo://focus"))
        }
    }
}

private struct Language: ViewModifier {
    let state: FocusTime
    func body(content: Content) -> some View {
        content.environment(\.layoutDirection, state.rtl ? .rightToLeft : .leftToRight)
            .environment(\.locale, Locale(identifier: state.labels["locale"] ?? "en"))
    }
}

private struct Title: View {
    let state: FocusTime
    let over: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(over ? state.labels["completeTitle"] ?? "Focus complete" : state.pausedAt != nil ? state.labels["paused"] ?? "Paused" : state.labels["focusTitle"] ?? "Focus").font(.headline)
            if let course = state.course { Text(course).font(.subheadline).opacity(0.8).lineLimit(1) }
        }
    }
}

/// The system counts, so the time moves every second without waking the app.
private struct Clock: View {
    let state: FocusTime
    var body: some View {
        Group {
            if let end = state.end {
                Text(timerInterval: min(state.start, end)...end, pauseTime: state.pausedAt, countsDown: true)
            } else if let paused = state.pausedAt {
                Text(timerInterval: min(state.start, paused)...paused, pauseTime: paused, countsDown: false)
            } else {
                Text(state.start, style: .timer)
            }
        }
        .monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.6)
    }
}

private struct Progress: View {
    let state: FocusTime
    var body: some View {
        if let end = state.end {
            if let paused = state.pausedAt {
                ProgressView(value: min(1, max(0, end.timeIntervalSince(paused) / max(1, end.timeIntervalSince(state.start))))).tint(mint)
            } else {
                ProgressView(timerInterval: min(state.start, end)...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }.tint(mint)
            }
        }
    }
}

private struct Buttons: View {
    let state: FocusTime
    var body: some View {
        HStack(spacing: 8) {
            if state.pausedAt == nil { button("pause", "Pause") } else { button("resume", "Resume") }
            if state.end != nil { button("extend", "+5 min") }
            button("stop", "Finish")
        }
    }

    private func button(_ action: String, _ fallback: String) -> some View {
        Button(intent: FocusIntent(action)) {
            Text(state.labels[action] ?? fallback).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.white)
    }
}
