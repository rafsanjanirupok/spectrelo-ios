import SpectreloCore
import SwiftUI

struct ShopView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var space
    @State private var path = NavigationPath()
    @State private var only: Product.Group?
    @State private var level: Product.Level?
    @State private var settled: Order?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    if let list = model.shop.list {
                        if list.products.isEmpty { Text("Nothing is on offer yet.").type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 240) } else { shelves(list) }
                    } else if let t = model.shop.trouble { TroubleCard(trouble: t) { Task { await model.shop.load() } } } else { ProgressView().frame(maxWidth: .infinity, minHeight: 240) }
                }
                .page()
            }
            .refreshable { await model.shop.load() }
            .tabPage("Shop", line: Text("Courses, books and practice"), count: model.shop.isSignedIn ? 2 : 1) {
                ToolbarItem(placement: .topBarTrailing) { if model.shop.isSignedIn { NavigationLink(value: SidePage.cart) { CartSign() }.accessibilityIdentifier("cart") } }
                ToolbarItem(placement: .topBarTrailing) { NavigationLink(value: SidePage.items) { Image(systemName: "archivebox") }.accessibilityLabel(Text("My items")).accessibilityIdentifier("items") }
            }
            .navigationDestination(for: SidePage.self) { switch $0 { case .cart: CartPage(); case .orders: OrdersPage(); default: ItemsView() } }
            .navigationDestination(for: Product.self) { ItemView(given: $0).navigationTransition(.zoom(sourceID: $0.id, in: space)) }
        }
        .task(id: model.saved?.user.id) { await model.shop.load(); await model.shop.loadCart(); settled = await model.shop.settleOpen(); await openForPictures() }
        // A payment that was open when the app was closed, and has ended since.
        .sheet(item: $settled) { o in SettledSheet(order: o) }
        .onChange(of: model.shop.opensCart, initial: true) { _, yes in if yes { model.shop.opensCart = false; path = NavigationPath([SidePage.cart]) } }
        // The price of a discount that ends goes back by itself, and the shop is read again.
        .task(id: model.shop.nextEnd) { if let t = model.shop.nextEnd { try? await Task.sleep(for: .seconds(max(1, t.timeIntervalSinceNow + 1))); if !Task.isCancelled { await model.shop.load() } } }
        .onChange(of: model.shop.opensShelf, initial: true) { _, g in if let g { model.shop.opensShelf = nil; path = NavigationPath(); only = g; level = nil } }
        .onChange(of: model.shop.opens, initial: true) { _, p in if let p { model.shop.opens = nil; path = NavigationPath([p]) } }
    }

    private func openForPictures() async {
        guard model.isDemo, path.isEmpty, let all = model.shop.list?.products else { return }
        let screen = UserDefaults.standard.string(forKey: "screen") ?? ""
        if screen == "cart" { _ = try? await model.shop.put(["i-law", "i-set", "i-lines"]); path.append(SidePage.cart); return }
        if screen == "orders" || screen == "receipt" { path.append(SidePage.orders); return }
        let wanted = ["item": "i-batch", "item-book": "i-law", "item-course": "i-course", "item-next": "i-next", "checkout": "i-law"][screen]
        if let p = all.first(where: { $0.id == wanted }) { path.append(p) }
    }

    @ViewBuilder private func shelves(_ list: ShopList) -> some View {
        let now = list.shelves(only: only, level: only == .themes ? nil : level)
        if list.groups.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: Space.s) {
                    Chip(name: "All", isOn: only == nil) { only = nil }.accessibilityIdentifier("group-all")
                    ForEach(list.groups, id: \.self) { g in Chip(name: g.name, isOn: only == g) { only = g }.accessibilityIdentifier("group-\(g.rawValue)") }
                }
            }
            .scrollIndicators(.hidden).scrollClipDisabled()
        }
        if !list.levels.isEmpty, only != .themes {
            Picker(selection: $level.animation(Motion.quick)) { Text("All").tag(Product.Level?.none); ForEach(list.levels, id: \.self) { Text($0.name).tag(Optional($0)) } } label: { Text("Level") }.pickerStyle(.segmented)
        }
        if only == nil, level == nil, !list.forYou.isEmpty {
            SectionTitle(title: list.why == .popular ? "Chosen by the most students" : list.why == .level && list.level == .hsc ? "For HSC students" : list.why == .level && list.level == .admission ? "For admission students" : "For you")
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.m) { ForEach(list.forYou) { p in ProductCard(product: p, isTall: true, space: nil).frame(width: 150) } }.scrollTargetLayout()
            }
            .scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).scrollClipDisabled()
        }
        ForEach(now.groups, id: \.group) { g in
            SectionTitle(title: g.group.name)
            if g.group == .courses, g.products.count < 3 { ForEach(g.products) { WideCard(product: $0, space: space).accessibilityIdentifier("item-\($0.id)") } } else { grid(g.products, isTall: g.group == .books || g.group == .animated) }
        }
        if !now.had.isEmpty { SectionTitle(title: "What you have"); grid(now.had, isTall: true) }
        if now.groups.isEmpty, now.had.isEmpty { Text("Nothing here yet. Try another choice above.").type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 160) }
    }
    private func grid(_ products: [Product], isTall: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Space.m, alignment: .top)], spacing: Space.l) {
            ForEach(products) { ProductCard(product: $0, isTall: isTall, space: space).accessibilityIdentifier("item-\($0.id)") }
        }
    }
}

