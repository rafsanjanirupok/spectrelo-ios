import SpectreloCore
import SwiftUI

extension Product {
    /// What the student has in hand after paying.
    var youGet: LocalizedStringResource {
        switch kind {
        case .course: "Every lesson, resource and exam"; case .batch: "Everything the batch includes"; case .ebook: "The whole book, in the app"; case .ebook_folder: "Every book in the bundle"
        case .question_set: "The whole question set"; case .practice_set: "The whole practice set"; case .theme: "The theme, on your account"
        }
    }
}

/// The waiting screen, the payment company's page and the question after it: the same for one thing and for the cart.
private struct PayingFrame: ViewModifier {
    let desk: PayDesk
    @Environment(AppModel.self) private var model
    @State private var api: API?
    func body(content: Content) -> some View {
        let open: (Order, URL)? = if case .bank(let o, let u) = desk.stage { (o, u) } else { nil }
        content
            .overlay { if desk.stage == .opening || desk.stage == .checking { waiting } }
            .fullScreenCover(isPresented: Binding { open != nil } set: { if !$0 { desk.back(model.shop) } }) {
                if let open { PaymentPage(order: open.0, page: open.1, api: api) { desk.back(model.shop, by: $0) }.environment(\.locale, model.language.locale).environment(\.layoutDirection, model.language.isRightToLeft ? .rightToLeft : .leftToRight) }
            }
            .task { api = try? await model.shop.ask { api, _ in api } }
    }
    private var waiting: some View {
        VStack(spacing: Space.m) {
            ProgressView().controlSize(.large)
            Text(desk.stage == .checking ? "Asking whether it is paid…" : "Opening the secure payment page…").type(.heading).foregroundStyle(Color.ink)
            if desk.stage == .opening { Text("Please keep this page open.").type(.body).foregroundStyle(Color.muted) }
            if desk.isSlow, desk.stage == .opening { Text("The payment company takes longer than usual. Its page opens as soon as it answers.").type(.body).foregroundStyle(Color.muted) }
        }
        .multilineTextAlignment(.center).padding(Space.xl).frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper).transition(.opacity)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.updatesFrequently).accessibilityIdentifier("pay-waiting")
    }
}
extension View { fileprivate func paying(_ desk: PayDesk) -> some View { modifier(PayingFrame(desk: desk)) } }

/// The promo code: typed, sent, and said under the field where it was typed.
private struct CodeField: View {
    @Binding var code: String
    let isAsking: Bool, applied: String?, note: LocalizedStringResource?, trouble: PayTrouble?, ask: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Promo code, if you have one").type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            HStack(spacing: Space.s) {
                TextField(text: $code, prompt: Text(verbatim: "")) { Text("Promo code, if you have one") }.type(.body).foregroundStyle(Color.ink).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done).onSubmit { if !isEmpty { ask() } }
                    .environment(\.layoutDirection, .leftToRight).padding(.horizontal, Space.l).frame(minHeight: Size.button).background(Color.paper, in: .rect(cornerRadius: Size.inner)).wholeBox().accessibilityIdentifier("promo")
                Button(action: ask) { Group { if isAsking { ProgressView() } else { Text("Apply") } }.type(.headline).foregroundStyle(Color.brand).padding(.horizontal, Space.m).frame(minWidth: 84, minHeight: Size.button).contentShape(.rect) }
                    .buttonStyle(PressStyle()).disabled(isEmpty || isAsking).opacity(isEmpty ? 0.5 : 1).accessibilityIdentifier("promo-apply")
            }
            if let trouble { Text(trouble.words).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("promo-trouble") }
            else if let applied { Label { Text("The code \(applied) is applied.") + Text(verbatim: note == nil ? "" : " ") + (note.map { Text($0) } ?? Text(verbatim: "")) } icon: { Image(systemName: "checkmark") }.type(.detail).foregroundStyle(Color.right).accessibilityIdentifier("promo-applied") }
        }
    }
    private var isEmpty: Bool { code.trimmingCharacters(in: .whitespaces).isEmpty }
}

