import PhotosUI
import SpectreloCore
import SwiftUI

/// A picture under the words of an own question: the question itself, one answer, or the explanation.
struct QuestionPicturePart: View {
    @Binding var draft: OwnQuestionDraft
    let place: OwnQuestionDraft.PicturePlace
    @Environment(AppModel.self) private var model
    @State private var picks = false
    var body: some View {
        let now = draft.picture(at: place)
        VStack(alignment: .leading, spacing: Space.xs) {
            if let now {
                ExamPictureView(picture: now, exams: model.exams).frame(maxHeight: 180).id(now.id)
                HStack(spacing: Space.l) { button("Change the picture", "change") { picks = true }; button("Remove the picture", "remove") { withAnimation(Motion.quick) { draft.put(nil, at: place) } } }
            } else { button("Add a picture", "add") { picks = true } }
        }
        .sheet(isPresented: $picks) { PicturePickSheet { p in withAnimation(Motion.settle) { draft.put(p, at: place) } } }
    }
    private func button(_ words: LocalizedStringResource, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Label { Text(words) } icon: { Image(systemName: id == "remove" ? "xmark" : "photo") }.type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityValue(name).accessibilityIdentifier("picture-\(id)-\(place.key)")
    }
    private var name: Text {
        switch place {
        case .question: Text("Question")
        case .explanation: Text("Explanation")
        case .side(let n): Text("Picture \(n == 0 ? "A" : "B")")
        case .option(let id): Text("Answer \((draft.options.firstIndex { $0.id == id } ?? 0) + 1)")
        }
    }
}

/// A new picture with where it comes from, or one that was added before.
struct PicturePickSheet: View {
    let done: (ExamPicture) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var credit = ""
    @State private var licence: OwnPicture.Licence?
    @State private var other = ""
    @State private var alt = ""
    @State private var old = Loaded<[OwnPicture]>()
    @State private var scans = false
    @State private var chooses = false
    @State private var chosen: [PhotosPickerItem] = []
    @State private var isReading = false
    @State private var part: Double?
    @State private var note: LocalizedStringResource?
    @State private var trouble: SignInTrouble?
    private var rights: String { licence == .other ? other.trimmingCharacters(in: .whitespacesAndNewlines) : licence.map { String(localized: $0.saved) } ?? "" }
    private var source: String { credit.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            SmallPage(title: "Add a picture", line: Text("It shows under the words it belongs to.")) {
                if let data, let p = UIImage(data: data) { form(p) } else { ways }
                if let note { Text(note).type(.detail).foregroundStyle(Color.wrong) }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() }.disabled(part != nil) } }
        }
        .presentationDetents([.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(data != nil)
        .fullScreenCover(isPresented: $scans) { PageScanner { read(Array($0.prefix(1))) }.ignoresSafeArea() }
        .photosPicker(isPresented: $chooses, selection: $chosen, maxSelectionCount: 1, matching: .images)
        .onChange(of: chosen) { _, c in guard !c.isEmpty else { return }; chosen = []; isReading = true; Task { read(await Pages.pictures(c)) } }
        .task { do { old.take(try await PracticeModel.shared.ask { try await $0.ownPictures(token: $1) }) } catch { old.fail(error) } }
    }
    @ViewBuilder private var ways: some View {
        if PageScanner.isHere { way("Take a photo", "camera", "camera") { scans = true } }
        way("Choose a photo", "photo", "library") { if UserDefaults.standard.string(forKey: "camera") == "made-up" { read([UIImage(data: MadeUpPaper.page(0))].compactMap { $0 }) } else { chooses = true } }
        if isReading { ProgressView().frame(maxWidth: .infinity) }
        SectionTitle(title: "Pictures you added")
        if let all = old.value {
            if all.isEmpty { EmptyCard(symbol: "photo", words: "You have not added a picture yet.") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.m, alignment: .top)], spacing: Space.m) {
                ForEach(all) { p in
                    Button { done(p.picture); dismiss() } label: {
                        VStack(alignment: .leading, spacing: Space.xs) { ExamPictureView(picture: p.picture, exams: model.exams, opens: false).frame(height: 110); Text(verbatim: p.credit).type(.caption).foregroundStyle(Color.muted).lineLimit(2) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("picture-old-\(p.id)")
                }
            }
        } else if let t = old.trouble { TroubleCard(trouble: t) { Task { do { old.take(try await PracticeModel.shared.ask { try await $0.ownPictures(token: $1) }) } catch { old.fail(error) } } } }
        else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
    }
    @ViewBuilder private func form(_ p: UIImage) -> some View {
        Image(uiImage: p).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 220).clipShape(.rect(cornerRadius: Size.inner)).accessibilityLabel(Text("Photo"))
        Group {
            Button { withAnimation(Motion.quick) { data = nil; trouble = nil } } label: { Text("Choose another").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
            Text("Where is it from? This stays with the picture, so you always know whether you may share it.").type(.detail).foregroundStyle(Color.muted)
            PlanField(name: "Source, for example: my photo", limit: 300, text: $credit).accessibilityIdentifier("picture-credit")
            PlanLine(name: "Permission") {
                Picker(selection: $licence) { Text("Choose").tag(OwnPicture.Licence?.none); ForEach(OwnPicture.Licence.allCases, id: \.self) { Text($0.name).tag(OwnPicture.Licence?.some($0)) } } label: { Text("Permission") }.accessibilityIdentifier("picture-licence")
            }
            if licence == .other { PlanField(name: "Describe the permission", limit: 200, text: $other) }
            PlanField(name: "Short description, read aloud (optional)", limit: 300, text: $alt)
        }
        .disabled(part != nil)
        if let part { ProgressLine(part: part) }
        Button { send() } label: { if part != nil { ProgressView().tint(Color.onBrand) } else { Text("Use this picture") } }.buttonStyle(MainButton()).disabled(part != nil || source.isEmpty || rights.isEmpty).accessibilityIdentifier("picture-use")
    }
    private func way(_ words: LocalizedStringResource, _ symbol: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button { note = nil; act() } label: { Label { Text(words) } icon: { Image(systemName: symbol) } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isReading).accessibilityIdentifier("picture-\(id)")
    }
    private func read(_ all: [UIImage]) {
        isReading = true
        Task { if let d = await Pages.jpegs(all).first { withAnimation(Motion.settle) { data = d } } else if !all.isEmpty { note = "This photo cannot be used. Choose another one." }; isReading = false }
    }
    private func send() {
        guard let data else { return }
        part = 0; trouble = nil
        let about = alt.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let p = try await PracticeModel.shared.ask { try await $0.addPicture(data, credit: source, licence: rights, alt: about, token: $1) { n in Task { @MainActor in if part != nil { part = n } } } }
                done(p.picture); dismiss()
            } catch { trouble = SignInTrouble(error, google: false) }
            part = nil
        }
    }
}