extension Product.Group {
    var name: LocalizedStringResource { switch self { case .courses: "Courses and batches"; case .books: "Books"; case .animated: "Animated books"; case .practice: "Practice"; case .themes: "Themes" } }
}
extension Product.Level { var name: LocalizedStringResource { switch self { case .hsc: "HSC"; case .admission: "Admission" } } }
extension Product {
    var kindName: LocalizedStringResource { isAnimated && kind == .ebook ? "Animated book" : kind.name }
    var colour: Subject { Subject(written: title) }
}
extension Product.Kind {
    var name: LocalizedStringResource {
        switch self { case .ebook: "Ebook"; case .ebook_folder: "Ebook bundle"; case .course: "Course"; case .batch: "Batch"; case .question_set: "Question set"; case .practice_set: "Practice set"; case .theme: "Theme" }
    }
}

struct Chip: View {
    let name: LocalizedStringResource, isOn: Bool, choose: () -> Void
    var body: some View {
        Button { withAnimation(Motion.quick) { choose() } } label: {
            Text(name).type(.body).foregroundStyle(isOn ? Color.onBrand : Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(isOn ? Color.brand : Color.card, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The thing's own picture, over the one we draw until it is here. A wide picture in a book's place stands whole.
struct ProductCover: View {
    let product: Product, isTall: Bool, width: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var picture: UIImage?
    private var height: CGFloat { isTall ? width * 1.42 : width * 9 / 16 }
    var body: some View {
        let shown = picture ?? model.shop.ready(product), radius = max(8, isTall ? width * 0.1 : 16)
        drawn.frame(width: width, height: height)
            .overlay {
                if let shown {
                    if isTall, shown.size.width > shown.size.height {
                        Image(uiImage: shown).resizable().scaledToFill().frame(width: width, height: height).blur(radius: 18).overlay { Image(uiImage: shown).resizable().scaledToFit() }.transition(.opacity)
                    } else { Image(uiImage: shown).resizable().scaledToFill().frame(width: width, height: height).transition(.opacity) }
                }
            }
            .clipShape(.rect(cornerRadius: radius))
            .overlay(alignment: .bottomLeading) { if product.isAnimated, width >= 90 { Image(systemName: "play.rectangle.fill").font(.footnote.weight(.semibold)).foregroundStyle(.white).frame(width: 28, height: 28).background(Color.night.opacity(0.86), in: .circle).padding(Space.s).dynamicTypeSize(...DynamicTypeSize.large) } }
            .accessibilityHidden(true)
            .task(id: product.cover) { if product.cover != nil, shown == nil { let p = await model.shop.cover(product); withAnimation(.easeOut(duration: 0.2)) { picture = p } } }
    }
    @ViewBuilder private var drawn: some View {
        if product.kind == .theme, let t = product.target.flatMap(Theme.init) {
            let p = (t.scheme ?? scheme) == .dark ? t.looks.1 : t.looks.0
            HStack(spacing: 0) { ForEach([p.paper, p.card, p.field, p.brand], id: \.self) { Color(uiColor: UIColor(hex: $0)) } }
        } else if isTall { Cover(title: TypeStyle.own(product.title), subject: product.colour, motif: product.colour.motif, width: width) } else {
            // The light through the prism, as on Today: art only, for the title stands right under it.
            PrismView(bands: Day.bands([product.colour, .maths, .ict].enumerated().map { Session(id: "\($0.offset)", subject: $0.element, minutes: 30 - $0.offset * 10, isDone: true) }), geometry: PrismGeometry(size: .zero, x: 0.38, y: 0.5, reach: 0.3, top: 0.06, bottom: 0.94)).background(Color.field)
        }
    }
}

/// The price of this moment, or why there is none.
struct PriceLine: View {
    let product: Product
    var style: TypeStyle = .headline
    @Environment(\.locale) private var locale
    var body: some View {
        Group {
            if product.hasAll { Text("Open").type(style).foregroundStyle(Color.brand) }
            else if product.isInside { Text("In the book you have").type(.detail).foregroundStyle(Color.muted) }
            else if product.isFull { Text("Full").type(style).foregroundStyle(Color.muted) }
            else {
                ViewThatFits(in: .horizontal) { HStack(alignment: .firstTextBaseline, spacing: Space.xs) { price }; VStack(alignment: .leading, spacing: 0) { price } }
            }
        }
    }
    @ViewBuilder private var price: some View {
        if product.isMonthlyOnly, let m = product.perMonth { Text("\(m.text(locale)) a month").type(style, digits: true).foregroundStyle(Color.ink) } else {
            Text(verbatim: product.price().text(locale)).type(style, digits: true).foregroundStyle(Color.ink)
            if product.discount() != nil { Text(verbatim: product.normalPrice.text(locale)).strikethrough().type(.detail, digits: true).foregroundStyle(Color.muted).accessibilityLabel(Text("before \(product.normalPrice.text(locale))")) }
        }
    }
}

/// "−40%" on a cover's corner, read aloud in words.
private struct OffMark: View {
    let product: Product
    @Environment(\.locale) private var locale
    var body: some View {
        if let o = product.discount(), !product.hasAll, !product.isInside, !product.isFull {
            Group { if let n = o.percent { Text(verbatim: "−" + (Double(n) / 100).formatted(.percent.locale(locale))) } else { Text(verbatim: "−" + Money(o.off, product.normalPrice.currency).text(locale)) } }
                .type(.caption, digits: true).foregroundStyle(Color.paper).padding(.horizontal, Space.s).frame(minHeight: 28).background(Color.right, in: .capsule).padding(Space.s).dynamicTypeSize(...DynamicTypeSize.xLarge)
                .environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
        }
    }
}

/// The one small line under the price: what matters most for this student.
private struct ProductNote: View {
    let product: Product
    var tellsWho = true
    var body: some View {
        Group {
            if product.hasAll { Label { product.isOwned || product.part?.of == 1 ? Text("Yours") : Text("You have all of these") } icon: { Image(systemName: "checkmark") }.labelStyle(.titleAndIcon).foregroundStyle(Color.right) }
            else if let m = product.part { Text("You have \(m.n) of \(m.of)").foregroundStyle(Color.brand) }
            else if !product.isInside, !product.isFull, let ends = product.discount()?.ends { TimeLeft(ends: ends).foregroundStyle(Color.right) }
            else if !product.isInside, !product.isFull, !product.lengths.isEmpty { Text("Longer plans cost less").foregroundStyle(Color.right) }
            else if tellsWho, product.teacher != nil || product.lessons != nil { WhoAndHow(product: product).foregroundStyle(Color.muted).lineLimit(1) }
            else if let n = product.holders { Text("\(n)+ students").foregroundStyle(Color.muted) }
        }
        .type(.detail, digits: true)
    }
}
private struct WhoAndHow: View {
    let product: Product
    var body: some View {
        if let t = product.teacher, let n = product.lessons { Text("\(Text(verbatim: t)) · \(Text("\(n) lessons"))") } else if let t = product.teacher { Text(verbatim: t) } else if let n = product.lessons { Text("\(n) lessons") }
    }
}
/// "6 days left", and nothing more.
private struct TimeLeft: View {
    let ends: Date
    var body: some View {
        let m = max(1, Int(ends.timeIntervalSinceNow / 60))
        if m >= 1440 { Text("\(m / 1440) days left") } else if m >= 60 { Text("\(m / 60) hours left") } else { Text("\(m) minutes left") }
    }
}

private struct ProductCard: View {
    let product: Product, isTall: Bool, space: Namespace.ID?
    var body: some View {
        NavigationLink(value: product) {
            VStack(alignment: .leading, spacing: Space.xs) {
                GeometryReader { box in ProductCover(product: product, isTall: isTall, width: box.size.width) }.aspectRatio(isTall ? 1 / 1.42 : 16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) { OffMark(product: product) }
                    .modifier(Grows(id: product.id, space: space))
                Text(verbatim: product.title).type(.headline).foregroundStyle(Color.ink).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading).padding(.top, Space.xs)
                PriceLine(product: product)
                ProductNote(product: product)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .combine)
    }
}
/// The same thing can stand in two rows; only one of them may be what its page grows out of.
private struct Grows: ViewModifier {
    let id: String, space: Namespace.ID?
    func body(content: Content) -> some View { if let space { content.matchedTransitionSource(id: id, in: space) { $0.clipShape(.rect(cornerRadius: 16)) } } else { content } }
}

/// One or two courses would stand lost in a grid: a wide card each.
private struct WideCard: View {
    let product: Product, space: Namespace.ID
    var body: some View {
        NavigationLink(value: product) {
            VStack(alignment: .leading, spacing: 0) {
                GeometryReader { box in ProductCover(product: product, isTall: false, width: box.size.width) }.aspectRatio(16 / 9, contentMode: .fit).overlay(alignment: .topTrailing) { OffMark(product: product) }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(product.kindName).type(.caption).foregroundStyle(Color.brand)
                    Text(verbatim: product.title).type(.heading).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                    WhoAndHow(product: product).type(.detail).foregroundStyle(Color.muted)
                    if let a = product.about { Text(verbatim: a).type(.detail).foregroundStyle(Color.muted).lineLimit(2).multilineTextAlignment(.leading) }
                    PriceLine(product: product, style: .heading).padding(.top, Space.xs)
                    ProductNote(product: product, tellsWho: false)
                }
                .padding(Space.l).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.card).clipShape(.rect(cornerRadius: Size.panel))
        }
        .buttonStyle(PressStyle()).matchedTransitionSource(id: product.id, in: space) { $0.clipShape(.rect(cornerRadius: Size.panel)) }.accessibilityElement(children: .combine)
    }
}

// MARK: One thing's page

struct ItemView: View {
    let given: Product
    @State private var full: Product?
    @State private var trouble: SignInTrouble?
    @State private var buying: Buying?
    @State private var isBusy = false
    @State private var say = Say()
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    private var p: Product { full ?? given }
    private var isWide: Bool { !p.isBook }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                GeometryReader { box in ProductCover(product: p, isTall: !isWide, width: box.size.width) }.aspectRatio(isWide ? 16 / 9 : 1 / 1.42, contentMode: .fit).frame(maxWidth: isWide ? .infinity : 190)
                    .frame(maxWidth: .infinity).padding(.bottom, Space.s)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(p.kindName).type(.caption).foregroundStyle(Color.brand)
                    Text(verbatim: p.title).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    if let t = p.details?.teacher ?? p.teacher { (p.kind == .batch ? Text("Mentor: \(Text(verbatim: t))") : Text("With \(Text(verbatim: t))")).type(.detail).foregroundStyle(Color.muted) }
                    if let b = p.details?.book, b.author != nil || b.subject != nil { Text(verbatim: [b.author, b.subject].compactMap { $0 }.joined(separator: " · ")).type(.detail).foregroundStyle(Color.muted) }
                    if let n = p.holders { Text("\(n)+ students have this").type(.detail, digits: true).foregroundStyle(Color.muted) }
                }
                standing
                if let a = p.about ?? p.details?.book?.description { Text(verbatim: a).type(.body).foregroundStyle(Color.ink) }
                if let d = p.details { ItemDetails(product: p, details: d) } else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            }
            .page()
        }
        .softEdges().background(Color.paper).navigationTitle(Text(verbatim: p.title)).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
        .modifier(Paced(page: "Item")).toolbarVisibility(.hidden, for: .tabBar)
        .foot { bar }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ShareLink(item: URL(string: "https://spectrelo.com/shop/")!.appending(path: p.id), subject: Text(verbatim: p.title)).accessibilityIdentifier("share-item") } }
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $buying, onDismiss: { Task { await load() } }) { CheckoutSheet($0) }.says(say)
        .onAppear { if model.isDemo, !wasShown, UserDefaults.standard.string(forKey: "screen") == "checkout" { wasShown = true; buy() } }
    }
    @State private var wasShown = false
    private func buy(_ plan: Product.Plan? = nil, months: Int? = nil) { buying = Buying(product: p, plan: plan, months: months) }
    private func act(_ work: @escaping () async throws -> Void) { guard !isBusy else { return }; isBusy = true; Task { do { try await work() } catch { if let t = PayTrouble(error, locale) { say(t.words) } }; isBusy = false } }
    private func load() async { do { let new = try await model.shop.details(of: given); withAnimation(Motion.quick) { full = new; trouble = nil } } catch { if !(error is CancellationError) { trouble = SignInTrouble(error, google: false) } } }

    /// What it means for this student: theirs, a discount that runs, two ways to pay, or how long to take it for.
    @ViewBuilder private var standing: some View {
        if p.isOwned {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label { if let g = p.givenBy?.title { Text("Included in your \(Text(verbatim: g))") } else if let u = p.ownedUntil { Text("Yours until \(Text(u, format: .dateTime.day().month(.wide).year()))") } else { Text("Yours") } } icon: { Image(systemName: "checkmark") }.type(.headline).foregroundStyle(Color.right)
                if let m = p.month { MonthLine(month: m); goOn(m) }
            }
            .card()
        } else {
            if p.opensAsAdmin { Text("You can open this as an admin.").type(.body).foregroundStyle(Color.ink).card() }
            if let m = p.month { VStack(alignment: .leading, spacing: Space.s) { MonthLine(month: m); goOn(m) }.card() }
            if let o = p.discount() { OfferBox(offer: o, currency: p.normalPrice.currency) }
            if p.paysBothWays, p.month == nil, let m = p.perMonth {
                way(.month, "Month by month", "\(m.text(locale)) a month", "One payment opens everything for a month. Nothing is taken by itself.")
                way(.whole, "Once, for the whole batch", TypeStyle.own(p.price().text(locale)), "One payment opens everything until the end. Nothing more to pay.")
            }
            if !p.lengths.isEmpty {
                SectionTitle(title: "Choose how long")
                VStack(spacing: 0) {
                    ForEach(p.lengths, id: \.self) { l in
                        Button { buy(.month, months: l.months) } label: { HStack {
                            Text("\(l.months) months").type(.headline, digits: true).foregroundStyle(Color.ink)
                            Spacer(minLength: Space.s)
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(verbatim: Money(l.price_minor, p.normalPrice.currency).text(locale)).type(.headline, digits: true).foregroundStyle(Color.ink)
                                if l.normal_minor > l.price_minor { Text("Save \(Money(l.normal_minor - l.price_minor, p.normalPrice.currency).text(locale))").type(.detail, digits: true).foregroundStyle(Color.right) }
                            }
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine) }.buttonStyle(PressStyle()).disabled(!p.canPay).accessibilityIdentifier("length-\(l.months)")
                        if l != p.lengths.last { RowLine(inset: Space.l) }
                    }
                }
                .rows()
            }
            if let s = p.singles, let n = p.details?.books.count { Text("You save \(Money(s.minor - p.price().minor, s.currency).text(locale)) against getting the \(n) books one by one.").type(.detail, digits: true).foregroundStyle(Color.right) }
            if let s = p.seats, !s.isFull { if let n = s.left { (s.isFew ? Text("Only \(n) seats left") : Text("\(n) seats left")).type(.detail, digits: true).foregroundStyle(s.isFew ? Color.wrong : Color.muted) } else if let n = s.capacity { Text("\(n) seats").type(.detail, digits: true).foregroundStyle(Color.muted) } }
        }
    }
    /// A member pays for the next month here, also when the batch itself is no longer on offer.
    @ViewBuilder private func goOn(_ m: Product.Month) -> some View { if m.canPay { Button { buy(.month) } label: { Text("Pay for more time") }.buttonStyle(MainButton()).accessibilityIdentifier("pay-month") } }
    private func way(_ plan: Product.Plan, _ name: LocalizedStringResource, _ price: LocalizedStringResource, _ note: LocalizedStringResource) -> some View {
        Button { buy(plan) } label: { VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).type(.caption).foregroundStyle(Color.muted)
            Text(price).type(.heading, digits: true).foregroundStyle(Color.ink)
            Text(note).type(.detail).foregroundStyle(Color.muted).multilineTextAlignment(.leading)
        }
        .card().accessibilityElement(children: .combine) }.buttonStyle(PressStyle()).disabled(!p.canPay).accessibilityIdentifier("way-\(plan.rawValue)")
    }

    private var bar: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                if p.isOwned { Text("Yours").type(.headline).foregroundStyle(Color.right) }
                else if p.isFull { Text("Full").type(.headline).foregroundStyle(Color.ink); Text("Every seat is taken.").type(.caption).foregroundStyle(Color.muted) }
                else if !p.isEnrollingOpen { (p.isPreregistered ? Text("You are pre-registered") : Text("Not open yet")).type(.headline).foregroundStyle(Color.ink); if let d = p.enrollingOpens { Text("Enrolling opens \(Text(d, format: .dateTime.day().month(.wide)))").type(.caption).foregroundStyle(Color.muted) } }
                else if !p.isOnSale { Text("This is no longer on offer.").type(.headline).foregroundStyle(Color.ink) }
                else { PriceLine(product: p, style: .heading) }
            }
            .lineLimit(2).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
            if !p.isOwned, p.fitsCart, model.shop.isSignedIn {
                if model.shop.isInCart(p) { NavigationLink(value: SidePage.cart) { Image(systemName: "cart.fill").cartButton() }.buttonStyle(PressStyle()).accessibilityLabel(Text("In your cart. See the cart")).accessibilityIdentifier("see-cart") }
                else { Button { act { if let no = try await model.shop.put([p.id]).first { say(no.why.words) } else { say("It is in your cart") } } } label: { Image(systemName: "cart.badge.plus").cartButton() }.buttonStyle(PressStyle()).disabled(isBusy).accessibilityLabel(Text("Put into the cart")).accessibilityIdentifier("put-in-cart") }
            }
            if p.isOwned || p.opensAsAdmin { Button { model.open(p) } label: { Text("Open") }.buttonStyle(MainButton()).accessibilityIdentifier("open").frame(maxWidth: 190) }
            else if !p.isFull, p.isEnrollingOpen, p.isOnSale { Button { buy() } label: { p.isRunOut ? Text("Renew") : p.isEnrolled ? Text("Enroll") : Text("Get it") }.buttonStyle(MainButton()).accessibilityIdentifier("get").frame(maxWidth: 160) }
            else if !p.isFull, !p.isEnrollingOpen, !p.isPreregistered, model.shop.isSignedIn {
                Button { act { let new = try await model.shop.ask { try await $0.preregister(p.id, token: $1) }; withAnimation(Motion.settle) { full = new } } } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Pre-register") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("preregister").frame(maxWidth: 190)
            }
        }
        .padding(.leading, Space.l).padding(Space.s).background(Color.card, in: .rect(cornerRadius: Size.panel))
    }
}