private struct PhoneField: View {
    @Binding var phone: String
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Mobile number").type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            TextField(text: $phone, prompt: Text(verbatim: "01XXXXXXXXX").foregroundStyle(Color.muted)) { Text("Mobile number") }.type(.body, digits: true).foregroundStyle(Color.ink).keyboardType(.phonePad).textContentType(.telephoneNumber)
                .environment(\.layoutDirection, .leftToRight).padding(.horizontal, Space.l).frame(minHeight: Size.button).background(Color.paper, in: .rect(cornerRadius: Size.inner)).wholeBox().accessibilityIdentifier("phone")
            Text("The payment company asks for it with every payment. Bangladeshi numbers as 01XXXXXXXXX; others with + and the country code.").type(.caption).foregroundStyle(!phone.isEmpty && phone.count >= 11 && !Paying.isPhone(phone) ? Color.wrong : Color.muted)
        }
    }
}

/// One line of the sum. Words may wrap; the amount never does.
private struct SumLine: View {
    let name: Text, amount: String
    var colour = Color.ink, style = TypeStyle.body, struck = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) { name; Spacer(minLength: Space.s); Text(verbatim: amount).strikethrough(struck).fixedSize() }.type(style, digits: true).foregroundStyle(colour).accessibilityElement(children: .combine)
    }
}
private func minus(_ m: Money, _ l: Locale) -> String { "\u{2066}−" + m.text(l) + "\u{2069}" }

/// The part under the sum: the button, or why there is none; what went wrong; who takes the money; the rules.
private struct PayFoot: View {
    let total: Money, isOpen: Bool, canSend: Bool, desk: PayDesk, small: LocalizedStringResource?
    var button: LocalizedStringResource?
    let send: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if !model.shop.isPayingOn {
                Label { Text("Paying in the app is not switched on yet. What you get on the website with this account opens here by itself.").type(.body) } icon: { Image(systemName: "info.circle") }.foregroundStyle(Color.ink).accessibilityIdentifier("pay-off")
            } else if !isOpen, total.minor > 0 { Text("Payments are not open yet. Please try again later.").type(.body).foregroundStyle(Color.muted) } else {
                Button(action: send) { Text(button ?? (total.minor > 0 ? "Pay \(total.text(locale))" : "Get it free")) }.buttonStyle(MainButton()).disabled(!canSend || desk.isBusy).accessibilityIdentifier("pay")
            }
            if let t = desk.trouble { PayTroubleBox(trouble: t) }
            if let small, total.minor > 0 { Text(small).type(.caption).foregroundStyle(Color.muted) }
            Label { Text("You finish paying on our payment partner's secure page.").type(.caption) } icon: { Image(systemName: "lock.shield") }.foregroundStyle(Color.muted)
            Text("By paying you agree to these:").type(.caption).foregroundStyle(Color.muted)
            HStack(spacing: Space.l) { ForEach([LegalText.Kind.terms, .refund]) { k in NavigationLink { LegalView(kind: k) } label: { Text(k.name).type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("legal-\(k.rawValue)") } }
        }
    }
}

