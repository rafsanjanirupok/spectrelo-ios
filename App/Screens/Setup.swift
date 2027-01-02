import SpectreloCore
import SwiftUI

/// The three questions after a first sign-in. Every one can be skipped. Each answer sends one more band to the edge.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var step = 1
    @State private var goesBack = false
    @State private var draft = Enrollment()
    /// As the server has it: what a skipped step goes back to.
    @State private var saved = Enrollment()
    @State private var goal = 60
    @State private var isReady = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var picksCountry = false
    @State private var picksPlace = false
    @FocusState private var types: Bool

    private var asksPlace: Bool { (draft.type ?? .other).hasInstitution && draft.choice != .finished }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    PrismView(bands: bands, geometry: PrismGeometry(size: .zero, x: 0.26, reach: 0.3), hasNames: false)
                        .frame(height: 168).background(Color.field).clipShape(.rect(cornerRadius: Size.panel)).id("top")
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Step \(step) of 3").type(.caption).foregroundStyle(Color.muted)
                        Text(title).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                        Text(line).type(.body).foregroundStyle(Color.muted)
                    }
                    if isReady {
                        Group { switch step { case 1: about; case 2: if asksPlace { place } else { exam }; default: goals } }
                            .id(step).transition(.asymmetric(insertion: .move(edge: goesBack ? .leading : .trailing), removal: .move(edge: goesBack ? .trailing : .leading)).combined(with: .opacity))
                    } else if trouble == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
                }
                .padding(.horizontal, Space.l).padding(.bottom, Space.xl).readable()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: step) { types = false; withAnimation(Motion.settle) { reader.scrollTo("top", anchor: .top) } }
        }
        .safeAreaBar(edge: .top) { top }
        .safeAreaBar(edge: .bottom) { actions }
        .softEdges()
        .background(Color.paper)
        .sensoryFeedback(.selection, trigger: draft.type).sensoryFeedback(.selection, trigger: goal)
        .sheet(isPresented: $picksCountry) { CountryList(chosen: draft.country) { choose(country: $0) } }
        .sheet(isPresented: $picksPlace) { PlaceList(country: draft.country) { draft.institution = $0; draft.ownInstitution = nil } }
        .task { await load() }
    }

    private var bands: [Band] {
        Day.bands([Subject.physics, .chemistry, .maths].enumerated().map { Session(id: $1.rawValue, subject: $1, minutes: 1, isDone: $0 + 1 < step) })
    }
    private var title: LocalizedStringResource { switch step { case 1: "About you"; case 2: asksPlace ? "Your school or university" : "What are you preparing for?"; default: "Your daily goal" } }
    private var line: LocalizedStringResource {
        switch step {
        case 1: "Pick your level and tell us what you study."
        case 2: asksPlace ? "Search the list, or add yours if it is not there." : "Name the exam or session, if there is one."
        default: "How long would you like to study each day? You can change it later."
        }
    }

    // MARK: Steps

    private var about: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            LevelChips(draft: $draft)
            field("What you study", hint: "Science, for example", text: $draft.programme, limit: 80)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Country or region").type(.detail).foregroundStyle(Color.muted)
                PickRow(text: draft.country.map { Text(verbatim: Country.name($0, in: locale)) } ?? Text("Choose")) { types = false; picksCountry = true }.accessibilityIdentifier("country")
            }
        }
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            PickRow(text: draft.institution.map { Text(verbatim: $0.name) } ?? draft.ownInstitution.map { Text(verbatim: $0) } ?? Text("Find your school or university")) { picksPlace = true }.accessibilityIdentifier("place")
            if draft.institution != nil { Button { draft.institution = nil } label: { Text("Remove").type(.headline).frame(minHeight: Size.tap).padding(.horizontal, Space.xs).contentShape(.rect) } }
            FieldChips(draft: $draft, programme: saved.programme).padding(.top, Space.s)
            if draft.type != .other { YearRow(draft: $draft).padding(.top, Space.s) }
        }
    }

    private var exam: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if draft.type == .school { YearRow(draft: $draft) }
            field("Exam or session", hint: "HSC 2027, for example", text: $draft.term, limit: 60)
        }
    }

    private var goals: some View {
        FlowRow(spacing: Space.s) {
            ForEach([30, 60, 90, 120, 180], id: \.self) { m in
                Choice(text: Text(Duration.seconds(m * 60), format: .units(allowed: [.hours, .minutes], width: .abbreviated)), isOn: goal == m) { goal = m }.accessibilityIdentifier("goal-\(m)")
            }
        }
    }

    private func field(_ name: LocalizedStringResource, hint: LocalizedStringResource, text: Binding<String>, limit: Int) -> some View { FormField(name: name, hint: hint, text: text, limit: limit, types: $types) }

    // MARK: Bars

    private var top: some View {
        HStack {
            if step > 1 { Button { move(-1) } label: { Image(systemName: "chevron.backward").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }.glassEffect(.regular.interactive(), in: .circle).disabled(isBusy).accessibilityLabel(Text("Back")).accessibilityIdentifier("back") }
            Spacer()
            Menu {
                ForEach(AppLanguage.allCases) { l in Button { model.language = l } label: { Text(verbatim: l.ownName) } }
                Divider()
                Button("Sign out", role: .destructive) { Task { await model.signOut() } }
            } label: { Image(systemName: "globe").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(Text("Language and account"))
        }
        .foregroundStyle(Color.ink).padding(.horizontal, Space.l).padding(.bottom, Space.s).readable()
    }

    private var actions: some View {
        VStack(spacing: Space.s) {
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong).padding(Space.m).background(Color.card, in: .rect(cornerRadius: Size.inner)) }
            HStack(spacing: Space.s) {
                if isReady {
                    Button { next(skips: true) } label: { Text("Skip").type(.headline).frame(minWidth: 84, minHeight: Size.button).contentShape(.rect) }.accessibilityIdentifier("skip")
                    Button { next(skips: false) } label: { if isBusy { ProgressView().tint(.onBrand) } else { Text(step == 3 ? "Start studying" : "Continue") } }.buttonStyle(MainButton()).accessibilityIdentifier("continue")
                } else if trouble != nil {
                    Button { Task { await load() } } label: { Text("Try again") }.buttonStyle(MainButton())
                }
            }
            .disabled(isBusy)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).readable()
        .animation(Motion.settle, value: trouble)
    }

    // MARK: Work

    private func load() async {
        guard !isReady else { return }
        trouble = nil
        do {
            saved = try await model.enrollment()
            draft = saved; goal = model.saved?.user.dailyGoal ?? 60
            withAnimation(Motion.settle) { isReady = true; if model.isDemo { step = model.demoStep } }
        } catch { trouble = SignInTrouble(error, google: false) }
    }

    private func choose(country: String) {
        if draft.institution?.countryCode != country { draft.institution = nil }
        draft.country = country
    }

    private func move(_ by: Int) { goesBack = by < 0; trouble = nil; withAnimation(Motion.settle) { step += by } }

    private func next(skips: Bool) {
        guard !isBusy else { return }
        types = false; trouble = nil
        if skips { draft = saved }
        // The second step has nothing to save when skipped; the first always saves, so there is always a level.
        if skips, step == 2 { move(1); return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                if step == 3 { try await model.finishSetup(goal: skips ? nil : goal) } else { saved = try await model.save(draft); draft = saved; move(1) }
            } catch { trouble = SignInTrouble(error, google: false) }
        }
    }
}

