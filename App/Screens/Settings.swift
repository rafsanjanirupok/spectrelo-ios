import SpectreloCore
import SwiftUI

/// The pages of Settings. A choice is kept the moment it is made and goes to the account, so the website and the other phones have it too.
enum SettingsPage: String, Hashable, CaseIterable { case account, studies, study, home, appearance, notifications, privacy, ai, devices, password, delete, saved, hidden, trash, copy, help }

struct SettingsPageView: View {
    let page: SettingsPage
    var body: some View {
        switch page {
        case .account: AccountPage(); case .studies: StudiesPage(); case .study: StudyPage(); case .home: HomePage(); case .appearance: AppearancePage(); case .notifications: NotificationsPage()
        case .privacy: PrivacyPage(); case .ai: AIPage(); case .devices: DevicesPage(); case .password: PasswordPage(); case .delete: DeletePage(); case .saved: KeptPage(); case .hidden: HiddenPeoplePage()
        case .trash: TrashPage(); case .copy: DataCopyPage(); case .help: HelpPage()
        }
    }
}

/// One list in the app's colours, with the word that something could not be saved at its top.
struct SettingsList<Content: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var model
    var body: some View {
        List { Group {
            if let t = model.settingsTrouble { Section { TroubleText(trouble: t).foregroundStyle(Color.wrong) } }
            else if model.isWaiting { Section { Label { Text("Kept on this phone. It goes to your account when you are online.").type(.detail) } icon: { Image(systemName: "icloud.slash") }.foregroundStyle(Color.muted) } }
            content
        }.listRowBackground(Color.card) }
        .scrollContentBackground(.hidden).softEdges().background(Color.paper).navigationTitle(Text(title)).navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refresh() }
    }
}

private struct Note: View {
    let text: Text
    init(_ r: LocalizedStringResource) { text = Text(r) }
    init(verbatim s: String) { text = Text(verbatim: s) }
    var body: some View { text.type(.caption).foregroundStyle(Color.muted) }
}

private struct Line: View {
    let title: LocalizedStringResource, value: Text
    var body: some View { HStack(spacing: Space.m) { Text(title).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); value.type(.body, digits: true).foregroundStyle(Color.muted).multilineTextAlignment(.trailing) } }
}

private extension AppModel {
    /// A choice that reads the account and writes back to it.
    func flag(_ s: Setting) -> Binding<Bool> { Binding { self.saved?.user[s] == .flag(true) } set: { self.change(s, to: .flag($0)) } }
    func number(_ s: Setting, else fallback: Int) -> Binding<Int> { Binding { if case .number(let n) = self.saved?.user[s] { n } else { fallback } } set: { self.change(s, to: .number($0)) } }
}

// MARK: Account

private struct AccountPage: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    var body: some View {
        let user = model.saved?.user, new = name.trimmingCharacters(in: .whitespaces)
        SettingsList(title: "Account") {
            Section {
                TextField(text: $name) { Text("Your name") }.type(.body).textContentType(.name).submitLabel(.done).onSubmit(save).accessibilityIdentifier("name")
                if !new.isEmpty, new != user?.displayName { Button(action: save) { Text("Save name").type(.headline) } }
            } header: { Text("Your name").type(.caption) } footer: { Note("The name your classmates see.") }
            Section { Line(title: "Email", value: Text(verbatim: user?.email ?? "")) } footer: { Note("Your sign-in email cannot be changed yet.") }
            Section {
                NavigationLink(value: SettingsPage.password) { Text(user?.hasPassword == false ? "Set a password" : "Change password").type(.body) }
                NavigationLink(value: SettingsPage.devices) { Text("Devices").type(.body) }
            }
            Section { NavigationLink(value: SettingsPage.delete) { Text("Delete account").type(.body).foregroundStyle(Color.wrong) } }
        }
        .onAppear { if name.isEmpty { name = user?.displayName ?? "" } }
    }
    private func save() { let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { model.change(.name, to: .text(String(n.prefix(80)))) } }
}