/// What went wrong, the order's number, and where to write to.
struct PayTroubleBox: View {
    let trouble: PayTrouble
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(trouble.words).type(.headline).foregroundStyle(Color.wrong).accessibilityIdentifier("pay-trouble")
            if trouble.needsHelp || trouble.order != nil { PayHelp(number: trouble.order) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct PayHelp: View {
    let number: String?
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var open
    var body: some View {
        Group {
            if let u = model.shop.help {
                VStack(alignment: .leading, spacing: Space.s) {
                    if let number { Text("Send us this number: \(number)").type(.body, digits: true).foregroundStyle(Color.ink).textSelection(.enabled) } else { Text("Write to us and we will help you.").type(.body).foregroundStyle(Color.ink) }
                    Button { open(u) } label: { Label { Text("Write to us on WhatsApp") } icon: { Image(systemName: "arrow.up.forward.app") }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle())
                }
            } else { EmptyView() }
        }
        .task { await model.shop.loadHelp() }
    }
}

/// How something is paid for, picked on its page.
struct Buying: Identifiable, Equatable { let product: Product, plan: Product.Plan?, months: Int?; var id: String { product.id } }

/// Paying for one thing: what it is, how long, the code, the sum, then the payment company's page, then the receipt.
struct CheckoutSheet: View {
    let given: Buying
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var desk = PayDesk()
    @State private var fresh: Product?
    @State private var plan: Product.Plan?
    @State private var months: Int?
    @State private var code = ""
    @State private var quote: Quote?
    @State private var isAsking = false
    @State private var codeTrouble: PayTrouble?
    @State private var phone: String?
    @State private var clock = Date.now
    init(_ b: Buying) { given = b; _plan = State(initialValue: b.plan); _months = State(initialValue: b.months) }

    var body: some View {
        let p = fresh ?? given.product
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) { if let o = desk.receipt { ReceiptBody(order: o, desk: desk) { desk.again() } leave: { dismiss() } } else { form(p) } }.page()
            }
            .scrollDismissesKeyboard(.interactively).softEdges().background(Color.paper)
            .navigationTitle(desk.receipt == nil ? (p.isEnrolled ? Text("Enroll") : Text("Get it")) : Text("Receipt")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() }.accessibilityIdentifier("checkout-close") } }
        }
        .paying(desk).tint(.brand).interactiveDismissDisabled(desk.isBusy)
        // A discount that ends while the page is open: the price goes back by itself, and the code is counted again.
        .task(id: p.discount(at: clock)?.ends) { if let t = p.discount(at: clock)?.ends { try? await Task.sleep(for: .seconds(max(0.5, t.timeIntervalSinceNow + 0.5))); if !Task.isCancelled { clock = .now; await reload() } } }
    }

    @ViewBuilder private func form(_ p: Product) -> some View {
        let way = p.plan(plan), length = way == .month ? p.lengths.first { $0.months == months } ?? p.lengths.first : nil
        let listed = p.listed(way, months: length?.months, at: clock), counted = quote?.subtotal == listed ? quote : nil, total = counted?.total ?? listed, offer = way == .month ? nil : p.discount(at: clock)
        HStack(alignment: .top, spacing: Space.l) {
            ProductCover(product: p, isTall: p.isBook, width: p.isBook ? 64 : 112)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(p.kindName).type(.caption).foregroundStyle(Color.brand)
                Text(verbatim: p.title).type(.headline).foregroundStyle(Color.ink)
                Text(p.youGet).type(.detail).foregroundStyle(Color.muted)
                if let d = length?.ends { Text("If you pay today, open until \(d, format: Self.day)").type(.detail, digits: true).foregroundStyle(Color.muted) }
            }
        }
        .card().accessibilityElement(children: .combine)
        if !p.canPay { Text(p.isOwned ? "You already have this." : "This is no longer on offer.").type(.body).foregroundStyle(Color.ink).card() }
        else if !model.shop.isSignedIn {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Sign in first: what you get stays with your account, here and on the website.").type(.body).foregroundStyle(Color.ink)
                Button { dismiss(); Task { await model.signOut() } } label: { Text("Sign in") }.buttonStyle(MainButton())
            }
            .card()
        } else {
            if p.paysBothWays, !p.onlyGoesOn {
                choices("How do you want to pay?") {
                    choice("The whole batch at once", p.listed(.whole, at: clock), isOn: way == .whole, id: "plan-whole") { plan = .whole }
                    RowLine(inset: 52)
                    choice("One month", p.listed(.month), isOn: way == .month, id: "plan-month") { plan = .month }
                }
                if way == .whole, p.month != nil { Text("This is the full price. Months you have paid already are not taken off.").type(.detail).foregroundStyle(Color.muted) }
            }
            if way == .month, p.lengths.count > 1 {
                choices(p.month == nil ? "Choose how long" : "Add more time") {
                    ForEach(p.lengths, id: \.self) { l in
                        choice("\(l.months) months", Money(l.price_minor, listed.currency), isOn: l == length, id: "months-\(l.months)") { months = l.months }
                        if l != p.lengths.last { RowLine(inset: 52) }
                    }
                }
            }
            if way == .month { Text(length == nil ? "You pay one month now. Each next month is paid the same way; nothing is taken by itself." : p.month == nil ? "You pay once. Nothing is taken by itself." : "New time is added to the end of what you have, so no paid day is lost.").type(.detail).foregroundStyle(Color.muted) }
            VStack(alignment: .leading, spacing: Space.l) {
                if way != .month { CodeField(code: $code, isAsking: isAsking, applied: counted?.code, note: nil, trouble: codeTrouble) { ask(p, way, length?.months) } }
                VStack(spacing: Space.s) {
                    if let offer {
                        SumLine(name: Text("Normal price"), amount: Money(offer.normal, listed.currency).text(locale), colour: .muted, struck: true)
                        SumLine(name: Text(offer.words), amount: minus(Money(offer.normal - listed.minor, listed.currency), locale), colour: .right)
                    } else { SumLine(name: way == .month ? Text("\(length?.months ?? 1) months") : Text("Price"), amount: listed.text(locale)) }
                    if let counted, counted.discount.minor > 0 { SumLine(name: Text("Promo code"), amount: minus(counted.discount, locale), colour: .right) }
                    RowLine(inset: 0)
                    SumLine(name: Text("Total"), amount: total.text(locale), style: .heading).accessibilityIdentifier("total")
                    if let s = counted == nil ? (way == .month ? nil : p.shown) : counted?.shown { Text("About \(s.text(locale)), charged as \(total.text(locale))").type(.caption, digits: true).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading) }
                }
                if asksPhone(p, total) { PhoneField(phone: Binding { phone ?? p.lastPhone ?? "" } set: { phone = $0 }) }
                PayFoot(total: total, isOpen: p.isPayingOpen, canSend: !isAsking && (!asksPhone(p, total) || Paying.isPhone(phone ?? p.lastPhone ?? "")), desk: desk, small: total.minor < 10_000 ? "What costs less than ৳100 is not refunded." : nil) {
                    Task {
                        let what = PayFor(product: p.id, plan: way, months: length?.months, code: counted?.code, phone: asksPhone(p, total) ? phone ?? p.lastPhone : nil, total: total.minor)
                        if await desk.pay(what, model.shop, locale) { await reload() }
                    }
                }
            }
            .card()
            .onChange(of: listed) { if quote != nil, way != .month { ask(p, way, length?.months) } }
        }
    }
    private static let day: Date.FormatStyle = { var f = Date.FormatStyle.dateTime.day().month(.wide).year(); f.timeZone = TimeZone(identifier: "Asia/Dhaka") ?? .current; return f }()
    private func asksPhone(_ p: Product, _ total: Money) -> Bool { p.gateway == "eps" && p.isPayingOpen && total.minor > 0 && model.shop.isPayingOn }
    private func reload() async { if let p = try? await model.shop.details(of: given.product) { fresh = p; let way = p.plan(plan); if quote != nil { ask(p, way, months) } } }
    private func ask(_ p: Product, _ way: Product.Plan?, _ months: Int?) {
        let typed = code.trimmingCharacters(in: .whitespaces); guard !typed.isEmpty else { quote = nil; return }
        isAsking = true; codeTrouble = nil
        Task {
            do {
                let q = try await model.shop.ask { try await $0.quote(p.id, plan: way, months: way == .month ? months : nil, code: typed, token: $1) }
                withAnimation(Motion.quick) { quote = q }; if q.subtotal != p.listed(way, months: months, at: clock), let new = try? await model.shop.details(of: given.product) { fresh = new }
            } catch { quote = nil; codeTrouble = PayTrouble(error, locale) }
            isAsking = false
        }
    }
    private func choices(_ title: LocalizedStringResource, @ViewBuilder _ rows: () -> some View) -> some View { VStack(alignment: .leading, spacing: Space.s) { SectionTitle(title: title); VStack(spacing: 0) { rows() }.rows() } }
    private func choice(_ name: LocalizedStringResource, _ price: Money, isOn: Bool, id: String, _ pick: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.quick) { pick(); if plan == .month { quote = nil } } } label: {
            HStack(spacing: Space.m) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isOn ? Color.brand : Color.muted)
                Text(name).type(.body, digits: true).foregroundStyle(Color.ink); Spacer(minLength: Space.s)
                Text(verbatim: price.text(locale)).type(.headline, digits: true).foregroundStyle(Color.ink).fixedSize()
            }
            .padding(.horizontal, Space.l).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine).accessibilityAddTraits(isOn ? .isSelected : [])
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier(id)
    }
}