struct FormField: View {
    let name: LocalizedStringResource, hint: LocalizedStringResource
    @Binding var text: String
    let limit: Int, types: FocusState<Bool>.Binding
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            TextField(text: $text, prompt: Text(hint).foregroundStyle(Color.muted)) { Text(name) }.type(.body).foregroundStyle(Color.ink).focused(types).submitLabel(.done)
                .padding(.horizontal, Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner))
                .onChange(of: text) { _, new in if new.count > limit { text = String(new.prefix(limit)) } }
        }
    }
}

extension StudyType {
    var name: LocalizedStringResource {
        switch self {
        case .school: "School"; case .college: "College"; case .admission: "Admission preparation"; case .university: "University"
        case .professional: "Professional or licensing exam"; case .own: "Self-study"; case .other: "Other"
        }
    }
}

struct Choice: View {
    let text: Text, isOn: Bool, choose: () -> Void
    var body: some View {
        Button { withAnimation(Motion.quick) { choose() } } label: {
            text.type(.headline).foregroundStyle(isOn ? Color.onBrand : .ink).padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap)
                .background(isOn ? Color.brand : .card, in: .capsule)
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct PickRow: View {
    let text: Text, open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.m) { text.type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted) }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }
}

struct CountryList: View {
    let chosen: String?, choose: (String) -> Void
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var all: [(code: String, name: String)] = []

