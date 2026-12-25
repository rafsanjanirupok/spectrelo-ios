import AppIntents
import SwiftUI
import WidgetKit

// The Home Screen and Lock Screen widgets: Today (verse, reviews, what is next) and Start Focus. Same content rules as
// Android's (mobile/android/.../widget); the verse list is the same file.

private struct Verses: Decodable {
    struct Verse: Decodable { let ref, surahEn, surahAr, ar, en, bn: String }
    let verses: [Verse]
    let general: [String: [String]]
    let slotHours: Int

    static let all: Verses? = Bundle.main.url(forResource: "verses", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Verses.self, from: $0) }

    /// slotIndex() of web/src/features/today/motivation.ts, so the app and the widget show the same verse.
    private static func index(_ day: Int, _ slot: Int, _ perDay: Int, _ count: Int) -> Int { ((day * perDay + slot) * 7 % count + count) % count }

    func verse(_ at: Date) -> Verse? {
        let hour = Calendar.current.component(.hour, from: at)
        return verses.isEmpty ? nil : verses[Self.index(epochDay(at), hour / slotHours, max(1, 24 / slotHours), verses.count)]
    }

    func line(_ lang: String, _ at: Date) -> String? {
        guard let list = general[lang] ?? general["en"], !list.isEmpty else { return nil }
        return list[Self.index(epochDay(at), 0, 1, list.count)]
    }
}

/// Days since 1970 of the date the phone's calendar shows.
private func epochDay(_ date: Date) -> Int {
    var utc = Calendar(identifier: .gregorian), here = utc
    utc.timeZone = TimeZone(identifier: "UTC")!
    here.timeZone = .current
    return Int((utc.date(from: here.dateComponents([.year, .month, .day], from: date))!.timeIntervalSince1970 / 86_400).rounded(.down))
}

/// The widget's few words, in the app's language (which may not be the phone's).
private struct Words {
    let lang: String
    var locale: Locale { Locale(identifier: lang) }
    private func pick(_ en: String, _ bn: String, _ ar: String) -> String { lang == "bn" ? bn : lang == "ar" ? ar : en }
    func number(_ n: Int) -> String { n.formatted(.number.grouping(.never).locale(locale)) }

    var today: String { pick("Today", "আজ", "اليوم") }
    var startFocus: String { pick("Start Focus", "ফোকাস শুরু", "ابدأ التركيز") }
    var signIn: String { pick("Open Spectrelo to sign in", "সাইন ইন করতে Spectrelo খুলুন", "افتح Spectrelo لتسجيل الدخول") }
    var unknown: String { pick("Open Spectrelo to see reviews", "রিভিউ দেখতে Spectrelo খুলুন", "افتح Spectrelo لرؤية المراجعات") }
    var none: String { pick("No reviews due", "কোনো রিভিউ বাকি নেই", "لا توجد مراجعات مستحقة") }

    func minutes(_ n: Int?) -> String {
        guard let n else { return pick("Stopwatch", "স্টপওয়াচ", "ساعة إيقاف") }
        return pick("\(n) min", "\(number(n)) মিনিট", "\(number(n)) دقيقة")
    }

    func due(_ n: Int) -> String {
        guard n > 0 else { return none }
        let few = (3...10).contains(n % 100)
        return pick(n == 1 ? "1 review due" : "\(n) reviews due", "\(number(n))টি রিভিউ বাকি",
                    n == 1 ? "مراجعة واحدة مستحقة" : n == 2 ? "مراجعتان مستحقتان" : few ? "\(number(n)) مراجعات مستحقة" : "\(number(n)) مراجعة مستحقة")
    }

    func kind(_ next: StudySnapshot.Next) -> String { next.kind == "assessment" ? pick("Assessment", "মূল্যায়ন", "تقييم") : pick("Task", "কাজ", "مهمة") }

    func when(_ next: StudySnapshot.Next, _ now: Date) -> String? {
        let parts = (next.dueDate ?? "").split(separator: "-").compactMap { Int($0) }
        let clock = (next.dueTime ?? "").split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3, let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: clock.first ?? 0, minute: clock.last ?? 0)) else { return nil }
        let days = epochDay(date) - epochDay(now)
        if days < 0 { return pick("overdue", "সময় পেরিয়েছে", "متأخر") }
        let day = days == 0 ? pick("today", "আজ", "اليوم") : days == 1 ? pick("tomorrow", "আগামীকাল", "غدًا") : date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
        return clock.count == 2 ? day + " " + date.formatted(.dateTime.hour().minute().locale(locale)) : day
    }

    func reference(_ v: Verses.Verse) -> String { pick("\(v.surahEn) \(v.ref)", "সূরা \(v.surahEn) \(v.ref)", "سورة \(v.surahAr) \(v.ref)") }
}

struct StudyEntry: TimelineEntry {
    let date: Date
    let study: StudySnapshot
}

struct StudyProvider: TimelineProvider {
    func placeholder(in context: Context) -> StudyEntry { StudyEntry(date: .now, study: .load()) }
    func getSnapshot(in context: Context, completion: @escaping (StudyEntry) -> Void) { completion(placeholder(in: context)) }

    /// The verse changes every six hours and "today" at midnight; the number goes when a further review falls due.
    func getTimeline(in context: Context, completion: @escaping (Timeline<StudyEntry>) -> Void) {
        let study = StudySnapshot.load(), now = Date(), calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        var dates = (1...12).compactMap { calendar.date(byAdding: .hour, value: $0 % 4 * 6, to: calendar.date(byAdding: .day, value: $0 / 4, to: start)!) }
        if let at = study.nextReviewAt { dates.append(Date(timeIntervalSince1970: at / 1000 + 1)) }
        let entries = [now] + dates.filter { $0 > now }.sorted()
        completion(Timeline(entries: entries.map { StudyEntry(date: $0, study: study) }, policy: .atEnd))
    }
}

