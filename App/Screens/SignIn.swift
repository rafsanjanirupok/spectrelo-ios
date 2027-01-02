import AuthenticationServices
import SpectreloCore
import SwiftUI

/// What went wrong, in one sentence for the student, and the step it stopped at for us (each failed try costs a cable install).
struct SignInTrouble: Equatable {
    let words: LocalizedStringResource?, fromServer: String?, step: String

    static func == (a: SignInTrouble, b: SignInTrouble) -> Bool { a.step == b.step && a.fromServer == b.fromServer }

    /// nil: the student closed the window, which is no trouble.
    init?(_ error: any Error, google: Bool) {
        let failed: LocalizedStringResource = google ? "Google sign-in did not work. Try again, or use your email." : "That did not work. Try again."
        switch error {
        case GoogleRequest.Failure.cancelled, is CancellationError: return nil
        case let e as ASWebAuthenticationSessionError where e.code == .canceledLogin: return nil
        case GoogleRequest.Failure.offline, APIError.offline: words = "No internet. Check the connection and try again."; fromServer = nil; step = "offline"
        case GoogleRequest.Failure.window(let w): words = failed; fromServer = nil; step = "google-window \(w)"
        case GoogleRequest.Failure.trade(let status, let w): words = failed; fromServer = nil; step = "google-token \(status) \(w)"
        case APIError.refused(let status, let p):
            words = status == 429 ? "Too many tries. Wait a minute and try again." : p?.words == nil ? failed : nil
            fromServer = status == 429 ? nil : p?.words; step = "server \(status) \(p?.code ?? "-")"
        case APIError.unreadable(let status): words = failed; fromServer = nil; step = "answer \(status)"
        case let e as VaultError: words = "This phone could not keep the sign-in. Restart it and try again."; fromServer = nil; step = "keychain \(e.status)"
        case let e as ASWebAuthenticationSessionError: words = failed; fromServer = nil; step = "window \(e.code.rawValue)"
        default: words = failed; fromServer = nil; step = "other \((error as NSError).domain) \((error as NSError).code)"
        }
    }
}

