import SpectreloCore
import SwiftUI

@main
struct SpectreloApp: App {
    @UIApplicationDelegateAdaptor(Turning.self) private var turning
    @State private var model = AppModel()
    init() {
        _ = Pace.shared
        TypeStyle.dressBars()
        Knocks.shared.begin()
    }

    var body: some Scene {
        WindowGroup {
            RootView().modifier(TextSteps(steps: ["large": 1, "larger": 2][model.textSize] ?? 0)).environment(model)
                .environment(\.locale, model.language.locale)
                .environment(\.layoutDirection, model.language.isRightToLeft ? .rightToLeft : .leftToRight)
                .environment(\.calendar, .gregorianHere)
                .preferredColorScheme(model.theme.scheme)
        }
    }
}

/// The account's text size, on top of the phone's own.
private struct TextSteps: ViewModifier {
    let steps: Int
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View {
        let all = DynamicTypeSize.allCases, i = all.firstIndex(of: size)!
        content.environment(\.dynamicTypeSize, all[min(i + steps, max(i, all.count - 1))])
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            switch model.account {
            case .signedOut: SignInView().transition(.opacity)
            case .signedIn(let a) where !a.user.emailVerified: VerifyView(email: a.user.email).transition(.opacity)
            case .signedIn(let a) where a.user.suspension != nil: PausedAccountView(until: a.user.suspension?.until).transition(.opacity)
            case .signedIn(let a) where a.user.onboardingCompleted == false: SetupView().transition(.opacity)
            default: MainTabs().transition(.opacity)
            }
        }
        .tint(.brand)
        .task(id: phase) { if phase == .active { await model.refresh() } }
        .task(id: phase) { if phase == .active { await model.day.load() } } // also when the account's own answer fails
        .task { await model.watchNetwork() }
        .onAppear { model.study.follow() }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @State private var showsClock = false
    @Namespace private var space

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) { TodayView(openClock: { showsClock = true }) }
            Tab("Learn", systemImage: "book", value: AppTab.books) { BooksView() }
            Tab("Exams", systemImage: "checklist", value: AppTab.exams) { ExamsView() }
            Tab("Shop", systemImage: "bag", value: AppTab.shop) { ShopView() }
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) { SearchView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(ClockStrip(isOn: model.study.clock != nil, space: space, open: { showsClock = true }))
        .fullScreenCover(isPresented: $showsClock) { ClockView().navigationTransition(.zoom(sourceID: "clock", in: space)) }
        .onChange(of: model.opensClock) { _, yes in if yes { model.opensClock = false; showsClock = true } }
        // From the island, the Lock Screen or a notification: the timer itself opens.
        .onOpenURL { if $0.host() == "focus" { Knocks.shared.timer += 1 } }
        .onChange(of: Knocks.shared.timer, initial: true) { _, n in if n > 0, model.study.clock != nil { model.showsYou = false; showsClock = true } }
        .onChange(of: Knocks.shared.today, initial: true) { _, n in if n > 0 { model.showsYou = false; showsClock = false; model.tab = .today } }
        .sheet(isPresented: $model.showsYou) { YouView() }
        .sensoryFeedback(.success, trigger: model.study.finished)
        .onAppear { if let s = UserDefaults.standard.string(forKey: "screen"), s == "you" || SettingsPage(rawValue: s) != nil { model.showsYou = true } }
        // Before any page asks: which account and language the pages speak for. A page that forgot to say it would wait for ever.
        .onChange(of: LearningModel.key(model), initial: true) { LearningModel.shared.follow(model); PracticeModel.shared.follow(model) }
        .task(id: model.saved?.user.id) { await model.loadShelf() }
        .task(id: model.saved?.user.id) { await model.courses.load() }
        .onAppear { Pace.shared.arrived() }
        #if DEBUG
        .overlay(alignment: .trailing) { PaceButton() }
        #endif
    }
}

/// The strip above the tab bar: there only while the study timer runs.
private struct ClockStrip: ViewModifier {
    let isOn: Bool, space: Namespace.ID, open: () -> Void
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isOn) { RunningStrip(open: open).matchedTransitionSource(id: "clock", in: space) }
        } else if isOn {
            content.safeAreaInset(edge: .bottom) { RunningStrip(open: open).matchedTransitionSource(id: "clock", in: space).frame(height: Size.button).glassEffect(.regular.interactive()).padding(.horizontal, Space.l).padding(.bottom, 58) }
        } else { content }
    }
}

extension Calendar {
    /// The site and the exams count in Gregorian dates, whatever the phone's region prefers.
    static var gregorianHere: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
}

/// Which way the screen may lie. Always as the phone is held, but for a film over the whole screen: that lies on its side.
final class Turning: NSObject, UIApplicationDelegate {
    static var isFilm = false
    func application(_ a: UIApplication, supportedInterfaceOrientationsFor w: UIWindow?) -> UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : Self.isFilm ? .landscape : .allButUpsideDown
    }
    /// On a phone only; an iPad's window keeps its shape.
    static func film(_ on: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .phone, isFilm != on else { return }
        isFilm = on
        for case let s as UIWindowScene in UIApplication.shared.connectedScenes {
            for w in s.windows { var c = w.rootViewController; while let n = c { n.setNeedsUpdateOfSupportedInterfaceOrientations(); c = n.presentedViewController } }
            s.requestGeometryUpdate(.iOS(interfaceOrientations: on ? .landscape : .portrait))
        }
    }
}
