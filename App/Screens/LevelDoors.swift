import SpectreloCore
import SwiftUI

// What is made for other levels. A level only orders: everything stands in the search, among all pages and in Ask AI,
// the student's own first and the others after it with a mark. The words are the website's.

extension StudyStage {
    var name: LocalizedStringResource { switch self { case .school: "School"; case .hsc: "HSC"; case .admission: "Admission"; case .university: "University"; case .professional: "Job exams" } }
}

/// What something is for, where it is not for the student's own level: "HSC".
struct LevelMark: View {
    let levels: [StudyStage]
    var body: some View {
        if !levels.isEmpty {
            Text(verbatim: levels.map { String(localized: said($0.name)) }.joined(separator: " · ")).type(.caption).foregroundStyle(Color.muted)
                .padding(.horizontal, Space.s).frame(minHeight: 24).background(Color.track, in: .capsule).fixedSize()
        }
    }
    @Environment(\.locale) private var locale
    private func said(_ r: LocalizedStringResource) -> LocalizedStringResource { var r = r; r.locale = locale; return r }
}

/// "You are set as University. Change": whoever picked the wrong level puts it right here and comes back. Nothing while every level is in front.
struct LevelNote: View {
    private var level: LocalizedStringResource? { LearningModel.shared.studies.flatMap { $0.levels?.front == nil ? nil : $0.choice?.name } }
    var body: some View {
        if let level {
            NavigationLink { SettingsPageView(page: .studies) } label: {
                (Text("You are set as: \(Text(level)).").foregroundStyle(Color.muted) + Text(verbatim: " ") + Text("Change").foregroundStyle(Color.brand).bold()).type(.detail).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityIdentifier("change-level")
        }
    }
}

/// The row at the foot of a page: whose it is and what is in it, by name, so that nobody has to guess. What it holds opens under it.
struct OtherLevels<Content: View>: View {
    let levels: [StudyStage], names: [String], content: Content
    @State private var isOpen: Bool
    @Environment(\.locale) private var locale
    init(levels: [[StudyStage]], names: [String], isOpen: Bool = false, @ViewBuilder content: () -> Content) {
        let all = Set(levels.flatMap(\.self)); self.levels = StudyStage.allCases.filter(all.contains)
        var seen = Set<String>(); self.names = names.filter { seen.insert($0).inserted }
        _isOpen = State(initialValue: isOpen); self.content = content()
    }
    private func listed(_ all: [String]) -> String { all.formatted(.list(type: .and, width: .narrow).locale(locale)) }
    private var inside: String { listed(Array(names.prefix(4))) + (names.count > 4 ? "…" : "") }
    private var whose: String { listed(levels.map { var r = $0.name; r.locale = locale; return String(localized: r) }) }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(spacing: 0) {
                Button { withAnimation(Motion.settle) { isOpen.toggle() } } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: "square.3.layers.3d").font(.body.weight(.semibold)).foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).background(Color.brand.opacity(0.12), in: .circle).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Group { if levels.isEmpty { Text("More for other levels") } else { Text("More for other levels: \(whose)") } }.type(.headline).foregroundStyle(Color.ink)
                            Text(verbatim: inside).type(.detail).foregroundStyle(Color.muted).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                    }
                    .multilineTextAlignment(.leading).padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(maxWidth: .infinity, minHeight: Size.row, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).accessibilityValue(isOpen ? Text("Open") : Text("Closed")).accessibilityIdentifier("other-levels")
                if LearningModel.shared.studies?.levels?.front != nil { RowLine(inset: Space.l); LevelNote().padding(.horizontal, Space.l) }
            }
            .rows()
            if isOpen { content }
        }
    }
}