private struct DevicesPage: View {
    @Environment(AppModel.self) private var model
    @State private var all: [SignedInDevice]?
    /// Being signed out now: its id, or "all".
    @State private var leaving: String?
    @State private var asks = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        SettingsList(title: "Devices") {
            if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong); Button { Task { await load() } } label: { Text("Try again").type(.headline) } } }
            if let all {
                Section {
                    ForEach(all) { d in
                        HStack(spacing: Space.m) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: d.device).type(.body).foregroundStyle(Color.ink)
                                Group { if d.current { Text("This phone") } else if let t = d.lastActive { Text(t, format: .relative(presentation: .named)) } }.type(.detail).foregroundStyle(Color.muted)
                            }
                            Spacer(minLength: 0)
                            if !d.current { Button(role: .destructive) { out(d.id) } label: { if leaving == d.id { ProgressView() } else { Text("Sign out").type(.detail) } }.buttonStyle(.borderless).frame(minWidth: Size.tap, minHeight: Size.tap).disabled(leaving != nil) }
                        }
                    }
                } footer: { Note("Where your account is signed in right now.") }
                if all.contains(where: { !$0.current }) { Section { Button(role: .destructive) { asks = true } label: { if leaving == "all" { ProgressView() } else { Text("Sign out everywhere else").type(.body) } }.disabled(leaving != nil)
                    .confirmationDialog("Sign out everywhere else?", isPresented: $asks, titleVisibility: .visible) { Button("Sign out", role: .destructive) { out(nil) } } } }
            } else if trouble == nil { ProgressView().frame(maxWidth: .infinity) }
        }
        .task { await load() }
    }
    private func load() async {
        trouble = nil
        if model.isDemo { all = []; return }
        do { all = try await model.call { try await $0.devices(token: $1) } } catch { trouble = SignInTrouble(error, google: false) }
    }
    private func out(_ id: String?) { guard leaving == nil else { return }; leaving = id ?? "all"; Task { defer { leaving = nil }; do { try await model.call { try await $0.signOut(device: id, token: $1) } } catch { trouble = SignInTrouble(error, google: false); return }; await load() } }
}

/// The student proves who they are: the password, or for an account made with Google a code sent to its email.
private struct Proof: View {
    let use: API.CodeFor
    @Binding var password: String
    @Binding var code: String
    @Environment(AppModel.self) private var model
    @State private var isSent = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        if model.saved?.user.hasPassword == false {
            Section {
                Button { Task { do { if !model.isDemo { try await model.call { try await $0.sendCode(for: use, token: $1) } }; isSent = true; trouble = nil } catch { trouble = SignInTrouble(error, google: false) } } } label: { Text(isSent ? "Send a new code" : "Send me a code").type(.body) }
                if isSent { Text("A code works for 15 minutes.").type(.caption).foregroundStyle(Color.muted); TextField(text: $code) { Text("Code from your email") }.type(.body, digits: true).keyboardType(.numberPad).textContentType(.oneTimeCode).onChange(of: code) { _, new in code = Digits.latin(new, atMost: 6) } }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            } footer: { Note("To keep your account safe, we email you a 6-digit code first.") }
        } else {
            Section { SecureField(text: $password) { Text("Current password") }.type(.body).textContentType(.password) }
        }
    }
}

private struct PasswordPage: View {
    @Environment(AppModel.self) private var model
    @State private var isDone = false
    @State private var current = ""
    @State private var code = ""
    @State private var new = ""
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        let first = model.saved?.user.hasPassword == false
        SettingsList(title: first ? "Set a password" : "Change password") {
            if isDone { Section { Label { Text("Password changed").type(.headline) } icon: { Image(systemName: "checkmark.circle.fill") }.foregroundStyle(Color.right) } } else {
            Proof(use: .password, password: $current, code: $code)
            Section { SecureField(text: $new) { Text("New password") }.type(.body).textContentType(.newPassword) } footer: { Note(first ? "At least 6 characters." : "At least 6 characters. Your other devices will be signed out.") }
            if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) } }
            Section { Button(action: save) { if isBusy { ProgressView().tint(.onBrand) } else { Text("Save") } }.buttonStyle(MainButton()).disabled(isBusy || new.count < 6 || (first ? code.count < 6 : current.isEmpty)).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            }
        }
        .sensoryFeedback(.success, trigger: isDone)
    }
    private func save() {
        guard !isBusy, !model.isDemo else { return }
        isBusy = true; trouble = nil
        let first = model.saved?.user.hasPassword == false
        Task {
            defer { isBusy = false }
            do { try await model.call { try await $0.setPassword(new, current: first ? nil : current, code: first ? code : nil, token: $1) }; isDone = true; await model.refresh() } catch { trouble = SignInTrouble(error, google: false) }
        }
    }
}

