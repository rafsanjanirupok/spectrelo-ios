import SpectreloCore
import Network
import SwiftUI

enum AppTab: String, Hashable { case today, books, exams, shop, search }

@Observable
final class AppModel {
    enum Account: Equatable { case signedOut, guest, signedIn(SavedAccount) }

    /// As the server last had it; `saved` shows it with what was changed here since.
    private(set) var account: Account = .signedOut
    private(set) var unsent = Unsent()
    /// Why a setting went back, and whether some still wait for the internet.
    private(set) var settingsTrouble: SignInTrouble?
    private(set) var isWaiting = false
    /// The copy of the student's own records on this phone: what waits in it, and what its owner should know.
    private(set) var pocket = Pocket.News()
    func pocketWasRead() { pocket.twins = 0; pocket.refused = []; Task { await Pocket.shared.heard() } }
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var isAdopting = false
    var tab: AppTab = .today
    var language: AppLanguage {
        didSet {
            keeper.api.language = language.rawValue; study.language = language; save()
            if isDemo || saved == nil { openDoors() } else { day.show() }
            if !isAdopting, language != oldValue { if !isDemo { UserDefaults.standard.set(true, forKey: "language-chosen") }; change(.language, to: .text(language.rawValue)) }
        }
    }
    var theme: Theme { get { Themes.shared.now } set { Themes.shared.now = newValue; lookChanged() } }
    /// "default", "large" or "larger": steps on top of the phone's own text size, as on the website.
    var textSize: String { didSet { if textSize != oldValue { lookChanged() } } }
    var highContrast: Bool { get { Themes.shared.strong } set { Themes.shared.strong = newValue; lookChanged() } }
    /// Kept on this phone, like the website keeps it in the browser.
    var motivation: Motivation.Mode { didSet { save() } }
    var showsPins: Bool { didSet { save() } }
    /// The mark on the bell. Only made-up news in the pictures so far, so a real account never shows it.
    var hasNews: Bool { day.hasNews }
    /// What was searched for on this phone, newest first; nil until the first time. Forgotten at sign-out.
    var recent: [String]? { didSet { if !isDemo { UserDefaults.standard.set(recent, forKey: "recent") } } }
    func remember(_ words: String) {
        let w = words.trimmingCharacters(in: .whitespaces)
        if !w.isEmpty { recent = Array(([w] + (recent ?? []).filter { $0 != w }).prefix(6)) }
    }
    var zone: TimeZone { saved?.user.zone ?? .current }
    var showsYou = false
    /// The page of the settings to open them at.
    var opensSettings: SettingsPage?
    /// Asked for from another page: My learning on Today, and the study timer.
    var opensLearning = false
    var opensClock = false
    let study = StudyModel.shared
    let shelf = ShelfModel()
    let exams = ExamsModel()
    let courses = CoursesModel()
    let shop = ShopModel()
    let day = DayModel()
    let kept = KeptModel()
    let files = FilesModel()
    /// The student's own exams once signed in; made-up ones for a guest and in pictures, on the phone only.
    private func openDoors(isNew: Bool = false) {
        
        if isNew { LastSeen.shared.clear() }
        if !isDemo, isNew || saved == nil { ScanDesk.forgetAll() }
        classes.ready(for: self)
        if !isDemo, let saved { Pocket.shared.open(for: saved.user.id) }
        Knocks.shared.act = { [weak self] id, later in guard let day = self?.day else { return }; if later { try? await day.snooze(id, .hour) } else { StudyModel.shared.tick(API.bell + id, true); await day.load() } }
        if !isDemo, saved != nil { day.enter(zone: zone, isNew: isNew) { [weak self] in try await self?.examDoor() ?? { throw CancellationError() }() } } else { day.enterMadeUp(language: language, zone: zone, isNew: isNew) }
        // The real shop for everybody, signed in or not; a made-up one only in the pictures.
        let asked = UserDefaults.standard.string(forKey: "screen")
        if isDemo { let till = shop.till ?? MadeUpTill(isOld: asked == "orders" || asked == "receipt"), made = MadeUpShop(language: language.rawValue, isEmpty: UserDefaults.standard.bool(forKey: "empty"), hasNext: asked == "item-next", till: till).api(); shop.enter(isSignedIn: true, till: till) { (made, "made-up") } }
        else if saved != nil { shop.enter(isSignedIn: true) { [weak self] in try await self?.examDoor() ?? { throw CancellationError() }() } } else { let api = keeper.api; shop.enter(isSignedIn: false) { (api, nil) } }
        shop.tell = { [weak self] in guard let self, !isDemo else { return }; await refresh(); await loadShelf(); await courses.load(); await exams.load() }
        files.settled = { [weak self, kept] all in kept.settle(own: all); for f in all where self?.isDemo == false && kept.halves[KeptBook.id(of: f)] != nil { self?.keep(f) } }
        if isDemo { kept.enter(KeptFiles(folder: .temporaryDirectory.appending(path: "kept-made-up"), vault: MemoryVault()), owner: "demo") } else { kept.enter(saved == nil ? nil : keeper.kept, owner: saved?.user.id ?? "") }
        guard !isDemo, saved != nil else { exams.enterMadeUp(language: language); courses.enterMadeUp(language: language); if isDemo { files.enterMadeUp(language: language) } else { files.clear() }; planner.enterMadeUp(language: language, zone: zone); return }
        planner.enter(zone: zone, isNew: isNew) { [weak self] in try await self?.examDoor() ?? { throw CancellationError() }() }
        files.enter { [weak self] in try await self?.examDoor() ?? { throw CancellationError() }() }
        courses.enter { [weak self] in try await self?.examDoor() ?? { throw CancellationError() }() }
        exams.enter { [weak self] in try await self?.examDoor() ?? { throw CancellationError() }() }
    }
    private func examDoor() throws -> (API, String) { (keeper.api, try pass()) }
    /// The student's own books; samples only for a guest and in pictures.
    var books: [Book] { hasOwnBooks ? shelf.books : Sample.books }
    var openBooks: [Book] { hasOwnBooks ? shelf.reading : Sample.open }
    /// Made-up things to look at: for a guest and in the pictures, never for a student who is signed in.
    var hasSamples: Bool { isDemo ? UserDefaults.standard.string(forKey: "student") == nil : saved == nil }
    var hasOwnBooks: Bool { isDemo ? shelf.isLoaded : saved != nil }
    /// Pictures and tests: made-up student, nothing is sent anywhere.
    let isDemo: Bool
    private var keeper: AccountKeeper

