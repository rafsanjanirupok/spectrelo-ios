import SpectreloCore
import SwiftUI

/// The website's own texts, word for word (scripts/legal.mjs), so they can be read without internet.
struct LegalText: Decodable {
    enum Kind: String, Identifiable { case privacy, terms, refund; var id: String { rawValue }
        var name: LocalizedStringResource { switch self { case .privacy: "Privacy"; case .terms: "Terms"; case .refund: "Refund Policy" } }
    }
    let words: [String: [String: String]], privacy: [String: String], terms: [String: String], regional: [String: [String: String]], regions: [String: String]

    static let all: LegalText? = Bundle.main.url(forResource: "legal", withExtension: "json").flatMap { try? JSONDecoder().decode(LegalText.self, from: Data(contentsOf: $0)) }
    static let mail = URL(string: "mailto:contact@spectrelo.com")!
    static func say(_ key: String, _ locale: Locale) -> String { all.flatMap { $0.words[locale.language.languageCode?.identifier ?? "en"]?[key] ?? $0.words["en"]?[key] } ?? "" }
}

struct LegalSheet: View {
    let kind: LegalText.Kind
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack { LegalView(kind: kind).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } } }.tint(.brand)
    }
}

struct LegalView: View {
    let kind: LegalText.Kind
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var region = "other"
    /// What the owner approved about payments: only the server has it.
    @State private var payments: String?
    @State private var wasAsked = false

    var body: some View {
        let l = locale.language.languageCode?.identifier ?? "en"
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                if let all = LegalText.all {
                    Text(kind.name).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    if kind != .refund { Pieces(text: (kind == .privacy ? all.privacy : all.terms)[l] ?? "") }
                    else if payments == nil { if wasAsked { Text("The Refund Policy could not be read, or is not published yet.").type(.body).foregroundStyle(Color.muted) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) } }
                    if let payments { Pieces(text: payments) }
                    if kind == .privacy {
                        SectionTitle(title: LocalizedStringResource(stringLiteral: LegalText.say("regionHeading", locale)))
                        Picker(selection: $region) { ForEach(["uae", "us", "eu", "other"], id: \.self) { Text(verbatim: LegalText.say($0, locale)).tag($0) } } label: { Text("Region") }.pickerStyle(.menu)
                        if region == "other" { Pieces(text: LegalText.say("regionOther", locale).replacingOccurrences(of: "{email}", with: "[contact@spectrelo.com](mailto:contact@spectrelo.com)")) }
                        else { Text(verbatim: LegalText.say("regionPending", locale)).type(.detail).foregroundStyle(Color.muted); Pieces(text: all.regional[l]?[region] ?? "") }
                    }
                }
            }
            .page()
        }
        .softEdges().background(Color.paper).navigationTitle(Text(kind.name)).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
        .task {
            region = LegalText.all?.regions[Country.guess() ?? ""] ?? "other"
            defer { wasAsked = true }
            if model.isDemo { if kind == .refund { payments = Self.sample }; return }
            if let body = try? await model.api.approvedText(kind == .refund ? "refund" : "\(kind.rawValue)_payments") { payments = body[l] ?? body["en"] }
        }
    }

    /// Made up, in the shape of the real one, which only the server has.
    private static let sample = "**Effective date:** a sample\n\nThis text stands here only in the sample.\n\n1. **First point.** The number stays in front.\n2. **Second point.** Also here."

    /// Headings, lists and paragraphs; bold words and links are Apple's own reading of the text.
    private struct Pieces: View {
        let text: String
        var body: some View {
            let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.hasPrefix("#") {
                    Text(verbatim: line.trimmingCharacters(in: CharacterSet(charactersIn: "# "))).type(.headline).foregroundStyle(Color.ink).padding(.top, Space.m).accessibilityAddTraits(.isHeader)
                } else if line.hasPrefix("- ") {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) { Text(verbatim: "•").foregroundStyle(Color.muted).accessibilityHidden(true); words(String(line.dropFirst(2))) }
                } else { words(line) }
            }
        }
        private func words(_ s: String) -> some View {
            var t = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
            for r in t.runs where r.link != nil && r.link?.scheme != "mailto" { t[r.range].link = nil } // only a mail address can be tapped
            return Text(t).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
