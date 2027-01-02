import SpectreloCore
import SwiftUI
import WebKit

extension Order.Standing {
    var name: LocalizedStringResource {
        switch self {
        case .waiting: "Waiting for the payment"; case .paid: "Paid"; case .failed: "The payment did not go through"; case .cancelled, .writtenByMistake: "Cancelled"
        case .lateWaiting: "Your payment came in late"; case .lateSettled: "Your late payment was looked at"; case .refunded: "Refunded"
        }
    }
    var words: LocalizedStringResource {
        switch self {
        case .waiting: "We are asking the payment company. If you closed its page before paying, nothing was taken."
        case .paid: "Thank you. It is open now, and a receipt is in your email."
        case .failed: "This payment did not go through. If money left your account, do not pay again: write to us with your order number."
        case .cancelled: "This order was cancelled. If money left your account, do not pay again: write to us with your order number."
        case .lateWaiting: "This order was closed already when the money arrived. Please do not pay again: we will open what you paid for, or send the money back."
        case .lateSettled: "We opened what you paid for, or sent the money back. If you see neither, write to us with your order number."
        case .refunded: "The money went back, and what it opened is closed again."
        case .writtenByMistake: "This payment was written down by mistake, so it was cancelled. If you did pay, write to us with your order number."
        }
    }
    var symbol: String { switch self { case .paid: "checkmark.circle.fill"; case .waiting, .lateWaiting, .lateSettled: "clock.fill"; case .refunded: "arrow.uturn.backward.circle.fill"; default: "xmark.circle.fill" } }
    var colour: Color { switch self { case .paid: .right; case .failed, .cancelled, .writtenByMistake: .wrong; default: .muted } }
}

/// What became of an order, what to do next, and the receipt itself.
struct ReceiptBody: View {
    let given: Order, desk: PayDesk?, again: () -> Void, leave: () -> Void
    @Environment(AppModel.self) private var model
    @State private var fresh: Order?
    @State private var isAsking = false
    @State private var wasAsked = false
    init(order: Order, desk: PayDesk? = nil, again: @escaping () -> Void, leave: @escaping () -> Void) { given = order; self.desk = desk; self.again = again; self.leave = leave }
    var body: some View {
        let o = fresh ?? given, isNew = o.isJustPaid(at: ServerClock.shared.latest ?? .now) && !o.kept.isEmpty
        VStack(alignment: .leading, spacing: Space.m) {
            if isNew { open(o) } else if o.standing != .paid { standing(o) }
            if o.needsHelp(at: ServerClock.shared.latest ?? .now) { PayHelp(number: o.number).card() }
            if o.standing != .writtenByMistake { ReceiptCard(order: o) }
            if !isNew, o.standing == .paid { ForEach(o.kept, id: \.self) { l in opener(l) } }
        }
        // The payment company may have taken the money since: asked once more before "Pay again" is offered.
        .task { if given.asksOnceMore, !wasAsked { await ask(); wasAsked = true } }
    }
    private func ask() async {
        isAsking = true; defer { isAsking = false }
        guard let new = try? await model.shop.ask({ try await $0.confirm(order: given.id, token: $1) }) else { return }
        let was = (fresh ?? given).status; withAnimation(Motion.settle) { fresh = new }; if new.status == .paid, was != .paid { await model.shop.arrived() }
    }
    private func open(_ o: Order) -> some View {
        VStack(spacing: Space.m) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Color.right).symbolEffect(.bounce, value: o.id).accessibilityHidden(true)
            Text("It is yours now").type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("paid")
            Text(o.kept.count == 1 ? "“\(o.kept[0].title)” is open. The receipt is in your email." : "Everything you paid for is open. The receipt is in your email.").type(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            if o.kept.count == 1 { Button { leave(); model.openBought(o.kept[0].product) } label: { Text(Self.opens(o.kept[0].kind)) }.buttonStyle(MainButton()).accessibilityIdentifier("open-bought") } else { ForEach(o.kept, id: \.self) { l in opener(l) } }
        }
        .frame(maxWidth: .infinity).card(Space.xl)
    }
    private func opener(_ l: Order.Line) -> some View {
        Button { leave(); model.openBought(l.product) } label: {
            HStack(spacing: Space.m) { Text(verbatim: l.title).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: 0); Text("Open").type(.headline).foregroundStyle(Color.brand) }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("open-\(l.product)")
    }
    private static func opens(_ k: Product.Kind?) -> LocalizedStringResource { switch k { case .course: "Start the course"; case .batch: "Open the batch"; case .ebook: "Start reading"; case .ebook_folder: "Open the books"; case .theme: "Use the theme"; default: "Open" } }
    private func standing(_ o: Order) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label { Text(o.standing.name) } icon: { Image(systemName: o.standing.symbol).foregroundStyle(o.standing.colour) }.type(.heading).foregroundStyle(Color.ink).accessibilityIdentifier("standing")
            Text(o.standing.words).type(.body).foregroundStyle(Color.muted)
            if o.standing == .waiting {
                if let desk, desk.page != nil { Button { desk.reopen(o) } label: { Text("Open the payment page again") }.buttonStyle(MainButton()).accessibilityIdentifier("reopen") }
                Button { Task { await ask() } } label: { if isAsking { ProgressView() } else { Text("Ask again") } }.buttonStyle(MainButton(fill: .track, text: .ink)).disabled(isAsking).accessibilityIdentifier("ask-again")
            }
            if o.mayPayAgain { if o.asksOnceMore, !wasAsked { ProgressView().frame(minHeight: Size.button) } else { Button(action: again) { Text("Pay again") }.buttonStyle(MainButton()).accessibilityIdentifier("pay-again") } }
        }
        .card()
    }
}