    init() {
        let store = UserDefaults.standard
        isDemo = ProcessInfo.processInfo.arguments.contains("-demo")
        recent = isDemo ? nil : store.stringArray(forKey: "recent")
        motivation = store.string(forKey: "motivation").flatMap(Motivation.Mode.init) ?? .quran
        showsPins = store.object(forKey: "pins") as? Bool ?? true
        let language = store.string(forKey: "language").flatMap(AppLanguage.init) ?? AppLanguage(preferred: Bundle.main.preferredLocalizations)
        self.language = language; study.language = language
        textSize = store.string(forKey: "text-size") ?? "default"
        Themes.shared.strong = store.bool(forKey: "contrast")
        Themes.shared.now = store.string(forKey: "theme").flatMap(Theme.init) ?? .system
        let api = API(language: language.rawValue, device: UITraitCollection.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone", transport: LastSeen.shared.over(Pocket.shared.over(Rehearsal.server ?? API.network)))
        keeper = AccountKeeper(api: api, vault: Keychain(service: Rehearsal.service), folder: Rehearsal.folder); Rehearsal.begin(keeper)
        if isDemo {
            let screen = store.string(forKey: "screen")
            if store.string(forKey: "student") != nil { shelf.show(Shelf()) } // somebody new, with nothing of their own yet
            switch screen {
            case "books", "book", "reader", "slides", "slides-sample": tab = .books
            case "shelf", "folder", "kept", "files": tab = .books; shelf.show(.madeUp)
            case "courses", "course", "course-exam", "batch", "lesson": tab = .books; courses.isChosen = true
            case "exams", "exam", "result", "exam-rules", "exam-again", "exam-saved", "exam-ranking", "bank", "bank-chapter", "bank-result": tab = .exams
            case "shop", "item", "item-book", "item-course", "item-next", "items", "cart", "checkout", "orders", "receipt": tab = .shop
            case "search": tab = .search
            default: break
            }
            var made = User(id: "demo", displayName: "Nadia Karim", email: "nadia@example.com", emailVerified: true); made.currency = "BDT"; made.currencies = ["BDT", "USD", "AED"]; if store.bool(forKey: "teacher") { made.tutorStatus = "approved" }
            account = screen == "signin" ? .signedOut : .signedIn(SavedAccount(user: made))
            if case .signedIn(var a) = account { a.user.dailyGoal = 90; a.user.hasPassword = false; a.user.weekStart = 6; a.user.reviewTime = "18:30"; a.user.recallHours = 20; a.user.timezone = "Asia/Dhaka"; account = .signedIn(a) }
            if screen?.hasPrefix("setup") == true, case .signedIn(var a) = account { a.user.onboardingCompleted = false; account = .signedIn(a) }
        } else if let saved = keeper.saved() {
            account = .signedIn(saved); unsent = keeper.unsent(); places = keeper.places(); scores = store.data(forKey: "quiz-scores").flatMap { try? JSONDecoder().decode(QuizScores.self, from: $0) } ?? QuizScores(); if let s = keeper.shelf() { shelf.show(s) }
        }
        if isDemo { if store.bool(forKey: "away") { pocket.isAway = true; pocket.waiting = 2; pocket.refused = ["Newton's laws"] } } else {
            Task { await Pocket.shared.listen { n in Task { @MainActor [weak self] in self?.pocket = n } } }
        }
        openDoors()
    }

    private func save() {
        guard !isDemo else { return }
        UserDefaults.standard.set(language.rawValue, forKey: "language")
        UserDefaults.standard.set(theme.rawValue, forKey: "theme")
        UserDefaults.standard.set(textSize, forKey: "text-size")
        UserDefaults.standard.set(highContrast, forKey: "contrast")
        UserDefaults.standard.set(motivation.rawValue, forKey: "motivation")
        UserDefaults.standard.set(showsPins, forKey: "pins")
        // The system's own words (share sheet, keyboard buttons) follow from the next start.
        UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
    }

    var saved: SavedAccount? { if case .signedIn(let a) = account { SavedAccount(user: unsent.shown(on: a.user), picture: a.picture) } else { nil } }
    /// Until a tab reads the live account, the app says so plainly.
    var showsSampleNote: Bool { !isDemo }

    // MARK: Account

    /// Opened from saved data already; this only brings it up to date, then sends what waited.
    func refresh() async {
        guard !isDemo else { return }
        kept.look()
        await keeper.revokeLeftover()
        guard sending == nil, case .signedIn(let old) = account, let token = keeper.token() else { return }
        do {
            let new = try await keeper.api.me(token: token)
            Task { await loadShelf() }; Task { [keeper] in try? await Pocket.shared.refresh(keeper.api, token: token) }
            guard case .signedIn(old) = account, sending == nil else { return } // changed here meanwhile: that is newer
            unsent.settle(with: new); keeper.keep(unsent)
            receive(new)
            send(after: .zero); await sending?.value
        } catch APIError.refused(401, _) {
            await signOut(isAsked: false) // signed out from another device, or unused for 90 days
        } catch {} // no network or a busy server: what is saved stays
    }

    /// When the internet is back, what waits goes out without a tap.
    func watchNetwork() async {
        guard !isDemo else { return }
        for await path in NWPathMonitor() where path.status == .satisfied && (isWaiting || pocket.waiting > 0 || !kept.books.isEmpty || !kept.halves.isEmpty || (shelf.shown?.ebooks ?? []).contains { places[$0]?.needsSending == true }) { await refresh() }
    }

    // MARK: Books

    /// Where the student is in each book: here at once, on the account a moment later, and after a time without internet.
    private(set) var places = ReadingPlaces()
    @ObservationIgnored private var placing: [String: Task<Void, Never>] = [:]
    func pieces(of e: Ebook) throws -> Pieces { try keeper.api.pieces(of: e, token: pass()) }
    func turned(_ e: Ebook, to page: Int, of count: Int) {
        shelf.turned(e.id, to: page, of: count)
        guard !isDemo else { return }
        places.turned(e, to: page, of: count, at: .now); keeper.keep(places); sendPlace(e, after: .seconds(4))
    }
    func mark(_ e: Ebook, _ page: Int, _ on: Bool) {
        guard !isDemo else { return }
        places.mark(e, page, on); keeper.keep(places); sendPlace(e, after: .seconds(4))
    }
    func sendPlace(_ e: Ebook, after wait: Duration) {
        guard !isDemo, places[e]?.needsSending == true else { return }
        placing[e.id]?.cancel()
        placing[e.id] = Task {
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let token = keeper.token(), let going = places[e], going.needsSending else { return }
            var isTaken = false
            // Not cancelled half way: a list of bookmarks goes out whole or not at all.
            do { try await Task { [keeper] in try await keeper.api.send(going, for: e, token: token) }.value; isTaken = true }
            catch APIError.refused(let status, _) where [403, 404, 422].contains(status) { isTaken = true } // the book is not theirs any more: nothing to keep trying
            catch {}
            if isTaken, keeper.token() == token { places.sent(e, going); keeper.keep(places) }
        }
    }

    func loadShelf() async {
        guard !isDemo, saved != nil, let token = keeper.token() else { return }
        await shelf.load { [keeper, kept] in let s = try await keeper.newShelf(token: token); if keeper.token() == token { kept.settle(s) }; return s } isStill: { [keeper] in keeper.token() == token }
        if kept.hasOwn { await files.load() } // their 30 days begin again
        for e in shelf.shown?.ebooks ?? [] where shelf.trouble == nil && kept.halves[e.id] != nil { keep(e) } // the rest of a book that stopped half way
        for e in shelf.shown?.ebooks ?? [] {
            if let p = places[e], p.needsSending { shelf.turned(e.id, to: p.page, of: p.pages ?? 0); sendPlace(e, after: .zero) }
        }
        await holdCovers()
    }
    /// The covers of the saved books stay on this phone as long as the books do.
    private func holdCovers() async {
        guard !isDemo, let token = keeper.token() else { return }
        await shelf.hold((shelf.shown?.ebooks ?? []).filter { kept.books[$0.id] != nil }) { [keeper] in try await keeper.api.cover($0, token: token) }
    }
    /// Saves an own file for reading without internet.
    func keep(_ f: OwnFile) { kept.keep(own: f) { [files] in try await files.ask { try $0.pieces(of: f, token: $1) } } }
    /// A book's chapters. The server is asked first; without an answer, a book kept here opens from here.
    func open(_ e: Ebook) async throws -> OpenEbook {
        let isKept = kept.books[e.id] != nil
        do {
            let ask = Task { try await call { api, token in try await api.ebookAnswer(e.id, token: token) } }
            // On a line that hardly moves, a kept book does not wait.
            let limit = Task { if isKept { try await Task.sleep(for: .seconds(4)); ask.cancel() } }; defer { limit.cancel() }
            let answer = try await withTaskCancellationHandler { try await ask.value } onCancel: { ask.cancel() }
            guard let o = try? OpenEbook(answer: answer) else { throw APIError.unreadable(status: 200) }
            kept.renew(o, answer); return o
        } catch {
            if case APIError.refused(let status, _) = error, status < 500, status != 429 { if [403, 404].contains(status) { kept.remove(e.id) }; throw error }
            guard isKept, !Task.isCancelled else { throw error }
            switch kept.state(e.id) {
            case .opens: if let o = kept.read(e.id)?.0 { return o }; throw error
            case .asksForInternet: throw KeptTrouble.asksForInternet
            case .ended: throw KeptTrouble.ended
            case nil: throw error
            }
        }
    }
    /// Saves a book for reading without internet.
    func keep(_ e: Ebook) {
        kept.keep(e.id) { [self] in
            if isDemo { return await Self.madeUpFile(e) }
            let answer = try await call { api, token in try await api.ebookAnswer(e.id, token: token) }
            return (answer, try pieces(of: OpenEbook(answer: answer).ebook))
        }
        Task { await kept.ends(e.id); await holdCovers() }
    }
    @concurrent private static func madeUpFile(_ e: Ebook) async -> (Data, Pieces) {
        let file = MadeUpBook.pdf(title: e.title, pages: 24)
        let about: [String: Any] = ["id": e.id, "title": e.title, "version": e.version, "bytes": file.count, "access": "full", "locked": false, "format": "pdf", MadeUpBook.keeps: true, "bookmarks": [2, 5]]
        return ((try? JSONSerialization.data(withJSONObject: ["data": about])) ?? Data(), Pieces(data: file))
    }
    func cover(_ e: Ebook) async -> UIImage? {
        guard !isDemo, let token = keeper.token() else { return nil }
        return await shelf.cover(e) { [keeper] in try await keeper.api.cover(e, token: token) }
    }

    /// The best result of each quiz in the animated books, on this phone only, as the website keeps it in the browser.
    private(set) var scores = QuizScores()
    func scored(_ book: String, _ quiz: String, _ best: Double) {
        scores.done(book, quiz, best)
        if !isDemo { UserDefaults.standard.set(try? JSONEncoder().encode(scores), forKey: "quiz-scores") }
    }

    // MARK: Settings on the account

    /// Seen at once, on the account a moment later; without internet, when it is back.
    func change(_ s: Setting, to value: SettingValue) {
        guard case .signedIn(var a) = account, saved?.user[s] != value else { return }
        if isDemo { a.user[s] = value; account = .signedIn(a); return }
        unsent.change(s, to: value, server: a.user); keeper.keep(unsent); settingsTrouble = nil
        send(after: .milliseconds(500))
    }

    /// One at a time, so an older choice never arrives after a newer one.
    private func send(after wait: Duration) {
        guard sending == nil, !unsent.isEmpty else { return }
        sending = Task { try? await Task.sleep(for: wait); await push(); sending = nil }
    }

    private func push() async {
        while !unsent.isEmpty, case .signedIn(let a) = account, a.user.emailVerified, let token = keeper.token() {
            let sent = unsent
            do {
                let new = try await keeper.api.save(sent, token: token)
                guard keeper.token() == token else { return } // someone else signed in meanwhile
                unsent.forget(sent, server: new); keeper.keep(unsent); isWaiting = false
                receive(new)
            } catch APIError.refused(401, _) { await signOut(isAsked: false); return
            } catch let e as APIError where (400..<500).contains(e.status ?? 0) && e.status != 429 {
                guard keeper.token() == token else { return }
                unsent.forget(sent, server: a.user); keeper.keep(unsent); settingsTrouble = SignInTrouble(e, google: false)
                adopt(before: nil, signsIn: false) // back to what the account has
            } catch { isWaiting = true; return }
        }
        isWaiting = false
    }

    private func receive(_ new: User) {
        guard case .signedIn(let old) = account else { return }
        let a = SavedAccount(user: new, picture: old.picture)
        if a != old { keeper.keep(a); account = .signedIn(a) }
        adopt(before: old.user, signsIn: false)
    }

    /// Takes over the account's look, and its language when that was changed elsewhere (at sign-in: unless one was chosen on this phone).
    private func adopt(before: User?, signsIn: Bool) {
        guard let u = saved?.user else { return }
        isAdopting = true; defer { isAdopting = false; save() }
        if let l = u.look {
            let t = Theme(rawValue: l.theme) ?? .system
            if theme != t { theme = t }; if textSize != l.textSize { textSize = l.textSize }; if highContrast != l.highContrast { highContrast = l.highContrast }
        }
        if signsIn ? !UserDefaults.standard.bool(forKey: "language-chosen") : (before != nil && u.locale != before?.locale), let l = u.locale.flatMap(AppLanguage.init), l != language { language = l }
    }

    /// Somebody with nothing set up yet sees the start guide near the top, unless they arranged the page themselves.
    var home: HomeLayout { let h = saved?.user.homeShown ?? HomeLayout(); return saved?.user.home == nil && guide?.isNew == true ? h.forNewStudent : h }
    /// nil: not known yet, or nobody is signed in.
    var guide: StartGuide? {
        guard saved != nil, let f = planner.found, let plans = planner.cards, let rooms = classes.all.value else { return nil }
        return StartGuide(courses: f.courses, hasPractised: f.hasPractised, plans: plans.count, classes: rooms.count)
    }
    /// nil: the usual order again. An order never touched stays "none of my own", so it goes on following the usual one.
    func arrange(_ new: HomeLayout?) {
        guard let u = saved?.user else { return }
        change(.home, to: new.map { u.home == nil && $0.isSame(as: u.homeUsual) ? .nothing : .home($0) } ?? .nothing)
    }

    private func lookChanged() {
        guard !isAdopting else { return }
        save()
        guard let u = saved?.user else { return }
        var l = u.look ?? User.Look()
        (l.theme, l.textSize, l.highContrast) = (theme.rawValue, textSize, highContrast)
        change(.look, to: .look(l))
    }

    func isLocked(_ t: Theme) -> Bool { saved?.user.lockedThemes?.contains(t.rawValue) == true }

    /// For what is not kept with the account's other settings: devices, AI, password, leaving.
    func call<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { try await work(keeper.api, pass()) }
    var api: API { keeper.api }

    // MARK: Between the shop and the rest

    /// "Get it" on something closed: its page in the shop, or the shop itself when it is not sold on its own.
    func getIt(_ target: String?, or title: String? = nil) {
        showsYou = false
        Task {
            if shop.list == nil { await shop.load() }
            shop.opens = target.flatMap { shop.selling($0) } ?? title.flatMap { shop.selling("", or: $0) }; tab = .shop
        }
    }
    /// The page of what an order was for.
    func getIt(product id: String) { showsYou = false; Task { if let p = await shop.product(id) { shop.opens = p; tab = .shop } } }
    /// Opens what was paid for.
    func openBought(_ id: String) { Task { if let p = await shop.product(id) { if p.kind != .theme { showsYou = false }; open(p) } } }
    /// The shop is read again only after the server knows the choice.
    func changeCurrency(_ c: String) { change(.currency, to: .text(c)); Task { await sending?.value; await shop.load() } }
    /// My learning stands on Today; the other doors lead there.
    func openLearning() { showsYou = false; tab = .today; opensLearning = true }
    func openCart() { showsYou = false; shop.opensCart = true; tab = .shop }
    func go(to b: Book) { courses.isChosen = false; shelf.opens = b; tab = .books }
    /// Where a thing that is theirs opens.
    func open(_ p: Product) {
        switch p.kind {
        case .ebook, .ebook_folder:
            Task {
                if hasOwnBooks, !shelf.books.contains(where: { $0.id == p.target }) { await loadShelf() }
                if let b = shelf.books.first(where: { $0.id == p.target }) { go(to: b) } else { courses.isChosen = false; tab = .books }
            }
        case .batch: courses.isChosen = true; courses.opensBatch = p.id; tab = .books
        case .course:
            guard let id = p.course else { courses.isChosen = true; tab = .books; return }
            Task { if courses.course(id) == nil { await courses.load() }; courses.isChosen = true; courses.opens = courses.course(id); tab = .books }
        case .question_set, .practice_set: tab = .exams
        case .theme: showsYou = true
        }
    }

    func deleteAccount(password: String?, code: String?) async throws {
        if !isDemo { try await call { try await $0.deleteAccount(password: password, code: code, token: $1) } }
        await signOut()
    }

    /// A new account by email: made, then signed in, then the code is asked for.
    func register(name: String, email: String, password: String) async throws {
        try await keeper.api.register(name: name, email: email, password: password)
        try await signIn(email: email, password: password)
    }

    func signInWithGoogle(name: String? = nil, picture: URL?, credential: String) async throws -> API.NewAccount? {
        switch try await keeper.api.signIn(google: credential, newName: name) {
        case .newAccount(let n): return n
        case .signedIn(let s): try await enter(s, picture: picture); return nil
        }
    }

    func signIn(email: String, password: String) async throws {
        try await enter(keeper.api.signIn(email: email, password: password), picture: nil)
    }

    private func enter(_ s: API.SignedIn, picture: URL?) async throws {
        let new = try await keeper.finish(s, picture: picture)
        LearningModel.shared.clear(); PracticeModel.shared.clear()
        unsent = Unsent(); isWaiting = false; settingsTrouble = nil
        withAnimation(Motion.settle) { account = .signedIn(new); adopt(before: nil, signsIn: true) }
        openDoors(isNew: true)
    }

    func verify(code: String) async throws {
        guard let old = saved, let token = keeper.token() else { return }
        let new = SavedAccount(user: try await keeper.api.verify(code: code, token: token), picture: old.picture)
        keeper.keep(new)
        withAnimation(Motion.settle) { account = .signedIn(new) }
    }

    func resendCode() async throws { if let token = keeper.token() { try await keeper.api.resendCode(token: token) } }

    // MARK: The questions after a first sign-in

    var demoStep: Int { UserDefaults.standard.string(forKey: "screen").flatMap { Int($0.suffix(1)) } ?? 1 }

    /// Signed out meanwhile: the screen is gone, so the work just stops.
    private func pass() throws -> String { if let t = keeper.token() { t } else { throw CancellationError() } }

    func enrollment() async throws -> Enrollment {
        var e = isDemo ? Enrollment() : try await keeper.api.enrollment(token: pass()) ?? Enrollment()
        if isDemo { e.type = demoStep == 1 ? .college : .admission }
        if e.country == nil { e.country = Country.guess() }
        return e
    }
    func save(_ e: Enrollment) async throws -> Enrollment {
        if isDemo { return e }
        let s = try await keeper.api.save(e, token: pass()); LearningModel.shared.took(s); return s
    }
    func institutions(_ words: String, country: String?) async throws -> [Institution] { isDemo ? [] : try await keeper.api.institutions(words, country: country, token: pass()) }
    func addInstitution(name: String, city: String, country: String) async throws -> Institution {
        isDemo ? Institution(id: "demo", name: name, city: city, countryCode: country) : try await keeper.api.addInstitution(name: name, city: city, country: country, token: pass())
    }
    func finishSetup(goal: Int?) async throws {
        guard var new = saved else { return }
        if isDemo { new.user.onboardingCompleted = true } else { new.user = try await keeper.api.finishSetup(goal: goal, token: pass()); keeper.keep(new) }
        withAnimation(Motion.settle) { account = .signedIn(new) }
    }

    func lookAround() { withAnimation(Motion.settle) { account = .guest }; openDoors(isNew: true) }

    private(set) var isLeaving = false
    /// What was studied and read here goes to the account first: four seconds at most, then the phone lets go of it.
    private func sendWhatWaits() async {
        let books = (shelf.shown?.ebooks ?? []).filter { places[$0]?.needsSending == true }
        study.putDown()
        guard !isDemo, saved != nil, !study.waiting.isEmpty || !books.isEmpty || pocket.waiting > 0 else { return }
        isLeaving = true; defer { isLeaving = false }
        var isDone = false
        Task { for b in books { sendPlace(b, after: .zero) }; if pocket.waiting > 0, let token = keeper.token() { try? await Pocket.shared.refresh(keeper.api, token: token) }; if !study.waiting.isEmpty { await day.load() }; for b in books { await placing[b.id]?.value }; isDone = true }
        for _ in 0..<40 where !isDone { try? await Task.sleep(for: .milliseconds(100)) }
    }
    /// `isAsked`: the student did it. When the server ended the sign-in, what still waits stays for the next one of the same account.
    func signOut(isAsked: Bool = true) async {
        guard !isLeaving else { return }
        await sendWhatWaits()
        if !isDemo { if isAsked || pocket.waiting == 0 { Pocket.shared.close() } else { Pocket.shared.open(for: nil) } }
        showsYou = false; recent = nil
        withAnimation(Motion.settle) { account = .signedOut }
        LearningModel.shared.clear(); PracticeModel.shared.clear()
        unsent = Unsent(); isWaiting = false; settingsTrouble = nil
        tab = .today; shelf.clear(); courses.forgetPages(); openDoors(isNew: true); places = ReadingPlaces(); placing.values.forEach { $0.cancel() }; placing = [:]; scores = QuizScores()
        UserDefaults.standard.removeObject(forKey: TellPage.draft); UserDefaults.standard.removeObject(forKey: AskDesk.draft); UserDefaults.standard.removeObject(forKey: WorksheetDesk.store); LectureRecorder.shared.stop(); SoundPlayer.current?.close(); SoundFiles.forgetAll()
        if !isDemo { UserDefaults.standard.removeObject(forKey: "quiz-scores"); await keeper.signOut() }
    }
}