struct TroubleText: View {
    let trouble: SignInTrouble
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let s = trouble.fromServer { Text(verbatim: s).type(.detail) } else if let w = trouble.words { Text(w).type(.detail) }
            if trouble.step != "offline" { Text(verbatim: trouble.step).type(.caption).opacity(0.75).environment(\.layoutDirection, .leftToRight) } // the words above say it all
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine).accessibilityIdentifier("trouble")
    }
}

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var web
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var newcomer: Newcomer?
    @State private var usesEmail = false
    /// Kept here, so that closing the form does not throw away what was typed. The password is never kept.
    @State private var email = ""
    @State private var page: LegalText.Kind?
    @State private var tilt: CGFloat = 0

    struct Newcomer: Identifiable { let account: API.NewAccount, picture: URL?; var id: String { account.id } }

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .bottom) {
                Color.field.ignoresSafeArea()
                PrismView(bands: Self.bands, geometry: PrismGeometry(size: .zero, x: 0.38, y: 0.44 + tilt * 0.12, reach: 0.17, top: 0.3 - tilt * 0.5, bottom: 0.94 - tilt * 0.5))
                    .frame(height: box.size.height * 0.68).frame(maxHeight: .infinity, alignment: .top).ignoresSafeArea()
                    .contentShape(.rect)
                    .gesture(DragGesture().onChanged { v in if !still { withAnimation(.interactiveSpring) { tilt = max(-0.3, min(0.3, v.translation.height / 900)) } } }.onEnded { _ in withAnimation(.spring(duration: 0.7, bounce: 0.45)) { tilt = 0 } })
                VStack(alignment: .leading, spacing: 0) {
                    Text("Put your time in.\nSee where it goes.").type(.display)
                    Text("Books, exams and your plan, in one place.").type(.body).opacity(0.9).padding(.top, Space.s).padding(.bottom, Space.l)
                    if let trouble { TroubleText(trouble: trouble).padding(Space.m).background(.white.opacity(0.16), in: .rect(cornerRadius: Size.inner)).padding(.bottom, Space.m).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    Button(action: google) {
                        HStack(spacing: Space.s) {
                            if isBusy { ProgressView().tint(.night) } else { Image("GoogleG").resizable().frame(width: 20, height: 20) }
                            Text("Continue with Google")
                        }
                    }
                    .buttonStyle(MainButton(fill: .white, text: .night)).disabled(isBusy).accessibilityIdentifier("google")
                    HStack(spacing: 0) {
                        Button { usesEmail = true } label: { Text("Use email").type(.headline).frame(maxWidth: .infinity, minHeight: Size.button).contentShape(.rect) }.accessibilityIdentifier("email")
                        Button { model.lookAround() } label: { Text("Look around").type(.headline).frame(maxWidth: .infinity, minHeight: Size.button).contentShape(.rect) }.accessibilityIdentifier("look-around")
                    }
                    .disabled(isBusy)
                    HStack(spacing: Space.l) {
                        Button { page = .terms } label: { Text("Terms") }
                        Button { page = .privacy } label: { Text("Privacy") }
                        Spacer()
                        Menu { ForEach(AppLanguage.allCases) { l in Button { model.language = l } label: { Text(verbatim: l.ownName) } } } label: { Label { Text(verbatim: model.language.ownName) } icon: { Image(systemName: "globe") } }.accessibilityIdentifier("language")
                    }
                    .type(.detail).opacity(0.92).frame(minHeight: Size.tap)
                }
                .padding(.horizontal, Space.xl).padding(.bottom, Space.s).frame(maxWidth: 480)
            }
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white).tint(.white)
        .animation(Motion.settle, value: trouble)
        .sheet(item: $newcomer) { n in NewcomerView(newcomer: n) }
        .sheet(isPresented: $usesEmail) { EmailView(email: $email) }
        .sheet(item: $page) { LegalSheet(kind: $0) }
    }

    private static let bands = Day.bands([Subject.physics, .chemistry, .maths].map { Session(id: $0.rawValue, subject: $0, minutes: 1, isDone: true) })

    private func google() {
        guard !isBusy, !model.isDemo else { return }
        isBusy = true; trouble = nil
        Task {
            defer { isBusy = false }
            do {
                let info = Bundle.main, client = info.object(forInfoDictionaryKey: "GoogleClientID") as? String ?? "", server = info.object(forInfoDictionaryKey: "GoogleServerClientID") as? String ?? ""
                let ask = GoogleRequest(clientID: client, serverClientID: server)
                let back = try await web.authenticate(using: ask.url(language: model.language.rawValue), callback: .customScheme(ask.scheme), additionalHeaderFields: [:])
                let proof = try await ask.idToken(for: ask.code(from: back)), picture = GoogleRequest.picture(in: proof)
                if let n = try await model.signInWithGoogle(picture: picture, credential: proof) { newcomer = Newcomer(account: n, picture: picture) }
            } catch { trouble = SignInTrouble(error, google: true) }
        }
    }
}

/// A Google account the server does not know yet: the student confirms the name and their age.
private struct NewcomerView: View {
    let newcomer: SignInView.Newcomer
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(text: $name) { Text("Your name") }.type(.body).textContentType(.givenName).submitLabel(.done)
                } header: { Text(verbatim: newcomer.account.email).type(.caption).textCase(nil) } footer: { Text("Classmates see this name. You can change it later.").type(.caption) }
                if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) } }
                Section {
                    Button(action: create) { if isBusy { ProgressView().tint(.onBrand) } else { Text("Create my account") } }.buttonStyle(MainButton())
                        .disabled(isBusy || name.trimmingCharacters(in: .whitespaces).isEmpty).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                } footer: { Text("By creating the account you confirm that you are 6 or older and accept the Terms.").type(.caption) }
            }
            .scrollContentBackground(.hidden).background(Color.paper).navigationTitle("Welcome").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .onAppear { name = newcomer.account.suggestedName }
    }

    private func create() {
        isBusy = true; trouble = nil
        Task {
            defer { isBusy = false }
            do { _ = try await model.signInWithGoogle(name: name.trimmingCharacters(in: .whitespaces), picture: newcomer.picture, credential: newcomer.account.credential); dismiss() } catch { trouble = SignInTrouble(error, google: true) }
        }
    }
}

