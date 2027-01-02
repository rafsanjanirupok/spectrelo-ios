import SpectreloCore
import SwiftUI

/// What the set-up and the settings both ask about the student's studies, and the quiet line behind which other levels wait.

extension Enrollment.Choice {
    var name: LocalizedStringResource { switch self { case .finished: "Finished SSC, waiting for college"; case .type(let t): t.name } }
    var key: String { switch self { case .finished: "finished"; case .type(let t): t.rawValue } }
}
extension StudyField {
    var name: LocalizedStringResource {
        switch self {
        case .engineering: "Engineering and science"; case .law: "Law and humanities"; case .business: "Business"
        case .medical: "Medical and health"; case .arts: "Arts and design"; case .other: "Something else"
        }
    }
}

struct LevelChips: View {
    @Binding var draft: Enrollment
    var body: some View {
        FlowRow(spacing: Space.s) { ForEach(Enrollment.Choice.all, id: \.self) { c in Choice(text: Text(c.name), isOn: draft.choice == c) { draft.choice = c }.accessibilityIdentifier("level-\(c.key)") } }
    }
}

/// "Class 9" at school, "Year 2" after it. Nothing for who prepares for one exam, and nothing before college has begun.
struct YearRow: View {
    @Binding var draft: Enrollment
    private var isClass: Bool { draft.type == .school }
    var body: some View {
        if let t = draft.type, t.hasYear, draft.choice != .finished {
            let title: LocalizedStringResource = isClass ? "Class" : "Study year"
            HStack {
                Text(title).type(.body).foregroundStyle(Color.ink); Spacer()
                Picker(selection: $draft.year) { Text("Not chosen").tag(Int?.none); ForEach(1..<14, id: \.self) { n in (isClass ? Text("Class \(n)") : Text("Year \(n)")).tag(Int?.some(n)) } } label: { Text(title) }
            }
            .padding(.horizontal, Space.l).frame(minHeight: Size.row).background(Color.card, in: .rect(cornerRadius: Size.inner)).accessibilityElement(children: .contain).accessibilityIdentifier("class-year")
        }
    }
}

/// What a university student studies: one tap, and a second tap takes it back. Guessed from the programme until they choose.
struct FieldChips: View {
    @Binding var draft: Enrollment
    /// The programme the guess was made from: once it is changed, the guess is of no use.
    let programme: String
    var body: some View {
        if draft.type == .university {
            let on = draft.field ?? (draft.programme == programme ? draft.knownField : nil)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("What do you study at university? (optional)").type(.detail).foregroundStyle(Color.muted)
                FlowRow(spacing: Space.s) { ForEach(StudyField.allCases, id: \.self) { f in Choice(text: Text(f.name), isOn: on == f) { draft.pick(draft.field == f ? nil : f) }.accessibilityIdentifier("field-\(f.rawValue)") } }
            }
        }
    }
}
