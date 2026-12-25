import UIKit

/// What the web app wants the system menus to show (web/src/native/iosChrome.ts).
struct ChromeConfig: Decodable, Equatable {
    struct Place: Decodable, Equatable { let path: String; let title: String; let symbol: String }
    struct Group: Decodable, Equatable { let key: String; let title: String?; let items: [Place] }
    struct Item: Decodable, Equatable { let id: String; let title: String; let symbol: String; let destructive: Bool? }
    struct Labels: Decodable, Equatable { let account: String; let search: String; let focus: String; let back: String }
    let bar: [Place]
    let groups: [Group]
    let menu: [Item]
    let labels: Labels
    let name: String
    let rtl: Bool
    let dark: Bool
    let tint: String
    /// The open place: first the most exact one (side menu), then the one in the bar.
    let open: [String]
    let badges: [String: Int]
    let back: Bool
    let focusRunning: Bool
    /// The buttons at the end of the bar; without them the student app's Focus and search.
    let right: [Item]?

    func sameMenus(as other: ChromeConfig) -> Bool {
        bar == other.bar && groups == other.groups && rtl == other.rtl
    }
}

/// Apple's own tab bar (iPhone, iPhone Duo) and side menu (iPad), so the glass, the shrinking on scroll, VoiceOver and
/// right-to-left are the system's. Every tab shows the same web view.
final class ShellController: UITabBarController, UITabBarControllerDelegate {
    let web = WebController()
    private var config: ChromeConfig?
    /// The menus as last built, kept while a full-screen page hides them.
    private var built: ChromeConfig?
    /// The iPad's side menu as the person left it.
    private var sideMenu: Bool?
    private var shown = false
    private var modal = false
    private var pageColour: NSKeyValueObservation?
    /// The start screen, kept until the first page is drawn: no white flash.
    private var cover: UIView?

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        mode = .tabSidebar
        web.chrome.shell = self
        // The Duo opened or closed, or an iPad window changed width.
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (shell: ShellController, _) in shell.config.map(shell.select) }
        if #available(iOS 26.0, *) { tabBarMinimizeBehavior = .onScrollDown }
        tabs = [UITab(title: "", image: nil, identifier: "start") { [unowned self] _ in self.host() }]
        setTabBarHidden(true, animated: false)
        sidebar.isHidden = true
        if let start = UIStoryboard(name: "LaunchScreen", bundle: nil).instantiateInitialViewController()?.view {
            start.frame = view.bounds
            start.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(start)
            cover = start
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.uncover() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let cover { view.bringSubviewToFront(cover) }
    }

    func uncover() {
        guard let start = cover else { return }
        cover = nil
        UIView.animate(withDuration: 0.2, animations: { start.alpha = 0 }) { _ in start.removeFromSuperview() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        followSystemLook()
        view.window?.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIWindow, _: UITraitCollection) in self?.followSystemLook() }
    }

    /// Everything behind and around the page wears the page's own colour, and the clock stays readable on it.
    fileprivate func watchColour() {
        guard pageColour == nil, let page = web.webView else { return }
        pageColour = page.observe(\.underPageBackgroundColor, options: [.initial, .new]) { [weak self] page, _ in
            MainActor.assumeIsolated {
                guard let self, let colour = page.underPageBackgroundColor else { return }
                self.view.backgroundColor = colour
                self.currentHost?.view.backgroundColor = colour
                self.web.setStatusBarStyle(colour.isDark ? .lightContent : .darkContent)
            }
        }
    }

    override var childForStatusBarStyle: UIViewController? { web }
    override var childForStatusBarHidden: UIViewController? { web }

    /// The menus follow the look chosen in the app; the page itself must keep seeing the phone's own light or dark setting.
    private func followSystemLook() {
        web.view.overrideUserInterfaceStyle = view.window?.traitCollection.userInterfaceStyle ?? .unspecified
    }

    private func host() -> UIViewController {
        let nav = UINavigationController(rootViewController: HostController(shell: self))
        nav.setNavigationBarHidden(!shown, animated: false)
        return nav
    }

    // MARK: From the web app

    func show(_ next: ChromeConfig) {
        let previous = config
        config = next
        if previous == next, shown { return }
        overrideUserInterfaceStyle = next.dark ? .dark : .light
        view.tintColor = UIColor(hex: next.tint)
        if built.map({ !$0.sameMenus(as: next) }) ?? true { build(next) }
        built = next
        for (path, count) in next.badges { tab(forIdentifier: path)?.badgeValue = count > 0 ? (count > 99 ? "99+" : "\(count)") : nil }
        select(next)
        setShown(true)
        currentHost?.refresh(next)
    }

    func hide() {
        config = nil
        setShown(false)
    }

    /// A dialog or sheet of the page is open: nothing of the menus may lie over it or take a tap.
    func setModal(_ open: Bool) {
        guard modal != open else { return }
        modal = open
        apply(animated: true)
    }

    private func setShown(_ value: Bool) {
        guard shown != value else { return }
        shown = value
        currentHost?.view.setNeedsLayout()
        (selectedTab?.viewController as? UINavigationController)?.setNavigationBarHidden(!value, animated: false)
        // Open from the start on a wide iPad window; on a narrower one it would lie over the page.
        if value { sidebar.isHidden = !(sideMenu ?? (view.bounds.width >= 1000)) } else { sideMenu = built.map { _ in !sidebar.isHidden }; sidebar.isHidden = true }
        apply(animated: false)
    }

    private func apply(animated: Bool) {
        setTabBarHidden(!shown || modal, animated: animated)
        guard let bar = currentNavigation?.navigationBar else { return }
        bar.isUserInteractionEnabled = !modal
        UIView.animate(withDuration: animated && !UIAccessibility.isReduceMotionEnabled ? 0.2 : 0) { bar.alpha = self.modal ? 0 : 1 }
    }

    private func build(_ c: ChromeConfig) {
        traitOverrides.layoutDirection = c.rtl ? .rightToLeft : .leftToRight
        let direction: UISemanticContentAttribute = c.rtl ? .forceRightToLeft : .forceLeftToRight
        tabBar.semanticContentAttribute = direction
        func make(_ p: ChromeConfig.Place, side: Bool) -> UITab {
            let tab = UITab(title: p.title, image: UIImage(systemName: p.symbol), identifier: p.path) { [unowned self] _ in self.host() }
            if side { tab.preferredPlacement = .sidebarOnly }
            return tab
        }
        var all = c.bar.map { make($0, side: false) }
        for group in c.groups {
            let items = group.items.map { make($0, side: true) }
            guard let title = group.title else { all += items; continue }
            let section = UITabGroup(title: title, image: nil, identifier: "group.\(group.key)", children: items) { [unowned self] _ in self.host() }
            section.preferredPlacement = .sidebarOnly
            all.append(section)
        }
        setTabs(all, animated: false)
        compactTabIdentifiers = c.bar.map(\.path)
    }

    private func select(_ c: ChromeConfig) {
        let inBar = Set(c.bar.map(\.path)), compact = traitCollection.horizontalSizeClass == .compact
        let open = compact ? c.open.last(where: inBar.contains) : c.open.first
        // Home, the pages behind the account button and, on a phone, those of the iPad's side menu belong to no tab in
        // sight: then none of them wears the colour.
        tabBar.tintColor = open == nil ? .label : UIColor(hex: c.tint)
        let stray = compact && !(selectedTab.map { inBar.contains($0.identifier) } ?? false)
        guard let wanted = open ?? (stray ? c.bar.first?.path : nil), selectedTab?.identifier != wanted,
              let tab = tab(forIdentifier: wanted) else { return }
        selectedTab = tab
    }

    // MARK: From the person

    /// Only called for a real tap, on the open tab too (then the page scrolls to its top or returns to its first page).
    func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        guard !modal, tab.identifier.hasPrefix("/") || tab.identifier.hasPrefix("#") else { return false }
        web.chrome.send("select", ["path": tab.identifier])
        return tab.identifier.hasPrefix("/") // "#…" opens a sheet of the page: the open tab stays
    }

    fileprivate func act(_ id: String) { web.chrome.send("action", ["id": id]) }
    fileprivate var coversPage: Bool { shown }

    private var currentNavigation: UINavigationController? { web.navigationController }
    private var currentHost: HostController? { web.parent as? HostController }

    /// The page moved into another tab: its bar takes the present state.
    fileprivate func adopted(by host: HostController) {
        host.navigationController?.setNavigationBarHidden(!shown, animated: false)
        host.navigationController?.navigationBar.alpha = modal ? 0 : 1
        host.navigationController?.navigationBar.isUserInteractionEnabled = !modal
        if let config { host.refresh(config) }
    }
}