private struct EmailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var email: String
    /// Kept while going back and forth to the new-account page.
    @State private var name = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @FocusState private var focus: Field?
    enum Field { case email, password }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(text: $email) { Text("Email") }.type(.body).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($focus, equals: .email).submitLabel(.next).onSubmit { focus = .password }
                    SecureField(text: $password) { Text("Password") }.type(.body).textContentType(.password).focused($focus, equals: .password).submitLabel(.go).onSubmit(send)
                }
                if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) } }
                Section {
                    Button(action: send) { if isBusy { ProgressView().tint(.onBrand) } else { Text("Sign in") } }.buttonStyle(MainButton()).disabled(isBusy || email.isEmpty || password.isEmpty)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section {
                    NavigationLink { ForgotView(email: $email) } label: { Text("Forgot the password?").type(.body) }
                    NavigationLink { NewAccountView(name: $name, email: $email) } label: { Text("New here? Create an account").type(.body) }.accessibilityIdentifier("new-account")
                }
            }
            .scrollContentBackground(.hidden).background(Color.paper).navigationTitle("Sign in").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand)
        .onAppear { focus = email.isEmpty ? .email : .password }
    }

    private func send() {
        guard !isBusy, !model.isDemo, !email.isEmpty, !password.isEmpty else { return }
        isBusy = true; trouble = nil
        Task {
            defer { isBusy = false }
            do { try await model.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password); dismiss() } catch { trouble = SignInTrouble(error, google: false) }
        }
    }
}

/// An account whose email was never confirmed: the server lets it do only this.
struct VerifyView: View {
    let email: String
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var isBusy = false
    @State private var sent = false
    @State private var trouble: SignInTrouble?

    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: Space.m) {
            Text("Confirm your email").type(.display).foregroundStyle(Color.ink)
            Text("Type the 6 digits we sent to \(email).").type(.body).foregroundStyle(Color.muted)
            TextField(text: $code) { Text(verbatim: "000000") }.type(.display, digits: true).keyboardType(.numberPad).textContentType(.oneTimeCode).environment(\.layoutDirection, .leftToRight)
                .padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.panel)).wholeBox()
                .onChange(of: code) { _, new in code = Digits.latin(new, atMost: 6); if code.count == 6 { run { try await model.verify(code: code) } } }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if sent { Text("A new code is on its way.").type(.detail).foregroundStyle(Color.right) }
            Button { run { try await model.verify(code: code) } } label: { if isBusy { ProgressView().tint(.onBrand) } else { Text("Confirm") } }.buttonStyle(MainButton()).disabled(isBusy || code.count < 6)
            HStack {
                Button { run { try await model.resendCode(); sent = true } } label: { Text("Send a new code").type(.headline).frame(minHeight: Size.tap).contentShape(.rect) }
                Spacer()
                Button { Task { await model.signOut() } } label: { Text("Sign out").type(.headline).frame(minHeight: Size.tap).contentShape(.rect) }
            }
            Text("A code works for 15 minutes.").type(.caption).foregroundStyle(Color.muted)
        }
        .padding(Space.xl).frame(maxWidth: 480).frame(maxWidth: .infinity) }
        .defaultScrollAnchor(.center).scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively).background(Color.paper)
    }

    private func run(_ work: @escaping () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true; trouble = nil; sent = false
        Task { defer { isBusy = false }; do { try await work() } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

struct PausedAccountView: View {
    let until: String?
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var open
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Spacer()
            Text("Your account is paused").type(.display).foregroundStyle(Color.ink)
            if let until, let date = try? Date(until, strategy: .iso8601) { Text("Until \(Text(date, format: .dateTime.day().month(.wide).year()))").type(.headline).foregroundStyle(Color.ink) }
            Text("If you think this is a mistake, write to us.").type(.body).foregroundStyle(Color.muted)
            Button { open(LegalText.mail) } label: { Text("Write to us") }.buttonStyle(MainButton()).padding(.top, Space.s)
            Button { Task { await model.signOut() } } label: { Text("Sign out").type(.headline).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }
            Spacer()
        }
        .padding(Space.xl).frame(maxWidth: 480).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
    }
}