private struct DeletePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var password = ""
    @State private var code = ""
    @State private var asks = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        SettingsList(title: "Delete account") {
            Section {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(verbatim: LegalText.say("deleteIntro", locale)).type(.headline)
                    ForEach(1..<6) { i in HStack(alignment: .firstTextBaseline, spacing: Space.s) { Text(verbatim: "•").accessibilityHidden(true); Text(verbatim: LegalText.say("delete\(i)", locale)).type(.body) } }
                    Text(verbatim: LegalText.say("deleteAfter", locale)).type(.detail).foregroundStyle(Color.muted)
                }
                .foregroundStyle(Color.ink).padding(.vertical, Space.s)
            }
            Proof(use: .delete, password: $password, code: $code)
            if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) } }
            Section {
                Button(role: .destructive) { asks = true } label: { Group { if isBusy { ProgressView() } else { Text("Delete account").type(.headline) } }.frame(maxWidth: .infinity) }
                    .disabled(isBusy || (model.saved?.user.hasPassword == false ? code.count < 6 : password.isEmpty))
                    .confirmationDialog("Delete your account for good?", isPresented: $asks, titleVisibility: .visible) { Button("Delete account", role: .destructive, action: leave) } message: { Text("This cannot be undone.") }
            }
        }
    }
    private func leave() {
        isBusy = true; trouble = nil
        let first = model.saved?.user.hasPassword == false
        Task { defer { isBusy = false }; do { try await model.deleteAccount(password: first ? nil : password, code: first ? code : nil) } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

// MARK: Studies

private struct StudiesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Enrollment?
    @State private var saved: Enrollment?
    @State private var trouble: SignInTrouble?
    @State private var isBusy = false
    @State private var picksCountry = false
    @State private var picksPlace = false
    @FocusState private var types: Bool

    var body: some View {
        SmallPage(title: "Your studies", line: Text("Your history stays as it is.")) {
            if let d = Binding($draft) {
                LevelChips(draft: d)
                FormField(name: "What you study", hint: "Science, for example", text: d.programme, limit: 80, types: $types)
                FieldChips(draft: d, programme: saved?.programme ?? "")
                YearRow(draft: d)
                label("Country or region")
                PickRow(text: d.wrappedValue.country.map { Text(verbatim: Country.name($0, in: locale)) } ?? Text("Choose")) { types = false; picksCountry = true }
                if (d.wrappedValue.type ?? .other).hasInstitution, d.wrappedValue.choice != .finished {
                    label("Your school or university")
                    PickRow(text: d.wrappedValue.institution.map { Text(verbatim: $0.name) } ?? d.wrappedValue.ownInstitution.map { Text(verbatim: $0) } ?? Text("Find your school or university")) { types = false; picksPlace = true }
                }
                FormField(name: "Exam or session", hint: "HSC 2027, for example", text: d.term, limit: 60, types: $types)
            } else if trouble == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong).card() }
        }
        .scrollDismissesKeyboard(.interactively)
        .foot {
            if draft == nil, trouble != nil { Button { Task { await load() } } label: { Text("Try again") }.buttonStyle(MainButton()) }
            else { Button(action: save) { if isBusy { ProgressView().tint(.onBrand) } else { Text("Save") } }.buttonStyle(MainButton()).disabled(isBusy || draft == nil || draft == saved) }
        }
        .sheet(isPresented: $picksCountry) { CountryList(chosen: draft?.country) { if draft?.institution?.countryCode != $0 { draft?.institution = nil }; draft?.country = $0 } }
        .sheet(isPresented: $picksPlace) { PlaceList(country: draft?.country) { draft?.institution = $0; draft?.ownInstitution = nil } }
        .task { await load() }
    }
    private func label(_ t: LocalizedStringResource) -> some View { Text(t).type(.detail).foregroundStyle(Color.muted) }
    private func load() async { guard draft == nil else { return }; trouble = nil; do { let e = try await model.enrollment(); draft = e; saved = e } catch { trouble = SignInTrouble(error, google: false) } }
    private func save() {
        guard let d = draft, !isBusy else { return }
        isBusy = true; trouble = nil; types = false
        Task { defer { isBusy = false }; do { _ = try await model.save(d); dismiss() } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

private struct StudyPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    var body: some View {
        let goal = model.number(.goal, else: 60), zone = model.zone.identifier
        SettingsList(title: "Goal and week") {
            Section {
                Stepper(value: goal, in: 5...960, step: 5) { Line(title: "Daily goal", value: Text("\(goal.wrappedValue) min")) }.accessibilityIdentifier("goal-stepper")
            } footer: { Note("How long you want to study each day. Today and the website count against it.") }
            Section {
                Picker(selection: model.number(.weekStart, else: 1)) { ForEach(1..<8, id: \.self) { Text(verbatim: day($0)).tag($0) } } label: { Text("Week starts on").type(.body) }
                NavigationLink { ZoneList() } label: { Line(title: "Time zone", value: Text(verbatim: "\u{2068}\(zone.replacingOccurrences(of: "_", with: " "))\u{2069}")) }
            } footer: { Note("Decides when your day ends.") }
            Section {
                NavigationLink { DailyLimits() } label: { Text("Daily limits").type(.body) }.accessibilityIdentifier("daily-limits")
                Picker(selection: model.number(.recallHours, else: 20)) { ForEach([4, 8, 12, 20, 24, 48, 72], id: \.self) { Text(Duration.seconds($0 * 3600), format: .units(allowed: [.hours], width: .wide)).tag($0) } } label: { Text("Count as recall after").type(.body) }
            } footer: { Note("A review answered sooner still updates your schedule, but does not count as remembering.") }
        }
    }
    /// 1 is Monday on the server; the calendar's first name is Sunday.
    private func day(_ n: Int) -> String { var c = Calendar(identifier: .gregorian); c.locale = locale; return c.standaloneWeekdaySymbols[n % 7] }
}

private struct ZoneList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    var body: some View {
        let all = TimeZone.knownTimeZoneIdentifiers.filter { words.isEmpty || $0.replacingOccurrences(of: "_", with: " ").localizedStandardContains(words) }
        SettingsList(title: "Time zone") {
            if words.isEmpty {
                Section { row(model.zone.identifier) }
                if TimeZone.current.identifier != model.zone.identifier { Section { row(TimeZone.current.identifier) } header: { Text("This phone").type(.caption) } }
            }
            Section { ForEach(all, id: \.self) { row($0) }; if all.isEmpty { Text("Nothing found").type(.body).foregroundStyle(Color.muted) } }
        }
        .searchable(text: $words, prompt: Text("Search city or region"))
    }
    private func row(_ id: String) -> some View {
        Button { model.change(.timezone, to: .text(id)); dismiss() } label: {
            HStack { Text(verbatim: id.replacingOccurrences(of: "_", with: " ")).type(.body).foregroundStyle(Color.ink).environment(\.layoutDirection, .leftToRight); Spacer(); if id == model.zone.identifier { Image(systemName: "checkmark").foregroundStyle(Color.brand) } }.contentShape(.rect)
        }
        .accessibilityAddTraits(id == model.zone.identifier ? .isSelected : [])
    }
}