/// The receipt as on the website.
private struct ReceiptCard: View {
    let order: Order
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var file: URL?
    @State private var isMaking = false
    @State private var trouble: PayTrouble?
    var body: some View {
        let o = order
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "Spectrelo").type(.heading).foregroundStyle(Color.brand)
                if let n = o.seller?.name, n != "Spectrelo" { Text(verbatim: n).type(.detail).foregroundStyle(Color.ink) }
                Text(verbatim: [o.seller?.address, o.seller?.email].compactMap { $0 }.joined(separator: " · ")).type(.caption).foregroundStyle(Color.muted)
            }
            RowLine(inset: 0)
            line("Customer", o.customer?.name ?? ""); line("Order number", o.number, isCode: true)
            if let d = o.paidAt ?? o.created { HStack(alignment: .firstTextBaseline) { Text("Date").foregroundStyle(Color.muted); Spacer(); Text(d, format: .dateTime.day().month(.abbreviated).year().hour().minute()).foregroundStyle(Color.ink) }.type(.detail, digits: true) }
            HStack(alignment: .firstTextBaseline) { Text("Way of paying").foregroundStyle(Color.muted); Spacer(minLength: Space.m); Text(way).foregroundStyle(Color.ink).multilineTextAlignment(.trailing) }.type(.detail)
            if let r = o.reference { line("Payment reference", r, isCode: true) }
            RowLine(inset: 0)
            ForEach(o.lines, id: \.self) { l in
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    VStack(alignment: .leading, spacing: 0) { Text(verbatim: l.title).type(.headline).foregroundStyle(Color.ink); time(l).type(.caption, digits: true).foregroundStyle(Color.muted) }
                    Spacer(minLength: Space.s)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(verbatim: o.money(l.price).text(locale)).type(.body, digits: true).foregroundStyle(Color.ink)
                        if let n = l.normal, n > l.price { Text(verbatim: o.money(n).text(locale)).strikethrough().type(.caption, digits: true).foregroundStyle(Color.muted).accessibilityLabel(Text("before \(o.money(n).text(locale))")) }
                    }
                    .fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
            RowLine(inset: 0)
            if o.discount > 0 { sum(o.code.map { Text("Promo code \($0)") } ?? Text("Promo code"), "\u{2066}−" + o.money(o.discount).text(locale) + "\u{2069}", .right) }
            sum(o.status == .paid || o.status == .refunded ? Text("Paid in all") : Text("Total"), o.money(o.total).text(locale), .ink, .heading)
            if o.status == .paid, o.returned > 0 { sum(Text("Refunded"), "\u{2066}−" + o.money(o.returned).text(locale) + "\u{2069}", .ink) }
            if let s = o.shown { Text("About \(s.text(locale)), charged as \(o.money(o.total).text(locale))").type(.caption, digits: true).foregroundStyle(Color.muted) }
            if o.status == .paid || o.status == .refunded {
                if let file { ShareLink(item: file) { Label("Save or share the receipt", systemImage: "square.and.arrow.up").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("share-receipt") } else {
                    Button { make() } label: { Group { if isMaking { ProgressView() } else { Label("Make a PDF of it", systemImage: "doc.richtext") } }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).disabled(isMaking).accessibilityIdentifier("make-receipt")
                }
                if let trouble { Text(trouble.words).type(.detail).foregroundStyle(Color.wrong) }
            }
        }
        .card()
        .onDisappear { if let file { try? FileManager.default.removeItem(at: file) }; file = nil }
    }
    private func line(_ name: LocalizedStringResource, _ value: String, isCode: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) { Text(name).foregroundStyle(Color.muted); Spacer(minLength: Space.s); Text(verbatim: value).foregroundStyle(Color.ink).multilineTextAlignment(.trailing).textSelection(.enabled) }.type(.detail, digits: isCode)
    }
    private func sum(_ name: Text, _ amount: String, _ colour: Color, _ style: TypeStyle = .body) -> some View { HStack(alignment: .firstTextBaseline) { name; Spacer(minLength: Space.m); Text(verbatim: amount).fixedSize() }.type(style, digits: true).foregroundStyle(colour).accessibilityElement(children: .combine) }
    private func time(_ l: Order.Line) -> Text {
        func day(_ d: Date) -> Text { Text(d, format: .dateTime.day().month(.abbreviated).year()) }
        if l.isRefunded, order.status == .paid { return Text("Refunded") }
        if l.isForLife { return Text("For life") }
        if let a = l.from, let b = l.until { return Text("\(day(a)) to \(day(b))") }
        if let n = l.days { return Text("Open for \(n) days") }
        if let m = l.months ?? (l.plan == .month ? 1 : nil) { return Text("\(m) months") }
        return l.kind.map { Text($0.name) } ?? Text(verbatim: "")
    }
    private var way: LocalizedStringResource {
        if order.isByHand { switch order.handKey { case "bkash_send": return "bKash Send Money"; case "bkash_pay": return "bKash Payment"; case "nagad": return "Nagad"; case "rocket": return "Rocket"; case "bank": return "Bank transfer"; case "cash": return "Cash"; default: return TypeStyle.own(order.method ?? "") } }
        return order.gateway == "free" ? "Free with a promo code" : TypeStyle.own(order.method ?? "")
    }
    private func make() {
        isMaking = true; trouble = nil
        Task {
            do { let page = try await model.shop.ask { try await $0.invoice(order.id, token: $1) }; file = try await PaperPDF.make(page, name: "Spectrelo-\(order.number)") } catch { trouble = PayTrouble(error, locale) }
            isMaking = false
        }
    }
}