/// What the discount is called, how much is off, and the time left; seconds only in the last hour.
private struct OfferBox: View {
    let offer: Product.Offer, currency: String
    @Environment(\.locale) private var locale
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Label { Text(offer.words) } icon: { Image(systemName: "timer") }
                Spacer(minLength: Space.s)
                if let n = offer.percent { Text("\((Double(n) / 100).formatted(.percent.locale(locale))) off") } else { Text("\(Money(offer.off, currency).text(locale)) off") }
            }
            .type(.headline, digits: true).foregroundStyle(Color.right)
            if let ends = offer.ends {
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    let left = max(0, ends.timeIntervalSince(t.date)), units: Set<Duration.UnitsFormatStyle.Unit> = left > 3600 ? [.days, .hours, .minutes] : [.minutes, .seconds]
                    let time = Text(Duration.seconds(left.rounded()), format: .units(allowed: units, width: .wide, maximumUnitCount: 3, fractionalPart: .hide(rounded: .down)))
                    Text("Ends in \(time)").type(.body, digits: true).foregroundStyle(Color.ink)
                }
            }
        }
        .card().accessibilityElement(children: .combine)
    }
}

struct MonthLine: View {
    let month: Product.Month
    var body: some View {
        Group {
            switch month.state {
            case .paid: if let d = month.due { Text("Paid up to \(day(d)).") }
            case .due: if let d = month.due { Text("The time you paid for ends on \(day(d)). Pay to keep going.") }
            case .grace: if let d = month.pauses { Text("Pay by \(day(d)) or your access pauses.") }
            case .paused: if let d = month.released { Text("Your access is paused. Your seat is kept until \(day(d)).") }
            }
        }
        .type(.body).foregroundStyle(Color.ink)
    }
    private func day(_ d: Date) -> Text { Text(d, format: .dateTime.day().month(.wide).year()) }
}