extension OwnPicture.Licence {
    var name: LocalizedStringResource {
        switch self {
        case .own: "My own photo or drawing"
        case .other: "Other (describe)"
        default: saved
        }
    }
    /// What is kept with the picture, in the student's language.
    var saved: LocalizedStringResource {
        switch self {
        case .own: "Own work"
        case .notes: "From my lecture notes, for my own study"
        case .by: "CC BY 4.0"
        case .bySA: "CC BY-SA 4.0"
        case .free: "CC0 / public domain"
        case .allowed: "Used with permission"
        case .other: "Other (describe)"
        }
    }
}

/// Two pictures and what is asked about them.
struct ComparedPart: View {
    @Binding var draft: OwnQuestionDraft
    var body: some View {
        let c = draft.compared
        VStack(alignment: .leading, spacing: Space.m) {
            Picker(selection: $draft.compared.differs) { Text("Which one shows it?").tag(false); Text("What is different?").tag(true) } label: { Text("Kind") }.pickerStyle(.segmented).disabled(draft.id != nil).accessibilityIdentifier("compare-kind")
            Text(c.differs ? "You recall the differences, then compare with your model answer." : "Picture A or B is right. It is marked for you.").type(.detail).foregroundStyle(Color.muted)
            ForEach(0..<2, id: \.self) { i in
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Picture \(i == 0 ? "A" : "B")").type(.headline).foregroundStyle(Color.ink)
                    QuestionPicturePart(draft: $draft, place: .side(i))
                    PlanField(name: "Label (optional)", limit: 200, text: $draft.compared.labels[i])
                }
                .card(Space.m)
            }
            Text(c.differs ? "The labels stand beside the pictures from the start." : "The labels stay hidden until you answer, so they give nothing away.").type(.detail).foregroundStyle(Color.muted)
            Picker(selection: $draft.compared.slides) { Text("One under the other").tag(false); Text("With a slider").tag(true) } label: { Text("Show the pictures") }.pickerStyle(.segmented)
            if c.differs { PracticeText(title: "Model answer", text: $draft.model, lines: 2...12).accessibilityIdentifier("edit-model") } else {
                Text("Right answer").type(.detail).foregroundStyle(Color.muted)
                HStack(spacing: Space.s) { ForEach(["a", "b"], id: \.self) { v in Choice(text: Text("Picture \(v.uppercased())"), isOn: draft.right == [v]) { draft.mark(v) }.accessibilityIdentifier("edit-\(v)") } }
            }
        }
    }
}