/// One tab's place for the shared web view, with the glass buttons above it.
final class HostController: UIViewController {
    private unowned let shell: ShellController
    private var drawn: ChromeConfig?

    init(shell: ShellController) {
        self.shell = shell
        super.init(nibName: nil, bundle: nil)
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        adopt()
    }

    /// Under the glass menus the page fills the screen. Without them (sign-in, exams, readers, Focus) it begins below the
    /// clock and the camera, so no page has to think of them.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard shell.web.parent === self, let page = shell.web.view else { return }
        let safe = view.safeAreaInsets
        let frame = shell.coversPage ? view.bounds : view.bounds.inset(by: UIEdgeInsets(top: safe.top, left: safe.left, bottom: 0, right: safe.right))
        if page.frame != frame { page.frame = frame }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    private func adopt() {
        let web = shell.web
        guard web.parent !== self, let page = web.view else { return }
        web.willMove(toParent: nil)
        web.removeFromParent()
        addChild(web)
        view.addSubview(page) // moves it straight from the old tab, so the page never goes blank or reloads
        web.didMove(toParent: self)
        setContentScrollView(web.webView?.scrollView)
        shell.watchColour()
        view.backgroundColor = shell.view.backgroundColor
        shell.adopted(by: self)
        view.setNeedsLayout()
        shell.setNeedsStatusBarAppearanceUpdate()
    }