/// In the website's order: what you get, what it includes and does not, for whom, what is inside, and the questions people ask.
private struct ItemDetails: View {
    let product: Product, details: ProductDetails
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale

    var body: some View {
        FlowRow(spacing: Space.s) { ForEach(facts.indices, id: \.self) { i in Label { facts[i].words } icon: { Image(systemName: facts[i].sign).foregroundStyle(Color.brand) }.type(.detail, digits: true).foregroundStyle(Color.ink).padding(.horizontal, Space.m).padding(.vertical, Space.s).background(Color.card, in: .rect(cornerRadius: Size.inner)) } }
        inside
        if !details.notIncluded.isEmpty { lines("What this batch does not have", details.notIncluded, "minus", Color.muted) }
        if !details.learn.isEmpty { lines(product.kind == .batch && details.teacher == nil ? "How you prepare" : "What you will learn", details.learn, "checkmark", Color.right) }
        if let a = details.audience { SectionTitle(title: "Who it is for"); Text(verbatim: a).type(.body).foregroundStyle(Color.ink) }
        if !details.lessons.isEmpty { lessons }
        if let c = details.book?.chapters, !c.isEmpty { SectionTitle(title: "Contents"); rows(c) { Text(verbatim: $0.title) } trail: { Text($0.page, format: .number) } }
        if !details.books.isEmpty { SectionTitle(title: "In this bundle", trailing: Text("\(details.books.count) books")); rows(details.books) { Text(verbatim: $0.title) } trail: { if let n = $0.pages { Text("\(n) pages") } } }
        if !details.samples.isEmpty { samples }
        if !details.week.isEmpty { lines("What a week looks like", details.week, "calendar", Color.brand) }
        if !details.schedule.isEmpty { SectionTitle(title: "Live class schedule"); rows(details.schedule) { Text(verbatim: $0.title) } trail: { if let d = $0.starts { Text(d, format: .dateTime.weekday().day().month().hour().minute()) } } }
        if let b = details.teacherBio, let t = details.teacher {
            SectionTitle(title: product.kind == .batch ? "About the mentor" : "About the tutor")
            VStack(alignment: .leading, spacing: Space.xs) { Text(verbatim: t).type(.headline).foregroundStyle(Color.ink); Text(verbatim: b).type(.body).foregroundStyle(Color.muted) }.card()
        }
        if !details.questions.isEmpty {
            SectionTitle(title: "Questions and answers")
            VStack(spacing: 0) {
                ForEach(details.questions, id: \.self) { q in
                    DisclosureGroup { Text(verbatim: q.a).type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, Space.s) } label: { Text(verbatim: q.q).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading) }
                        .tint(.brand).padding(.horizontal, Space.l).padding(.vertical, Space.m)
                    if q != details.questions.last { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
        let more = ([details.bundle].compactMap { $0 } + details.related).compactMap { c in model.shop.list?.products.first { $0.id == c.id } }.filter { $0.id != product.id }
        if !more.isEmpty {
            SectionTitle(title: "You may also like")
            ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: Space.m) { ForEach(more) { ProductCard(product: $0, isTall: true, space: nil).frame(width: 150) } }.scrollTargetLayout() }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).scrollClipDisabled()
        }
    }

    private struct Fact { let sign: String, words: Text }
    /// What you get, as counts: only what is really there.
    private var facts: [Fact] {
        var f: [Fact] = []
        if let c = details.counts {
            if let n = c.lessons, n > 0 { f.append(Fact(sign: "play.circle", words: Text("\(n) lessons"))) }
            if let s = c.video_seconds, s >= 600 { f.append(Fact(sign: "video", words: Text("\((Double(s) / 3600).formatted(.number.precision(.fractionLength(0...1)).locale(locale))) hours of video"))) } else if let n = c.videos, n > 0 { f.append(Fact(sign: "video", words: Text("\(n) videos"))) }
            if let n = c.files, n > 0 { f.append(Fact(sign: "doc.text", words: Text("\(n) files"))) }
            if let n = c.exams, n > 0 { f.append(Fact(sign: "checklist", words: Text("\(n) exams"))) }
            if let n = c.live, n > 0 { f.append(Fact(sign: "dot.radiowaves.left.and.right", words: Text("\(n) live classes"))) }
            if let q = c.questions_on { f.append(Fact(sign: "questionmark.bubble", words: q ? Text("Ask the tutor questions") : Text("No questions to the tutor"))) }
        }
        if let b = details.book {
            if let n = b.pages, n > 0 { f.append(Fact(sign: "book", words: product.isAnimated ? Text("\(n) slides") : Text("\(n) pages"))) }
            if let n = b.preview_pages, n > 0 { f.append(Fact(sign: "eye", words: Text("First \(n) pages free to read"))) }
            if let n = b.sample_slides, n > 0 { f.append(Fact(sign: "eye", words: Text("First \(n) slides free"))) }
        }
        if product.kind == .batch { if let a = product.starts, let z = product.ends { f.append(Fact(sign: "calendar", words: Text("Runs from \(Text(a, format: .dateTime.day().month(.wide))) to \(Text(z, format: .dateTime.day().month(.wide).year()))"))) } }
        else if let n = product.days { f.append(Fact(sign: "clock", words: Text("Open for \(n) days from the day you get it"))) } else { f.append(Fact(sign: "infinity", words: Text("Yours for life"))) }
        return f
    }

    private static func name(ofGroup g: String) -> LocalizedStringResource { switch g { case "ebooks": "Ebooks"; case "exams": "Exams"; case "courses": "Courses"; default: "Question and practice sets" } }
    @ViewBuilder private var inside: some View {
        let papers = details.papers(inBangla: model.language == .bangla)
        if !papers.isEmpty {
            SectionTitle(title: "What it includes")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(papers) { r in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(verbatim: r.title).type(.headline).foregroundStyle(Color.ink)
                        Group {
                            if r.books > 0 { Text("\(r.books) ebooks, \(r.pages) pages") }
                            if r.engineeringMCQ + r.engineeringCQ > 0 { Text("Engineering: \(r.engineeringMCQ) MCQ, \(r.engineeringCQ) written") }
                            if r.mcq + r.cq > 0 { Text("HSC: \(r.mcq) MCQ, \(r.cq) CQ") }
                        }
                        .type(.detail, digits: true).foregroundStyle(Color.muted)
                    }
                    .padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    if r.id != papers.last?.id { RowLine(inset: Space.l) }
                }
            }
            .rows()
            if let m = details.marking { Text("For CQ sets you choose, a teacher reads your pages: \(m.sets) sets in any \(m.days) days.").type(.detail, digits: true).foregroundStyle(Color.muted) }
        }
        ForEach(details.groups, id: \.id) { g in
            SectionTitle(title: Self.name(ofGroup: g.id))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(g.things, id: \.self) { i in
                    Label {
                        VStack(alignment: .leading, spacing: 0) {
                            if let t = i.title { Text(verbatim: t) } else { Text("Exam bank") }
                            if let n = i.questions, n > 0 { Text("\(n) questions").type(.detail, digits: true).foregroundStyle(Color.muted) }
                        }
                    } icon: { Image(systemName: "checkmark").foregroundStyle(Color.right) }
                    .type(.body).foregroundStyle(Color.ink).padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row)
                    if i != g.things.last { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
    }
    @ViewBuilder private var lessons: some View {
        let known = Set(details.sections.map(\.id)), loose = details.lessons.filter { !known.contains($0.section_id ?? "") }
        if !loose.isEmpty { SectionTitle(title: "Lessons"); lessonRows(loose) }
        ForEach(details.sections, id: \.self) { s in
            let under = details.lessons.filter { $0.section_id == s.id }
            if !under.isEmpty { SectionTitle(title: TypeStyle.own(s.title)); lessonRows(under) }
        }
    }
    /// A free lesson opens here, for somebody signed in; the others show their lock.
    private func lessonRows(_ all: [ProductDetails.Lesson]) -> some View {
        VStack(spacing: Space.s) {
            if !product.isOwned, model.shop.isSignedIn { ForEach(all.filter { $0.free_preview == true }, id: \.self) { l in FreeLessonDoor(product: product, lesson: l) } }
            lessonList(all.filter { product.isOwned || !model.shop.isSignedIn || $0.free_preview != true })
        }
    }
    @ViewBuilder private func lessonList(_ all: [ProductDetails.Lesson]) -> some View {
        if !all.isEmpty {
            rows(all) { Text(verbatim: $0.title) } trail: { l in
                if let s = l.seconds { Text("\(max(1, s / 60)) min") }
                if !product.isOwned { if l.free_preview == true { Text("Free").foregroundStyle(Color.right) } else { Image(systemName: "lock.fill").accessibilityLabel(Text("Opens when you enroll")) } }
            }
        }
    }
    @ViewBuilder private var samples: some View {
        SectionTitle(title: "Sample questions", trailing: details.questionCount.map { Text("\($0) questions") })
        ForEach(Array(details.samples.enumerated()), id: \.offset) { i, q in
            VStack(alignment: .leading, spacing: Space.s) {
                BankText(q.stem, [:], .headline).foregroundStyle(Color.ink)
                ForEach(Array(q.options.enumerated()), id: \.offset) { _, o in HStack(alignment: .firstTextBaseline, spacing: Space.s) { Image(systemName: "circle").font(.caption).accessibilityHidden(true); BankText(o, [:]) }.foregroundStyle(Color.muted) }
            }
            .card()
        }
        Text("Without answers here. The answers and explanations come with the set.").type(.detail).foregroundStyle(Color.muted)
    }

    @ViewBuilder private func lines(_ title: LocalizedStringResource, _ all: [String], _ sign: String, _ colour: Color) -> some View {
        SectionTitle(title: title)
        VStack(alignment: .leading, spacing: Space.s) { ForEach(all, id: \.self) { l in Label { Text(verbatim: l).type(.body).foregroundStyle(Color.ink) } icon: { Image(systemName: sign).font(.body.weight(.semibold)).foregroundStyle(colour) } } }.card()
    }
    private func rows<R: Hashable, A: View, B: View>(_ all: [R], @ViewBuilder _ lead: @escaping (R) -> A, @ViewBuilder trail: @escaping (R) -> B) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.offset) { i, r in
                HStack(spacing: Space.m) {
                    lead(r).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    trail(r).type(.detail, digits: true).foregroundStyle(Color.muted)
                }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.button).accessibilityElement(children: .combine)
                if i < all.count - 1 { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}