/// Every picture the student added: where it is used, where it comes from, and a way to delete one nobody uses.
struct OwnPicturesPage: View {
    @Environment(AppModel.self) private var model
    @State private var all = Loaded<[OwnPicture]>()
    @State private var opened: OwnPicture?
    var body: some View {
        SmallPage(title: "Images", line: Text("Pictures you added to your questions.")) {
            if let v = all.value {
                if v.isEmpty { EmptyCard(symbol: "photo", words: "No pictures yet. You can add one while you write a question.") }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Space.m, alignment: .top)], spacing: Space.l) {
                    ForEach(v) { p in
                        Button { opened = p } label: {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                ExamPictureView(picture: p.picture, exams: model.exams, opens: false).frame(height: 120)
                                Text(verbatim: p.picture.alt ?? p.credit).type(.detail).foregroundStyle(Color.ink).lineLimit(2)
                                PictureUse(count: p.uses)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("own-picture-\(p.id)")
                    }
                }
            } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
        }
        .task { await load() }.refreshable { await load() }
        .sheet(item: $opened) { p in OwnPictureSheet(given: p) { await load() } }
    }
    private func load() async { do { all.take(try await PracticeModel.shared.ask { try await $0.ownPictures(token: $1) }) } catch { all.fail(error) } }
}

private struct PictureUse: View {
    let count: Int
    var body: some View { (count == 0 ? Text("Not used by any question") : Text("Used by \(count) questions")).type(.caption, digits: true).foregroundStyle(Color.muted) }
}

private struct OwnPictureSheet: View {
    let given: OwnPicture, changed: () async -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var credit: String
    @State private var licence: String
    @State private var alt: String
    @State private var uses = Loaded<[OwnPicture.Use]>()
    @State private var asks = false
    @State private var covers: CoveredStart?
    @State private var trouble: SignInTrouble?
    init(given: OwnPicture, changed: @escaping () async -> Void) {
        self.given = given; self.changed = changed
        _credit = State(initialValue: given.credit); _licence = State(initialValue: given.licence); _alt = State(initialValue: given.picture.alt ?? "")
    }
    private func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        let isChanged = clean(credit) != given.credit || clean(licence) != given.licence || clean(alt) != given.picture.alt ?? ""
        PlanSheet(title: "Picture", save: "Save", canSave: isChanged && !clean(credit).isEmpty && !clean(licence).isEmpty, isChanged: isChanged) {
            try await PracticeModel.shared.ask { try await $0.changePicture(given.id, credit: clean(credit), licence: clean(licence), alt: clean(alt), token: $1) }
            await changed()
        } fields: {
            ExamPictureView(picture: given.picture, exams: model.exams)
            Button { covers = CoveredStart(picture: given.picture) } label: { Label("Cover its labels", systemImage: "rectangle.dashed").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("picture-cover")
            PlanField(name: "Source, for example: my photo", limit: 300, text: $credit)
            PlanField(name: "Permission", limit: 200, text: $licence)
            PlanField(name: "Short description, read aloud (optional)", limit: 300, text: $alt)
            SectionTitle(title: "Questions that use it")
            if let v = uses.value {
                if v.isEmpty {
                    Text("No question uses this picture.").type(.body).foregroundStyle(Color.muted)
                    Button(role: .destructive) { asks = true } label: { Label("Delete the picture", systemImage: "trash").type(.headline).foregroundStyle(Color.wrong).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("picture-delete")
                        .confirmationDialog(Text("Delete this picture? It cannot be brought back."), isPresented: $asks, titleVisibility: .visible) { Button("Delete", role: .destructive) { delete() } }
                } else {
                    ForEach(v) { u in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: u.stem).type(.body).foregroundStyle(Color.ink)
                            HStack(spacing: Space.s) { if let c = u.course { Text(verbatim: c) }; if u.isBinned { Text("In Trash") } else if u.isAway { Text("Put away") } }.type(.detail).foregroundStyle(Color.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).card(Space.m)
                    }
                    Text("A picture can be deleted when no question uses it, also none in Trash.").type(.detail).foregroundStyle(Color.muted)
                }
            } else if let t = uses.trouble { TroubleText(trouble: t).foregroundStyle(Color.muted) } else { ProgressView().frame(maxWidth: .infinity) }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
        .sheet(item: $covers) { CoveredEditor(start: $0) { Task { await changed(); dismiss() } } }
        .task { do { uses.take(try await PracticeModel.shared.ask { try await $0.uses(ofPicture: given.id, token: $1) }) } catch { uses.fail(error) } }
    }
    private func delete() {
        trouble = nil
        Task { do { try await PracticeModel.shared.ask { try await $0.deletePicture(given.id, token: $1) }; await changed(); dismiss() } catch { trouble = SignInTrouble(error, google: false) } }
    }
}
