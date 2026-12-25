import AppIntents
import SwiftUI
import WidgetKit

@main
struct AdminWidgets: WidgetBundle {
    var body: some Widget {
        SalesWidget()
        OrdersWidget()
    }
}

struct SalesEntry: TimelineEntry {
    let date: Date
    let numbers: SalesNumbers?
    let signedIn: Bool
}

/// Edit Widget: only for a phone where the app and its widgets share nothing (WebController.widgetCode copies the code).
struct SalesSettings: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Sales"
    static let description = IntentDescription("Only needed when the widget asks for it")
    @Parameter(title: "Widget code") var code: String?

    var key: String? { SalesKey.current ?? code.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
}

struct SalesProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SalesEntry { SalesEntry(date: .now, numbers: .sample, signedIn: true) }

    func snapshot(for settings: SalesSettings, in context: Context) async -> SalesEntry {
        context.isPreview ? placeholder(in: context) : SalesEntry(date: .now, numbers: settings.key == nil ? nil : SalesNumbers.kept, signedIn: settings.key != nil)
    }

    /// iOS gives a widget a few dozen updates a day: a quarter of an hour is what it is asked for, it may take longer.
    func timeline(for settings: SalesSettings, in context: Context) async -> Timeline<SalesEntry> {
        let numbers = await SalesNumbers.fetch(settings.key)
        return Timeline(entries: [SalesEntry(date: .now, numbers: numbers, signedIn: settings.key != nil)], policy: .after(.now + 15 * 60))
    }
}

private let green = Color(red: 0.49, green: 0.91, blue: 0.70)
private let amber = Color(red: 1, green: 0.79, blue: 0.36)
private let night = LinearGradient(colors: [Color(red: 0.13, green: 0.17, blue: 0.42), Color(red: 0.06, green: 0.07, blue: 0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)

struct SalesWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "sales", intent: SalesSettings.self, provider: SalesProvider()) { SalesView(entry: $0) }
            .configurationDisplayName("Sales")
            .description("Money today and this week, orders and what needs you")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct OrdersWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "orders", intent: SalesSettings.self, provider: SalesProvider()) { OrdersView(entry: $0) }
            .configurationDisplayName("Latest orders")
            .description("The newest orders with their amount and whether they are paid")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

private func orders(_ n: Int) -> String { n == 1 ? "1 order" : "\(n) orders" }

private struct SalesView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SalesEntry

    var body: some View {
        Group {
            if let n = entry.numbers { filled(n) } else { SignInFirst(signedIn: entry.signedIn).modifier(Night(plain: lock)) }
        }
        .widgetURL(URL(string: "spectrelo-admin://dashboard"))
    }

    private var lock: Bool { [.accessoryRectangular, .accessoryInline, .accessoryCircular].contains(family) }

    @ViewBuilder private func filled(_ n: SalesNumbers) -> some View {
        switch family {
        case .accessoryInline: Text("\(SalesNumbers.money(n.today.amount, short: true)) · \(orders(n.today.orders))").privacySensitive()
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(n.today.orders)").font(.title2.weight(.bold)).minimumScaleFactor(0.6).widgetAccentable().privacySensitive()
                    Text("today").font(.caption2)
                }
            }
            .accessibilityElement(children: .combine)
            .modifier(Night(plain: true))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Sales today").font(.caption)
                Text(SalesNumbers.money(n.today.amount, short: true)).font(.title2.weight(.bold)).minimumScaleFactor(0.7).widgetAccentable().privacySensitive()
                Text(orders(n.today.orders) + (n.waiting > 0 ? " · \(n.waiting) unpaid" : "")).font(.caption).privacySensitive()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(Night(plain: true))
        case .systemSmall: today(n).modifier(Night())
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                today(n)
                VStack(alignment: .leading, spacing: 6) {
                    Text("7 days").font(.caption.weight(.semibold)).opacity(0.75)
                    Text(SalesNumbers.money(n.week.amount, short: true)).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).privacySensitive()
                    Bars(days: n.days)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .modifier(Night())
        default:
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    figure("Today", n.today)
                    figure("7 days", n.week)
                    figure("30 days", n.month)
                }
                Bars(days: n.days).frame(maxHeight: 74)
                todo(n)
                Divider().overlay(.white.opacity(0.25))
                Rows(list: Array(n.latest.prefix(3)))
                Spacer(minLength: 0)
                Stamp(at: n.at)
            }
            .modifier(Night())
        }
    }

    private func today(_ n: SalesNumbers) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Sales today").font(.caption.weight(.semibold)).foregroundStyle(green).widgetAccentable()
            Text(SalesNumbers.money(n.today.amount, short: true)).font(.system(size: 32, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText()).privacySensitive()
            Text(orders(n.today.orders)).font(.subheadline.weight(.medium)).privacySensitive()
            Spacer(minLength: 0)
            todo(n)
            Stamp(at: n.at)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Only what is waiting; nothing waiting says so.
    @ViewBuilder private func todo(_ n: SalesNumbers) -> some View {
        let parts = [n.waiting > 0 ? "\(n.waiting) unpaid" : nil, n.attention > 0 ? "\(n.attention) to check" : nil].compactMap { $0 }
        Label(parts.isEmpty ? "All clear" : parts.joined(separator: " · "), systemImage: parts.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .font(.caption.weight(.semibold)).foregroundStyle(n.attention > 0 ? amber : .white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
    }

    private func figure(_ name: String, _ sum: SalesNumbers.Sum) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption.weight(.semibold)).foregroundStyle(green).widgetAccentable()
            Text(SalesNumbers.money(sum.amount, short: true)).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.5).privacySensitive()
            Text(orders(sum.orders)).font(.caption).opacity(0.8).lineLimit(1).privacySensitive()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Seven days of money, today last.
private struct Bars: View {
    let days: [SalesNumbers.Day]

    var body: some View {
        let top = max(1, days.map(\.total).max() ?? 1)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(days, id: \.day) { d in
                VStack(spacing: 3) {
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 3).fill(d.day == days.last?.day ? AnyShapeStyle(green) : AnyShapeStyle(.white.opacity(0.35)))
                            .frame(height: max(3, space.size.height * CGFloat(max(0, d.total)) / CGFloat(top)))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    Text(d.day.suffix(2)).font(.system(size: 9)).opacity(0.7)
                }
            }
        }
        .privacySensitive()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sales of the last seven days")
    }
}