/// The cart, with how many things are in it.
private struct CartSign: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let n = model.shop.cart.value?.items.count ?? 0
        Image(systemName: "cart").overlay(alignment: .topTrailing) {
            if n > 0 { Text(n, format: .number).font(.caption2.weight(.bold)).foregroundStyle(Color.onBrand).padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Color.brand, in: .capsule).offset(x: 9, y: -8).contentTransition(.numericText()) }
        }
        .dynamicTypeSize(...DynamicTypeSize.large).accessibilityElement().accessibilityLabel(n > 0 ? Text("Cart, \(n) items") : Text("Cart"))
    }
}
extension View {
    fileprivate func cartButton() -> some View { font(.title3).foregroundStyle(Color.brand).frame(width: Size.button, height: Size.button).background(Color.brand.opacity(0.12), in: .rect(cornerRadius: Size.inner)).contentShape(.rect) }
}
private struct SettledSheet: View {
    let order: Order
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { ReceiptBody(order: order) { dismiss(); if let l = order.lines.first { model.getIt(product: l.product) } } leave: { dismiss() }.page() }.softEdges().background(Color.paper).navigationTitle(Text("Receipt")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand)
    }
}

/// What the student has already: from the shop, and the books that are open to them without it.
private struct ItemsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let had = model.shop.list?.products.filter(\.hasAll) ?? [], sold = Set(had.compactMap(\.target)), books = model.hasOwnBooks ? model.books.filter { $0.access == .full && !sold.contains($0.id) } : []
        SmallPage(title: "My items", line: Text("\(had.count + books.count) items")) {
            if model.shop.isSignedIn { NavigationLink(value: SidePage.orders) { HStack { Text("My purchases").type(.headline).foregroundStyle(Color.ink); Spacer(); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted) }.padding(.horizontal, Space.l).frame(minHeight: Size.row).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityIdentifier("orders") }
            if had.isEmpty, books.isEmpty { Text("What you get in the shop stands here.").type(.body).foregroundStyle(Color.muted).card() }
            if !had.isEmpty {
                LazyVStack(spacing: 0) {
                    ForEach(had) { p in
                        NavigationLink(value: p) { row(ProductCover(product: p, isTall: true, width: 38), Text(verbatim: p.title), Text(p.kindName)) }.buttonStyle(PressStyle())
                        if p.id != had.last?.id { RowLine(inset: 66) }
                    }
                }
                .rows()
            }
            if !books.isEmpty {
                SectionTitle(title: "Books open to you")
                LazyVStack(spacing: 0) {
                    ForEach(books) { b in
                        Button { model.go(to: b) } label: { row(BookCover(book: b, width: 38), Text(b.title), b.page > 0 && b.pages > 0 ? b.ebook?.isAnimated == true ? Text("Slide \(b.page) of \(b.pages)") : Text("Page \(b.page) of \(b.pages)") : Text(b.group)) }.buttonStyle(PressStyle())
                        if b.id != books.last?.id { RowLine(inset: 66) }
                    }
                }
                .rows()
            }
        }
        .task { if model.shop.list == nil { await model.shop.load() } }
    }
    private func row(_ cover: some View, _ title: Text, _ line: Text) -> some View {
        HStack(spacing: Space.m) {
            cover.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) { title.type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); line.type(.detail, digits: true).foregroundStyle(Color.muted) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