private struct NewAccountView: View {
    @Binding var name: String
    @Binding var email: String
    @Environment(AppModel.self) private var model
    @State private var password = ""
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?

    var body: some View {
        Form {
            Group {
                Section {
                    TextField(text: $name) { Text("Your name") }.type(.body).textContentType(.name)
                    TextField(text: $email) { Text("Email") }.type(.body).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField(text: $password) { Text("Password") }.type(.body).textContentType(.newPassword).submitLabel(.go).onSubmit(create)
                } footer: { Text("At least 6 characters.").type(.caption) }
                if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) } }
            }
            .listRowBackground(Color.card)
            Section {
                Button(action: create) { if isBusy { ProgressView().tint(.onBrand) } else { Text("Create my account") } }.buttonStyle(MainButton())
                    .disabled(isBusy || !isReady).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } footer: { Text("By creating the account you confirm that you are 6 or older and accept the Terms.").type(.caption) }
        }
        .scrollContentBackground(.hidden).softEdges().background(Color.paper).navigationTitle("New account").navigationBarTitleDisplayMode(.inline)
    }

    private var isReady: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !email.isEmpty && password.count >= 6 }

    private func create() {
        guard isReady, !isBusy, !model.isDemo else { return }
        isBusy = true; trouble = nil
        Task { defer { isBusy = false }; do { try await model.register(name: name.trimmingCharacters(in: .whitespaces), email: email.trimmingCharacters(in: .whitespaces), password: password) } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

/// A code by email, then a new password, then straight in.
private struct ForgotView: View {
    @Binding var email: String
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var password = ""
    @State private var isSent = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?

    var body: some View {
        Form {
            Group {
                Section {
                    TextField(text: $email) { Text("Email") }.type(.body).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().onChange(of: email) { withAnimation(Motion.settle) { isSent = false; code = "" } }
                } footer: { Text(isSent ? "If this address has an account, a code is on its way." : "We send a 6-digit code to this address.").type(.caption) }
                if isSent {
                    Section {
                        TextField(text: $code) { Text("Code from your email") }.type(.body, digits: true).keyboardType(.numberPad).textContentType(.oneTimeCode).onChange(of: code) { _, new in code = Digits.latin(new, atMost: 6) }
                        SecureField(text: $password) { Text("New password") }.type(.body).textContentType(.newPassword).submitLabel(.go).onSubmit(next)
                    } footer: { Text("At least 6 characters.").type(.caption) }
                    Section { Button { send() } label: { Text("Send a new code").type(.body) }.disabled(isBusy) } footer: { Text("A code works for 15 minutes.").type(.caption) }
                }
                if let trouble { Section { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) } }
            }
            .listRowBackground(Color.card)
            Section {
                Button(action: next) { if isBusy { ProgressView().tint(.onBrand) } else { Text(isSent ? "Save and sign in" : "Send me a code") } }.buttonStyle(MainButton())
                    .disabled(isBusy || !isReady).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden).softEdges().background(Color.paper).navigationTitle("New password").navigationBarTitleDisplayMode(.inline)
    }

    private var isReady: Bool { !email.isEmpty && (!isSent || (code.count == 6 && password.count >= 6)) }
    private var address: String { email.trimmingCharacters(in: .whitespaces) }

    private func next() {
        guard isReady else { return }
        if isSent { run { try await model.api.reset(email: address, code: code, password: password); try await model.signIn(email: address, password: password) } } else { send() }
    }
    private func send() { run { try await model.api.forgot(email: address); withAnimation(Motion.settle) { isSent = true; code = "" } } }
    private func run(_ work: @escaping () async throws -> Void) {
        guard !isBusy, !model.isDemo else { return }
        isBusy = true; trouble = nil
        Task { defer { isBusy = false }; do { try await work() } catch { trouble = SignInTrouble(error, google: false) } }
    }
}