// MARK: Look

private struct AppearancePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        @Bindable var model = model
        SettingsList(title: "Appearance") {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: Space.m, alignment: .top)], spacing: Space.m) {
                    ForEach(Theme.allCases) { t in
                        let locked = model.isLocked(t)
                        let sold = locked ? model.shop.selling(t.rawValue) : nil
                        Button { if locked { dismiss(); model.getIt(t.rawValue) } else { withAnimation(Motion.quick) { model.theme = t } } } label: {
                            ThemeTile(theme: t, isOn: model.theme == t).overlay(alignment: .topTrailing) { if locked { Image(systemName: "lock.fill").font(.caption).foregroundStyle(Color.ink).padding(Space.s).background(Color.card, in: .circle).padding(Space.s) } }
                        }
                        .buttonStyle(PressStyle()).disabled(locked && sold == nil).accessibilityAddTraits(model.theme == t ? .isSelected : []).accessibilityIdentifier("theme-\(t.id)")
                    }
                }
                .padding(.vertical, Space.s)
            } header: { Text("Theme").type(.caption) } footer: { if Theme.allCases.contains(where: model.isLocked) { Note("A theme with a lock is not yours yet. Tap it to see it in the shop, if it is there already.") } }
            Section {
                Picker(selection: $model.textSize) { Text("Default").tag("default"); Text("Large").tag("large"); Text("Larger").tag("larger") } label: { Text("Text size").type(.body) }
                Toggle(isOn: $model.highContrast) { Text("High contrast").type(.body) }
            } footer: { Note("On top of the text size of your phone.") }
            Section {
                Picker(selection: $model.motivation) { ForEach(Motivation.Mode.allCases, id: \.self) { Text($0.name).type(.body).tag($0) } } label: { Text("Daily motivation") }.pickerStyle(.inline).labelsHidden()
                if model.isDemo { Toggle(isOn: $model.showsPins) { Text("Show my pinned lines").type(.body) } }
            } header: { Text("Daily motivation").type(.caption) } footer: { Note("Kept on this phone, as each browser keeps its own.") }
        }
        .sensoryFeedback(.selection, trigger: model.theme)
        .task { if model.shop.list == nil, Theme.allCases.contains(where: model.isLocked) { await model.shop.load() } }
    }
}

