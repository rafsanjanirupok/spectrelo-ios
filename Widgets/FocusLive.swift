import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

@main
struct SpectreloWidgets: WidgetBundle {
    var body: some Widget { FocusLive() }
}

private typealias Focus = FocusAttributes.ContentState
private let night = Color(red: 0.078, green: 0.102, blue: 0.2), field = Color(red: 0.204, green: 0.278, blue: 0.788)

private extension FocusAttributes.ContentState {
    var light: Color { Color(red: Double(colour >> 16 & 255) / 255, green: Double(colour >> 8 & 255) / 255, blue: Double(colour & 255) / 255) }
    func word(_ key: String) -> String { words[key] ?? "" }
}

/// The app's letters: Inter, with Kalpurush for Bangla and IBM Plex Sans Arabic for Arabic.
private func letters(_ size: CGFloat, _ weight: String = "SemiBold") -> Font {
    let next = [UIFontDescriptor(name: "Kalpurush", size: size), UIFontDescriptor(name: "IBMPlexSansArabic-\(weight)", size: size)]
    return Font(UIFont(descriptor: UIFontDescriptor(name: "Inter-\(weight)", size: size).addingAttributes([.cascadeList: next]), size: size) as CTFont)
}

struct FocusLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusAttributes.self) { c in
            Card(s: c.state, isOver: c.isStale).padding(16)
                .activityBackgroundTint(field).activitySystemActionForegroundColor(.white).widgetURL(URL(string: "spectrelo://focus"))
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { Card(s: c.state, isOver: c.isStale).padding(.horizontal, 4).padding(.bottom, 4) }
            } compactLeading: {
                Ring(s: c.state, isOver: c.isStale).frame(width: 22, height: 22)
            } compactTrailing: {
                Clock(s: c.state, isOver: c.isStale, size: 15).foregroundStyle(c.state.light).frame(maxWidth: 58)
            } minimal: {
                Ring(s: c.state, isOver: c.isStale).frame(width: 22, height: 22)
            }
            .keylineTint(c.state.light).widgetURL(URL(string: "spectrelo://focus"))
        }
    }
}

/// The same card on the Lock Screen and in the opened island.
private struct Card: View {
    let s: Focus, isOver: Bool
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Ring(s: s, isOver: isOver).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: s.title).font(letters(17)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(verbatim: isOver ? s.word("over") : s.left != nil ? s.word("paused") : s.subject).font(letters(14, "Medium")).opacity(0.85).lineLimit(1)
                }
                Spacer(minLength: 8)
                Clock(s: s, isOver: isOver, size: 28).foregroundStyle(s.light).frame(maxWidth: s.end.timeIntervalSince(s.start) < 3600 ? 84 : 116, alignment: .trailing)
            }
            HStack(spacing: 8) {
                if !isOver { button(.hold, s.word(s.left == nil ? "pause" : "go")) }
                if s.isOpen != true { button(.more, s.word("more")) }
                button(.finish, s.word("done"), isMain: true)
            }
        }
        .foregroundStyle(.white)
        .environment(\.locale, Locale(identifier: s.language)).environment(\.layoutDirection, s.isRightToLeft ? .rightToLeft : .leftToRight)
    }
    private func button(_ act: FocusIntent.Act, _ name: String, isMain: Bool = false) -> some View {
        Button(intent: FocusIntent(act)) {
            Text(verbatim: name).font(letters(15)).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isMain ? night : .white).background(isMain ? s.light : .white.opacity(0.2), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// The system counts: the numbers and the ring move without waking the app.
private struct Clock: View {
    let s: Focus, isOver: Bool, size: CGFloat
    var body: some View {
        Group {
            if isOver { Text(Duration.zero, format: .time(pattern: .minuteSecond)) }
            else if let left = s.left { Text(Duration.seconds(left.rounded()), format: .time(pattern: .minuteSecond)) }
            else { Text(timerInterval: s.start...max(s.start, s.end), countsDown: s.isOpen != true) }
        }
        .font(letters(size).monospacedDigit()).multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.6)
        .environment(\.locale, Locale(identifier: s.language))
    }
}

private struct Ring: View {
    let s: Focus, isOver: Bool
    var body: some View {
        if isOver { Image(systemName: "checkmark.circle.fill").resizable().foregroundStyle(s.light) }
        else if s.left != nil { Image(systemName: "pause.circle.fill").resizable().foregroundStyle(s.light) }
        else if s.isOpen == true { Image(systemName: "stopwatch.fill").resizable().scaledToFit().foregroundStyle(s.light) }
        else {
            ProgressView(timerInterval: s.start...max(s.start, s.end), countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.circular).tint(s.light)
        }
    }
}