extension AppModel {
    /// The places for some levels, or that no menu names. From a server that does not send them: the two this app knows.
    var doors: [LevelDoor] {
        if let all = LearningModel.shared.doors { return all }
        let learning = LearningModel.shared, place = language.locale
        func say(_ r: LocalizedStringResource) -> String { var r = r; r.locale = place; return String(localized: r) }
        var all = [LevelDoor(id: "hsc_planner", to: "/plan/hsc", title: say("HSC planner"), hint: say("Choose chapters and hours, get a plan for each day"), words: say("words.hscPlanner"), levels: [.hsc], isFront: learning.isInFront("hsc_planner") || planner.hscPlan != nil)]
        if let f = exams.free, f.isOpen { let l = language.rawValue; all.append(LevelDoor(id: "free_bank", to: "/practice/free-bank", title: f.name(l), hint: f.about(l), words: say("words.freeBank"), levels: [.hsc, .admission], isFront: learning.isInFront("free_bank"))) }
        return all.filter(\.isFront) + all.filter { !$0.isFront }
    }
}
extension LevelDoor {
    /// A place of a later server that this app cannot open is not shown.
    var place: SitePlace? { SitePlace(to) }
    var symbol: String { place.map(Self.symbol) ?? "checklist" }
    var light: Subject { place.map(Self.light) ?? .english }
    static func symbol(_ p: SitePlace) -> String { switch p { case .freeBank: "doc.on.doc.fill"; case .hscPlanner: "graduationcap.fill"; case .chapterLists: "text.badge.plus"; case .questionSets: "shippingbox.fill"; case .examBank, .bankChapter: "checklist" } }
    static func light(_ p: SitePlace) -> Subject { switch p { case .freeBank: .physics; case .hscPlanner: .biology; case .chapterLists: .chemistry; case .questionSets: .maths; case .examBank, .bankChapter: .english } }
}

/// Places by their names, each with the mark of its level where it is another's.
struct DoorRows: View {
    let doors: [LevelDoor]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(doors) { d in
                if let p = d.place {
                    SiteLink(place: p) { LinkRow(symbol: d.symbol, subject: d.light, title: TypeStyle.own(d.title)) { Text(verbatim: d.hint); if !d.isFront { LevelMark(levels: d.levels).padding(.top, Space.xs) } } }.buttonStyle(.plain).accessibilityIdentifier("door-\(d.id)")
                    if d.id != doors.last?.id { RowLine(inset: 72) }
                }
            }
        }
        .rows()
    }
}

/// The foot of the exams, of practice and of the study plan: every place that is for other levels. Nothing when all are in front.
struct OtherDoors: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let others = model.doors.filter { !$0.isFront && $0.place != nil }
        // A stack, so that it asks also while there is nothing to show.
        VStack(spacing: 0) { if !others.isEmpty { OtherLevels(levels: others.map(\.levels), names: others.map(\.title)) { DoorRows(doors: others) } } }
            .task(id: LearningModel.key(model)) { await LearningModel.shared.loadDoors(model) }
    }
}

/// Opens an address of the website at its very spot in this app.
struct SiteLink<Label: View>: View {
    let place: SitePlace
    @ViewBuilder let label: Label
    @Environment(AppModel.self) private var model
    @State private var showsLists = false
    var body: some View {
        switch place {
        case .hscPlanner: NavigationLink(value: PlanPlace.hsc) { label }
        case .questionSets: NavigationLink { FirstQuestionsPage(course: nil, showsOthers: true) } label: { label }
        case .chapterLists(let id): Button { showsLists = true } label: { label }.sheet(isPresented: $showsLists) { ReadyChapters(subject: nil, first: id, showsOthers: true) { await LearningModel.shared.loadSubjects() } }
        case .freeBank, .examBank, .bankChapter: Button { model.exams.opens = place; model.tab = .exams } label: { label }
        }
    }
}

extension ExamsModel {
    /// The pages down to this place. What is not in the banks any more opens the bank itself.
    func path(to p: SitePlace) -> [BankPage] {
        switch p {
        case .freeBank(let b, let s):
            guard let s, let bank = free?.banks.first(where: { $0.id == b }) else { return [b.map(BankPage.freeOf) ?? .free] }
            let subject = bank.subjects.first { $0.papers.contains { $0.id == s } }?.subject ?? Subject(free: s)
            return [.freeOf(bank.id)] + (bank.subjects.contains { $0.subject == subject } ? [.freeSubject(bank: bank.id, subject)] : [])
        case .examBank(let b, let s):
            guard let bank = bank?.banks.first(where: { $0.id == b }) else { return [.bank] }
            return [.bankOf(bank.id)] + (bank.papers.first { $0.id == s }.map { [.paper(bank: bank.id, paper: $0.id)] } ?? [])
        case .bankChapter(let c):
            for bank in bank?.banks ?? [] { for paper in bank.papers where paper.chapters.contains(where: { $0.id == c }) { return [.bankOf(bank.id), .paper(bank: bank.id, paper: paper.id), .chapter(bank: bank.id, paper: paper.id, chapter: c)] } }
            return [.bank]
        case .hscPlanner, .chapterLists, .questionSets: return []
        }
    }
}