    var body: some View {
        let shown = words.isEmpty ? all : all.filter { $0.name.localizedStandardContains(words) || $0.code.caseInsensitiveCompare(words) == .orderedSame }
        NavigationStack {
            List(shown, id: \.code) { c in
                Button { choose(c.code); dismiss() } label: {
                    HStack { Text(verbatim: c.name).type(.body).foregroundStyle(Color.ink); Spacer(); if c.code == chosen { Image(systemName: "checkmark").foregroundStyle(Color.brand) } }.contentShape(.rect)
                }
                .accessibilityAddTraits(c.code == chosen ? .isSelected : []).listRowBackground(Color.card)
            }
            .overlay { if shown.isEmpty, !words.isEmpty { Text("Nothing found").type(.body).foregroundStyle(Color.muted) } }
            .scrollContentBackground(.hidden).background(Color.paper)
            .searchable(text: $words, prompt: Text("Search countries")).navigationTitle("Country or region").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .onAppear { all = Country.all(in: locale) }
    }
}

struct PlaceList: View {
    let country: String?, choose: (Institution) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var found: [Institution]?
    @State private var trouble: SignInTrouble?
    @State private var tries = 0
    @State private var adds = false

    private struct Ask: Equatable { let words: String, tries: Int }

    var body: some View {
        NavigationStack {
            List { Group {
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong); Button { tries += 1 } label: { Text("Try again").type(.headline) } }
                else if let found {
                    ForEach(found) { p in
                        Button { choose(p); dismiss() } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: p.name).type(.body).foregroundStyle(Color.ink)
                                if let city = p.city, !city.isEmpty { Text(verbatim: city).type(.detail).foregroundStyle(Color.muted) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }
                    }
                    if found.isEmpty { Text("Nothing found").type(.body).foregroundStyle(Color.muted) }
                } else { ProgressView().frame(maxWidth: .infinity) }
                Section { Button { adds = true } label: { Label { Text("Not here? Add yours").type(.headline) } icon: { Image(systemName: "plus") } }.accessibilityIdentifier("add-place") } footer: { Text("Being in this list does not mean a school is accredited.").type(.caption) }
            }.listRowBackground(Color.card) }
            .scrollContentBackground(.hidden).background(Color.paper)
            .searchable(text: $words, prompt: Text("Name or city")).navigationTitle("Your school or university").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
            .navigationDestination(isPresented: $adds) { PlaceForm(name: words, country: country) { choose($0); dismiss() } }
        }
        .task(id: Ask(words: words, tries: tries)) {
            if found != nil { try? await Task.sleep(for: .milliseconds(250)) }
            guard !Task.isCancelled else { return }
            do { let new = try await model.institutions(words.trimmingCharacters(in: .whitespaces), country: country); if !Task.isCancelled { found = new; trouble = nil } }
            catch { if !Task.isCancelled { trouble = SignInTrouble(error, google: false) } }
        }
    }
}

private struct PlaceForm: View {
    @State var name: String
    let country: String?, added: (Institution) -> Void
    @Environment(AppModel.self) private var model
    @State private var city = ""
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?

    var body: some View {
        Form { Group {
            Section {
                TextField(text: $name) { Text("Name") }.type(.body)
                TextField(text: $city) { Text("City (optional)") }.type(.body)
            } footer: { Text(country == nil ? "Choose your country first, in step 1." : "Only you see it until we have checked it.").type(.caption) }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }.listRowBackground(Color.card)
            Section {
                Button(action: add) { if isBusy { ProgressView().tint(.onBrand) } else { Text("Add") } }.buttonStyle(MainButton())
                    .disabled(isBusy || country == nil || name.trimmingCharacters(in: .whitespaces).isEmpty).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden).background(Color.paper).navigationTitle("Add yours").navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        guard let country, !isBusy else { return }
        isBusy = true; trouble = nil
        Task {
            defer { isBusy = false }
            do { added(try await model.addInstitution(name: String(name.trimmingCharacters(in: .whitespaces).prefix(200)), city: String(city.trimmingCharacters(in: .whitespaces).prefix(120)), country: country)) } catch { trouble = SignInTrouble(error, google: false) }
        }
    }
}
