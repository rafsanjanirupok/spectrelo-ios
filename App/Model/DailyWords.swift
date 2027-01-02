import SpectreloCore
import SwiftUI

extension Motivation {
    /// Read once, when Today first needs it.
    static let texts: Motivation? = Bundle.main.url(forResource: "motivation", withExtension: "json").flatMap { try? JSONDecoder().decode(Motivation.self, from: Data(contentsOf: $0)) }
}

extension Motivation.Mode {
    var name: LocalizedStringResource { switch self { case .quran: "Qur’an verse (Arabic with meaning)"; case .general: "Quotations and proverbs"; case .off: "Off" } }
}

extension Greeting {
    func words(_ name: String?) -> (full: Text, short: Text) {
        let (full, short): (Text, Text) = switch self {
        case .morning: (Text("Good morning, \(Text(verbatim: name ?? ""))"), Text("Good morning"))
        case .afternoon: (Text("Good afternoon, \(Text(verbatim: name ?? ""))"), Text("Good afternoon"))
        case .evening: (Text("Good evening, \(Text(verbatim: name ?? ""))"), Text("Good evening"))
        }
        return name == nil ? (short, short) : (full, short)
    }
}

/// The verse or quotation of these hours, standing in the light that falls into the prism. A verse is always whole and always with its place.
struct DailyWords: View {
    let now: Date
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size
    @State private var extra = 0
    @State private var isWhole = false
    @ScaledMetric(relativeTo: .body) private var fold = 116.0

    private var language: String { locale.language.languageCode?.identifier ?? "en" }

    var body: some View {
        if let all = Motivation.texts, model.motivation != .off {
            VStack(spacing: Space.xs) {
                if model.motivation == .quran { verse(all.verses[index(all.verses.count)]) } else { quote(all.quotes[index(all.quotes.count)], all.by) }
            }
            .multilineTextAlignment(.center).foregroundStyle(.white).frame(maxWidth: .infinity)
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
            .overlay(alignment: .topTrailing) { menu }
            .accessibilityElement(children: .contain).accessibilityLabel(model.motivation == .quran ? Text("Verse of the day") : Text("Quotation of the day"))
        }
    }

    private func index(_ count: Int) -> Int { Motivation.index(of: count, at: now, in: model.zone, extra: extra) }

    @ViewBuilder private func verse(_ v: Motivation.Verse) -> some View {
        Text(verbatim: v.arabicForLines).font(TypeStyle.quran(at: size)).lineHeight(.multiple(factor: 1.7))
            .environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "ar"))
            .padding(.horizontal, Space.xl).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("verse")
        if language != "ar" { Text(verbatim: language == "bn" ? v.bn : v.en).type(.detail).fixedSize(horizontal: false, vertical: true) }
        Text("Surah \(Text(verbatim: language == "ar" ? v.surah.ar : v.surah.en)) \(Text(verbatim: "\u{2068}\(v.ref)\u{2069}"))").type(.caption)
    }

    @ViewBuilder private func quote(_ q: Motivation.Quote, _ by: [String: [String: String]]) -> some View {
        let meaning = q.translation(language), isLong = Double(q.text.count) / 34 * 22 + Double(meaning?.count ?? 0) / 42 * 20 > 132, name = by[q.by]?[language] ?? q.by
        VStack(spacing: Space.s) {
            Text(verbatim: q.text).type(.headline).environment(\.locale, Locale(identifier: q.lang)).environment(\.layoutDirection, q.lang == "ar" ? .rightToLeft : .leftToRight)
            if let meaning { Text(verbatim: meaning).type(.detail) }
        }
        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Space.xl)
        .frame(maxHeight: isLong && !isWhole ? fold : nil, alignment: .top).clipped()
        .mask { LinearGradient(stops: [.init(color: .black, location: isLong && !isWhole ? 0.6 : 1), .init(color: .black.opacity(isLong && !isWhole ? 0 : 1), location: 1)], startPoint: .top, endPoint: .bottom) }
        if isLong { Button { withAnimation(Motion.settle) { isWhole.toggle() } } label: { Text(isWhole ? "Show less" : "Read all").type(.headline).frame(minHeight: Size.tap).padding(.horizontal, Space.l).contentShape(.rect) }.buttonStyle(.plain) }
        Group { if q.own.contains(language) { Text("\(Text(verbatim: name)) (our translation)") } else { Text(verbatim: name) } }.type(.caption)
    }

    private var menu: some View {
        @Bindable var model = model
        return Menu {
            Button { withAnimation(Motion.settle) { extra += 1; isWhole = false } } label: { Label(model.motivation == .quran ? "Show another verse" : "Show another quotation", systemImage: "arrow.clockwise") }
            Picker(selection: $model.motivation) { ForEach(Motivation.Mode.allCases, id: \.self) { Text($0.name).tag($0) } } label: { Text("Daily motivation") }.pickerStyle(.inline)
            if model.isDemo { Toggle(isOn: $model.showsPins) { Text("Show my pinned lines") } }
        } label: { Image(systemName: "ellipsis").font(.headline).foregroundStyle(.white).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
            .accessibilityLabel(Text("Change daily motivation")).accessibilityIdentifier("daily").onChange(of: model.motivation) { extra = 0; isWhole = false }
    }
}