private let mint = Color(red: 0.49, green: 0.91, blue: 0.82)
private let sky = LinearGradient(colors: [Color(red: 0.24, green: 0.33, blue: 0.86), Color(red: 0.1, green: 0.12, blue: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing)

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: StudyProvider()) { TodayView(entry: $0) }
            .configurationDisplayName("Today")
            .description("Verse of the day, due reviews and what is next")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct StartFocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "focus", provider: StudyProvider()) { FocusView(entry: $0) }
            .configurationDisplayName("Start Focus")
            .description("Start a Focus session with one tap")
            .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StudyEntry
    private var study: StudySnapshot { entry.study }
    private var words: Words { Words(lang: study.lang) }

    var body: some View {
        content
            .environment(\.layoutDirection, study.lang == "ar" ? .rightToLeft : .leftToRight)
            .environment(\.locale, words.locale)
            .widgetURL(URL(string: "spectrelo://today"))
    }

    /// Nil when the number can't be known: then the words say so, never an old number.
    private var due: Int? { study.signedIn && !study.reviewsStale(entry.date) ? study.dueReviews : nil }
    private var status: String { !study.signedIn ? words.signIn : due.map(words.due) ?? words.unknown }
    /// The app could not tell the widget anything (or was never opened): the widget is then only the verse and Focus.
    private var knows: Bool { AppGroup.folder != nil || AppGroup.data(StudySnapshot.file) != nil }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline: Text(knows ? status : words.today)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(knows ? status : words.today).font(.headline).widgetAccentable().lineLimit(2).minimumScaleFactor(0.8)
                if let next = study.next { Text(next.title).lineLimit(1).privacySensitive() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 4) {
                Label(words.today, systemImage: "book.fill").font(.caption.weight(.semibold)).foregroundStyle(mint).widgetAccentable()
                Spacer(minLength: 0)
                if knows {
                    if let due, due > 0 { Text(words.number(due)).font(.system(size: 44, weight: .bold, design: .rounded)).contentTransition(.numericText()).widgetAccentable() }
                    Text(status).font(.subheadline.weight(.medium)).lineLimit(3).minimumScaleFactor(0.8)
                    if let next = study.next { Text(next.title).font(.caption).opacity(0.75).lineLimit(1).privacySensitive() }
                } else {
                    Motivation(study: study, date: entry.date, words: words, size: 17, meaning: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .modifier(OnBrand())
        default:
            VStack(alignment: .leading, spacing: family == .systemLarge ? 14 : 8) {
                Motivation(study: study, date: entry.date, words: words, size: family == .systemLarge ? 28 : 19, meaning: study.lang != "ar")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        if knows {
                            Text(status).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
                            if let next = study.next {
                                Text([words.kind(next) + ": " + next.title, words.when(next, entry.date)].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).opacity(0.8).lineLimit(family == .systemLarge ? 2 : 1).privacySensitive()
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    Button(intent: StartFocusIntent()) {
                        Label(words.minutes(study.focusMinutes), systemImage: "timer").font(.footnote.weight(.semibold)).lineLimit(1)
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.white)
                    .accessibilityLabel(words.startFocus + ", " + words.minutes(study.focusMinutes))
                }
            }
            .modifier(OnBrand())
        }
    }
}

private struct Motivation: View {
    let study: StudySnapshot
    let date: Date
    let words: Words
    let size: CGFloat
    let meaning: Bool

    var body: some View {
        if study.motivation == "quran", let verse = Verses.all?.verse(date) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verse.ar).font(.custom("Amiri-Regular", size: size)).lineLimit(size > 20 ? 5 : 2).minimumScaleFactor(0.6)
                    .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, alignment: study.lang == "ar" ? .leading : .trailing)
                if meaning { Text(study.lang == "bn" ? verse.bn : verse.en).font(size > 20 ? .body : .caption).opacity(0.9).lineLimit(size > 20 ? 5 : 2).minimumScaleFactor(0.8) }
                Text(words.reference(verse)).font(.caption2).foregroundStyle(mint).lineLimit(1)
            }
        } else if study.motivation == "general", let line = Verses.all?.line(study.lang, date) {
            Text(line).font(size > 20 ? .title3 : .subheadline).lineLimit(5).minimumScaleFactor(0.7)
        } else {
            Text(words.today).font(.title2.weight(.bold))
        }
    }
}

private struct FocusView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StudyEntry

    var body: some View {
        let words = Words(lang: entry.study.lang), minutes = entry.study.focusMinutes
        Button(intent: StartFocusIntent()) {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: "timer").font(.title3.weight(.semibold)).widgetAccentable()
                        if let minutes { Text(words.number(minutes)).font(.caption.weight(.semibold)) }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "timer").font(.system(size: 34, weight: .semibold)).foregroundStyle(mint).widgetAccentable()
                    Spacer(minLength: 0)
                    Text(words.startFocus).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                    Text(words.minutes(minutes)).font(.subheadline).opacity(0.8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words.startFocus + ", " + words.minutes(minutes))
        .environment(\.layoutDirection, entry.study.lang == "ar" ? .rightToLeft : .leftToRight)
        .modifier(OnBrand(plain: family == .accessoryCircular))
    }
}

/// Spectrelo's blue; the system takes it away on a clear or tinted Home Screen and puts its glass there.
private struct OnBrand: ViewModifier {
    var plain = false
    func body(content: Content) -> some View {
        content.foregroundStyle(plain ? AnyShapeStyle(.primary) : AnyShapeStyle(.white)).containerBackground(for: .widget) { if !plain { sky } }
    }
}