extension Product.Offer {
    var words: LocalizedStringResource { Self.words(name) }
    static func words(_ n: Name?) -> LocalizedStringResource { switch n { case .limited: "Limited time offer"; case .special: "Special offer"; case .special_limited: "Special limited offer"; case nil: "Discount" } }
}

extension Cart.Why {
    var words: LocalizedStringResource {
        switch self {
        case .not_for_sale: "This is no longer on offer."; case .already_owned: "You already have this."; case .alone: "This batch is paid alone, not in a cart."; case .batch_full: "This batch is full."
        case .enrolling_not_open: "Enrolling has not opened yet."; case .cart_full: "Your cart holds up to 20 things. Pay for these first."
        }
    }
}

// MARK: The cart

struct CartPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var desk = PayDesk()
    @State private var code = ""
    /// The code's answer, and the items and prices it was counted on.
    @State private var quote: (of: String, answer: Quote)?
    @State private var isAsking = false
    @State private var codeTrouble: PayTrouble?
    @State private var phone: String?
    /// The price each thing was first seen at here: another one is said beside it.
    @State private var seen: [String: Int] = [:]
    @State private var isSure = false
    @State private var gone: Product?
    @State private var say = Say()
    @State private var clock = Date.now

    var body: some View {
        let cart = model.shop.cart
        SmallPage(title: desk.receipt == nil ? "Cart" : "Receipt", line: Text(desk.receipt == nil ? "Paid for together, and the same on the website" : "It is in your email too")) {
            if let o = desk.receipt { ReceiptBody(order: o, desk: desk) { desk.again() } leave: {} }
            else if !model.shop.isSignedIn { Text("Sign in to keep things in a cart. It is then the same here and on the website.").type(.body).foregroundStyle(Color.ink).card() }
            else if let c = cart.value { if c.items.isEmpty { empty } else { full(c) } }
            else if let t = cart.trouble { TroubleCard(trouble: t) { Task { await model.shop.loadCart() } } } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
        }
        .scrollDismissesKeyboard(.interactively).toolbarVisibility(.hidden, for: .tabBar).refreshable { await model.shop.loadCart() }.paying(desk).says(say)
        .task { await model.shop.loadCart() }
        .onChange(of: cart.value, initial: true) { _, c in for i in c?.payable ?? [] where seen[i.id] == nil { seen[i.id] = i.product.price().minor }; if let c, let q = quote, q.of != key(c) { ask(c) } }
        .task(id: cart.value?.items.compactMap { $0.product.discount()?.ends }.min()) { if let t = cart.value?.items.compactMap({ $0.product.discount()?.ends }).min() { try? await Task.sleep(for: .seconds(max(0.5, t.timeIntervalSinceNow + 0.5))); if !Task.isCancelled { clock = .now; await model.shop.loadCart() } } }
    }
    private func key(_ c: Cart) -> String { c.payable.map { "\($0.id):\($0.product.price(at: clock).minor)" }.joined(separator: ",") }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Your cart is empty.").type(.body).foregroundStyle(Color.muted).card()
            if let gone { undo(gone) }
        }
    }
    private func undo(_ p: Product) -> some View {
        HStack(spacing: Space.m) {
            Text("“\(p.title)” is out of your cart").type(.detail).foregroundStyle(Color.muted); Spacer(minLength: 0)
            Button { gone = nil; put(p) } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityIdentifier("undo")
        }
    }
    private func put(_ p: Product) { Task { do { if let no = try await model.shop.put([p.id]).first { say(no.why.words) } } catch { say(error) } } }
    private func take(_ p: Product) { Task { do { try await model.shop.take(p.id); isSure = false; withAnimation(Motion.quick) { gone = p } } catch { say(error) } } }

    @ViewBuilder private func full(_ c: Cart) -> some View {
        let applied = quote.flatMap { $0.of == key(c) ? $0.answer : nil }, sum = c.total(at: clock), total = applied?.total ?? sum, first = c.payable.first?.product
        ForEach(c.items) { i in
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .top, spacing: Space.m) {
                    ProductCover(product: i.product, isTall: i.product.isBook, width: i.product.isBook ? 52 : 84)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: i.product.title).type(.headline).foregroundStyle(Color.ink)
                        Text(i.product.kindName).type(.detail).foregroundStyle(Color.muted)
                        if i.why == nil { PriceLine(product: i.product) }
                        if let off = applied?.off[i.id], off > 0 { Text("The code takes \(Money(off, sum.currency).text(locale)) off").type(.detail, digits: true).foregroundStyle(Color.right) }
                    }
                    Spacer(minLength: 0)
                    Button { take(i.product) } label: { Image(systemName: "trash").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityLabel(Text("Take “\(i.product.title)” out")).accessibilityIdentifier("take-\(i.id)")
                }
                if let w = i.why { note(Text(w.words) + Text(verbatim: " ") + Text("It is not in the total.")) }
                else if let was = seen[i.id], case let now = i.product.price(at: clock), now.minor != was { note(Text("The price has changed: \(now.text(locale)) now, it was \(Money(was, now.currency).text(locale)).")) }
                if c.doubles.contains(i), let d = i.double?.title { note(Text("“\(d)” in your cart has this in it already.")) }
            }
            .card(Space.m)
        }
        if let gone { undo(gone) }
        if let first {
            VStack(alignment: .leading, spacing: Space.l) {
                CodeField(code: $code, isAsking: isAsking, applied: applied?.code, note: c.payable.contains { (applied?.off[$0.id] ?? 0) == 0 } ? "It does not work on every item here." : nil, trouble: codeTrouble) { ask(c) }
                VStack(spacing: Space.s) {
                    SumLine(name: Text("\(c.payable.count) items"), amount: sum.text(locale))
                    if let applied, applied.discount.minor > 0 { SumLine(name: Text("Promo code"), amount: minus(applied.discount, locale), colour: .right) }
                    RowLine(inset: 0)
                    SumLine(name: Text("Total"), amount: total.text(locale), style: .heading).accessibilityIdentifier("total")
                    if let s = applied == nil ? c.shown : applied?.shown { Text("About \(s.text(locale)), charged as \(total.text(locale))").type(.caption, digits: true).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading) }
                }
                if asksPhone(first, total) { PhoneField(phone: Binding { phone ?? first.lastPhone ?? "" } set: { phone = $0 }) }
                if isSure, !c.doubles.isEmpty { note(Text("You would pay twice for: \(c.doubles.map(\.product.title).joined(separator: ", ")). Take it out, or press again to keep both.")) }
                PayFoot(total: total, isOpen: first.isPayingOpen, canSend: !isAsking && (!asksPhone(first, total) || Paying.isPhone(phone ?? first.lastPhone ?? "")), desk: desk, small: total.minor < 10_000 ? "What costs less than ৳100 is not refunded." : c.payable.contains { $0.product.price().minor < 10_000 } ? "An item that cost less than ৳100 cannot be refunded on its own." : nil,
                        button: isSure && !c.doubles.isEmpty ? "Keep both and pay \(total.text(locale))" : nil) {
                    if !c.doubles.isEmpty, !isSure { withAnimation(Motion.quick) { isSure = true }; return } // asked once more, then it is their choice
                    Task {
                        let what = PayFor(cart: c.payable.map { .init($0.id, $0.product.price(at: clock).minor) }, code: applied?.code, phone: asksPhone(first, total) ? phone ?? first.lastPhone : nil, total: total.minor)
                        if await desk.pay(what, model.shop, locale) { await model.shop.loadCart() }
                    }
                }
            }
            .card()
        }
    }
    private func note(_ t: Text) -> some View { Label { t.type(.detail) } icon: { Image(systemName: "exclamationmark.triangle") }.foregroundStyle(Color.ink).padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).background(Color.brand.opacity(0.1), in: .rect(cornerRadius: Size.inner)) }
    private func asksPhone(_ p: Product, _ total: Money) -> Bool { p.gateway == "eps" && p.isPayingOpen && total.minor > 0 && model.shop.isPayingOn }
    private func ask(_ c: Cart) {
        let typed = code.trimmingCharacters(in: .whitespaces), of = key(c); guard !typed.isEmpty, !c.payable.isEmpty else { quote = nil; return }
        isAsking = true; codeTrouble = nil
        Task {
            do { let q = try await model.shop.ask { try await $0.quote(cart: c.payable.map(\.id), code: typed, token: $1) }; withAnimation(Motion.quick) { quote = (of, q) }; if q.subtotal != c.total(at: clock) { await model.shop.loadCart() } }
            catch { quote = nil; codeTrouble = PayTrouble(error, locale) }
            isAsking = false
        }
    }
}