private struct OrdersView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SalesEntry

    var body: some View {
        Group {
            if let n = entry.numbers {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Latest orders").font(.caption.weight(.semibold)).foregroundStyle(green).widgetAccentable()
                        Spacer()
                        Stamp(at: n.at)
                    }
                    if n.latest.isEmpty { Text("No orders yet").font(.subheadline) }
                    Rows(list: Array(n.latest.prefix(family == .systemLarge ? 6 : 3)))
                    Spacer(minLength: 0)
                }
            } else {
                SignInFirst(signedIn: entry.signedIn)
            }
        }
        .modifier(Night())
        .widgetURL(URL(string: "spectrelo-admin://orders"))
    }
}

private struct Rows: View {
    let list: [SalesNumbers.Latest]

    private func word(_ status: String) -> (String, Color) {
        switch status {
        case "paid": ("Paid", green)
        case "pending": ("Unpaid", amber)
        case "failed": ("Failed", Color(red: 1, green: 0.55, blue: 0.5))
        default: (status.replacingOccurrences(of: "_", with: " ").capitalized, .white.opacity(0.7))
        }
    }

    var body: some View {
        ForEach(list) { o in
            let (text, colour) = word(o.status)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(o.item + (o.more > 0 ? " +\(o.more)" : "")).font(.subheadline.weight(.medium)).lineLimit(1)
                    if let at = o.at { Text(at, format: .dateTime.day().month(.abbreviated).hour().minute()).font(.caption2).opacity(0.7) }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(SalesNumbers.money(o.amount, o.currency)).font(.subheadline.weight(.bold))
                    Text(text).font(.caption2.weight(.semibold)).foregroundStyle(colour)
                }
            }
            .privacySensitive()
            .accessibilityElement(children: .combine)
        }
    }
}

/// When the numbers are from.
private struct Stamp: View {
    let at: Date
    var body: some View { Text(at, format: Calendar.current.isDateInToday(at) ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated).hour().minute()).font(.system(size: 10)).opacity(0.6).lineLimit(1) }
}

private struct SignInFirst: View {
    let signedIn: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: signedIn ? "wifi.slash" : "lock.fill").widgetAccentable()
            Text(signedIn ? "No numbers yet. Open Spectrelo Admin" : "Not connected yet. In Spectrelo Admin: account button, Connect widget").font(.subheadline.weight(.medium)).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct Night: ViewModifier {
    var plain = false
    func body(content: Content) -> some View {
        content.foregroundStyle(plain ? AnyShapeStyle(.primary) : AnyShapeStyle(.white)).containerBackground(for: .widget) { if !plain { night } }
    }
}

private extension SalesNumbers {
    /// Only for Apple's widget gallery: plainly round numbers.
    static let sample = SalesNumbers(
        at: .now, today: Sum(amount: 100_000, orders: 2), week: Sum(amount: 700_000, orders: 14), month: Sum(amount: 3_000_000, orders: 60),
        days: (1...7).map { Day(day: "2026-01-0\($0)", total: $0 * 25_000, orders: $0) }, waiting: 1, attention: 0,
        latest: (1...6).map { Latest(id: "\($0)", number: "SP-\($0)", status: $0 == 2 ? "pending" : "paid", amount: 50_000, currency: "BDT", item: "Example item", more: 0, at: .now) })
}