/// The website's print page of a receipt, as a PDF. It is drawn out of sight; nothing on it may run or load.
@MainActor private final class PaperPDF: NSObject, WKNavigationDelegate {
    private var wait: CheckedContinuation<Void, any Error>?
    static func make(_ page: Data, name: String) async throws -> URL {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.defaultWebpagePreferences.allowsContentJavaScript = false
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 794, height: 1123), configuration: c), me = PaperPDF(); w.navigationDelegate = me
        try await withCheckedThrowingContinuation { me.wait = $0; w.loadHTMLString(String(decoding: page, as: UTF8.self), baseURL: nil) }
        let u = URL.temporaryDirectory.appending(path: name + ".pdf"); try await w.pdf().write(to: u, options: .completeFileProtection); return u
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { wait?.resume(); wait = nil }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: any Error) { wait?.resume(throwing: e); wait = nil }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { wait?.resume(throwing: e); wait = nil }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { wait?.resume(throwing: APIError.unreadable(status: 200)); wait = nil }
}

/// Every order with its receipt, and what an admin opened for the student.
struct OrdersPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var opened: Order?
    @State private var say = Say()
    var body: some View {
        let shop = model.shop
        SmallPage(title: "My purchases", line: Text("What you enrolled in or got, with its receipt")) {
            if !shop.isSignedIn { Text("Sign in to see what you got with your account.").type(.body).foregroundStyle(Color.ink).card() }
            else if let all = shop.orders.value {
                if all.isEmpty, shop.given.isEmpty { Text("Nothing here yet.").type(.body).foregroundStyle(Color.muted).card() }
                if !all.isEmpty { VStack(spacing: 0) { ForEach(all) { o in Button { opened = o } label: { row(o) }.buttonStyle(PressStyle()).accessibilityIdentifier("order-\(o.id)"); if o.id != all.last?.id { RowLine(inset: Space.l) } } }.rows() }
                if !shop.given.isEmpty {
                    SectionTitle(title: "Opened for you by the team")
                    VStack(spacing: 0) {
                        ForEach(shop.given) { g in
                            Button { model.openBought(g.product) } label: {
                                HStack(spacing: Space.m) {
                                    VStack(alignment: .leading, spacing: 0) { Text(verbatim: g.title).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); if let d = g.at { Text(d, format: .dateTime.day().month(.wide).year()).type(.detail, digits: true).foregroundStyle(Color.muted) } }
                                    Spacer(minLength: 0); Text("Open").type(.headline).foregroundStyle(Color.brand)
                                }
                                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
                            }
                            .buttonStyle(PressStyle()); if g.id != shop.given.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
            } else if let t = shop.orders.trouble { TroubleCard(trouble: t) { Task { await shop.loadOrders() } } } else { WaitingRows() }
        }
        .refreshable { await shop.loadOrders() }.says(say)
        .task { await shop.loadOrders(); if model.isDemo, UserDefaults.standard.string(forKey: "screen") == "receipt", opened == nil { opened = shop.orders.value?.last } }
        .navigationDestination(item: $opened) { o in
            SmallPage(title: "Receipt", line: Text(verbatim: o.number)) { ReceiptBody(order: o) { payAgain(o) } leave: { opened = nil } }.onDisappear { Task { await shop.loadOrders() } }
        }
    }
    private func row(_ o: Order) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: o.lines.map(\.title).joined(separator: ", ")).type(.headline).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: Space.xs) { if let d = o.created { Text(d, format: .dateTime.day().month(.abbreviated).year()) }; Text(verbatim: "·"); Text(o.standing.name).foregroundStyle(o.standing.colour) }.type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0); Text(verbatim: o.money(o.total).text(locale)).type(.headline, digits: true).foregroundStyle(Color.ink).fixedSize()
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
    /// One thing: its page in the shop, with the price of today. Several: back into the cart, which says what costs something else now.
    private func payAgain(_ o: Order) {
        if o.lines.count == 1 { model.getIt(product: o.lines[0].product); return }
        Task { do { let left = try await model.shop.put(o.lines.map(\.product)); if left.count == o.lines.count, let w = left.first { say(w.why.words) } else { model.openCart() } } catch { say(error) } }
    }
}