// MARK: Notifications

/// Chime or bell; each is heard as it is chosen.
private struct EndSoundPicker: View {
    @State private var sound = EndSounds.chosen
    @Environment(AppModel.self) private var model
    var body: some View {
        Picker(selection: $sound) { Text("Chime").tag(EndSound.chime); Text("Bell").tag(EndSound.bell) } label: { Text("Sound at the end").type(.body) }.accessibilityIdentifier("end-sound")
            .onChange(of: sound) { EndSounds.chosen = sound; EndSounds.play(sound); if model.study.clock != nil { model.study.follow() } }
    }
}

private struct NotificationsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    var body: some View {
        @Bindable var study = model.study
        SettingsList(title: "Notifications") {
            Section {
                switch Knocks.shared.status {
                case .notDetermined: Button { Task { await Knocks.shared.ask(); study.follow() } } label: { Text("Allow notifications on this phone").type(.body) }.accessibilityIdentifier("allow")
                case .denied: Button { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) } } label: { Text("Turn on in the phone's Settings").type(.body) }
                default:
                    Toggle(isOn: $study.rings) { Text("When the study time is over").type(.body) }
                    if study.rings { EndSoundPicker() }
                    QuizOfferToggle()
                    Toggle(isOn: Binding { Knocks.shared.tells } set: { Knocks.shared.tells = $0; model.day.show() }) { Text("My reminders").type(.body) }.accessibilityIdentifier("tells")
                }
            } footer: { Note("While the study timer runs, it also stands in the Dynamic Island and on the Lock Screen. A reminder made on the website rings here once the app was opened after it.") }
            QuietHours()
            Section { Toggle(isOn: model.flag(.morningEmail)) { Text("Morning email").type(.body) } } footer: { Note("One email a day with what is late, due today and coming up. Only on days there is something to list.") }
            Section { Toggle(isOn: model.flag(.urgentEmail)) { Text("Urgent notice email").type(.body) } } footer: { Note("When a class rep posts an urgent notice: once each.") }
            Section { DatePicker(selection: time, displayedComponents: .hourAndMinute) { Text("Review time of day").type(.body) } } footer: { Note("The Android app reminds you at this time when reviews are due. Reminders on this phone come in a later build.") }
        }
        .task(id: phase) { await Knocks.shared.look(); study.follow() }
    }
    private var time: Binding<Date> {
        let c = Calendar(identifier: .gregorian)
        return Binding {
            let p = (model.saved?.user.reviewTime ?? "18:00").split(separator: ":").compactMap { Int($0) }
            return c.date(bySettingHour: p.first ?? 18, minute: p.count > 1 ? p[1] : 0, second: 0, of: .now) ?? .now
        } set: { let d = c.dateComponents([.hour, .minute], from: $0); model.change(.reviewTime, to: .text(String(format: "%02d:%02d", d.hour!, d.minute!))) }
    }
}

// MARK: Privacy and AI