    func refresh(_ c: ChromeConfig) {
        guard drawn != c else { return }
        drawn = c
        navigationController?.navigationBar.semanticContentAttribute = c.rtl ? .forceRightToLeft : .forceLeftToRight
        let account = UIBarButtonItem(image: UIImage(systemName: "person.crop.circle"), menu: UIMenu(title: c.name, children: c.menu.map { item in
            UIAction(title: item.title, image: UIImage(systemName: item.symbol), attributes: item.destructive == true ? .destructive : []) { [weak shell] _ in shell?.act(item.id) }
        }))
        account.accessibilityLabel = c.labels.account
        navigationItem.leftBarButtonItems = c.back ? [button("chevron.backward", c.labels.back, "back")] : [account]
        if let right = c.right { navigationItem.rightBarButtonItems = right.reversed().map { button($0.symbol, $0.title, $0.id) }; return }
        let focus = button("timer", c.labels.focus, "focus")
        if c.focusRunning, #available(iOS 26.0, *) { focus.badge = .indicator() }
        navigationItem.rightBarButtonItems = [focus, button("magnifyingglass", c.labels.search, "search")]
    }

    private func button(_ symbol: String, _ label: String, _ id: String) -> UIBarButtonItem {
        let item = UIBarButtonItem(primaryAction: UIAction(image: UIImage(systemName: symbol)) { [weak shell] _ in shell?.act(id) })
        item.accessibilityLabel = label
        return item
    }
}

extension UIColor {
    var isDark: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: nil)
        return 0.299 * r + 0.587 * g + 0.114 * b < 0.5
    }

    /// "#3447c9"; anything else is a colour of the system's that shows on light and dark.
    convenience init(hex: String) {
        guard hex.count == 7, let n = UInt32(hex.dropFirst(), radix: 16) else { self.init(cgColor: UIColor.systemIndigo.cgColor); return }
        self.init(red: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }
}