private struct PrivacyPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var usage: Bool?
    @State private var trouble: SignInTrouble?
    var body: some View {
        SettingsList(title: "Privacy and data") {
            if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) } }
            Section { Toggle(isOn: model.flag(.compares)) { Text("Compare me anonymously").type(.body) } } footer: { Note(verbatim: LegalText.say("compareBody", locale)) }
            Section {
                Toggle(isOn: Binding { usage ?? true } set: { set($0) }) { Text("Usage analytics").type(.body) }.disabled(usage == nil)
            } footer: { Note(verbatim: LegalText.say("usageBody", locale) + " " + LegalText.say("usageNote", locale)) }
            Section { ForEach([LegalText.Kind.privacy, .terms]) { k in NavigationLink { LegalView(kind: k) } label: { Text(k.name).type(.body) } } }
        }
        .task { if model.isDemo { usage = true } else { do { usage = try await model.call { try await $0.usage(token: $1) } } catch { trouble = SignInTrouble(error, google: false) } } }
    }
    private func set(_ on: Bool) {
        let before = usage; usage = on; trouble = nil
        guard !model.isDemo else { return }
        Task { do { usage = try await model.call { try await $0.setUsage(on, token: $1) } } catch { usage = before; trouble = SignInTrouble(error, google: false) } }
    }
}

private struct AIPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var choice: AIChoice?
    @State private var asks = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        SettingsList(title: "AI") {
            if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong); if choice == nil { Button { Task { await load() } } label: { Text("Try again").type(.headline) } } } }
            Section {
                Toggle(isOn: Binding { choice?.enabled ?? false } set: { if $0 { asks = true } else { set(false) } }) { Text("AI features").type(.body) }.disabled(choice == nil || (choice?.available == false && choice?.enabled == false)).accessibilityIdentifier("ai-switch")
            } footer: { if choice?.available == false { Note("AI is not connected yet. Everything else works as usual.") } else { Note(verbatim: LegalText.say("off", locale)) } }
            Section { ForEach(["sent", "notSent", "others", "keep"], id: \.self) { Text(verbatim: LegalText.say($0, locale)).type(.detail).foregroundStyle(Color.ink) } } header: { Text("What is shared, and with whom").type(.caption) }
        }
        .sheet(isPresented: $asks) { if let choice { AIConsent(choice: choice) { set(true, backup: $0) } } }
        .task { await load() }
    }
    private func load() async { if model.isDemo { choice = .shown(on: true); return }; trouble = nil; do { choice = try await model.call { try await $0.ai(token: $1) } } catch { trouble = SignInTrouble(error, google: false) } }
    private func set(_ on: Bool, backup: Bool = false) { if model.isDemo { choice = .shown(on: on); return }; trouble = nil; Task { do { choice = try await model.call { try await $0.setAI(on, backup: backup, token: $1) } } catch { trouble = SignInTrouble(error, google: false) } } }
}

/// The website's consent, in its own words: turning AI on is the student's yes to exactly this.
struct AIConsent: View {
    let choice: AIChoice, agree: (Bool) -> Void
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var backup = false
    private func say(_ k: String) -> String { LegalText.say(k, locale) }
    var body: some View {
        let open = choice.providers.filter(\.isPrivate), spare = choice.providers.filter { choice.backup.contains($0.key) }
        NavigationStack {
            List { Group {
                Section { VStack(alignment: .leading, spacing: Space.s) { Text(verbatim: say("titleAuto")).type(.heading); Text(verbatim: say("intro")).type(.body) }.foregroundStyle(Color.ink) }
                Section { ForEach(["sent", "notSent", "others", "keep", "off"], id: \.self) { Text(verbatim: say($0)).type(.detail) } }
                Section { if open.isEmpty { Text(verbatim: say("backupNeeded")).type(.detail) } else { Text(verbatim: say("autoList")).type(.detail); names(open) } }
                if !spare.isEmpty { Section { Toggle(isOn: $backup) { Text(verbatim: say("backup")).type(.detail) }; names(spare) } footer: { Note(verbatim: say("backupBody")) } }
            }.listRowBackground(Color.card).foregroundStyle(Color.ink) }
            .scrollContentBackground(.hidden).background(Color.paper).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
            .foot { Button { agree(backup); dismiss() } label: { Text("Turn on AI") }.buttonStyle(MainButton()).disabled(choice.needsBackup && !backup) }
        }
        .tint(.brand)
    }
    private func names(_ list: [AIChoice.Provider]) -> some View {
        ForEach(list) { p in VStack(alignment: .leading, spacing: 0) { Text(verbatim: p.label).type(.headline); if p.passesOn { Text(verbatim: say("router").replacingOccurrences(of: "{provider}", with: p.label)).type(.caption) } } }
    }
}
