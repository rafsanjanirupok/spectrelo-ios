import SpectreloCore
import SwiftUI
import WebKit

/// A scan is made searchable: which languages and pages, the reading, and every page to look at before it is saved.
struct ScanPageReader: View {
    let file: OwnFile
    @Environment(AppModel.self) private var model
    @State private var desk: ScanDesk?
    var body: some View {
        ZStack { Color.paper.ignoresSafeArea(); if let desk { ScanWork(desk: desk) } }
            .onAppear { if desk == nil { desk = ScanDesk(file, app: model) } }
            .toolbarVisibility(.hidden, for: .tabBar)
    }
}

/// The engine works only while its page is on the screen: one point of it is.
struct EngineSpot: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

extension ScanTongue {
    var name: LocalizedStringResource { switch self { case .eng: "English"; case .ben: "Bangla"; case .ara: "Arabic" } }
}

private struct ScanWork: View {
    @Bindable var desk: ScanDesk
    @State private var isPart = false
    @State private var from = 1
    @State private var to = 1
    @State private var opens: Int?
    private var chosen: ClosedRange<Int> { isPart ? min(from, to)...max(from, to) : 1...max(1, desk.count) }

    var body: some View {
        SmallPage(title: "Make searchable", line: Text("The words of the pages are read on this phone. Only pages you looked at and save go to your account.")) {
            switch desk.step {
            case .opening: ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            case .locked(let wrong): PasswordPart(wasWrong: wrong) { p in await desk.open(p) }
            case .stopped: if let t = desk.trouble { VStack(spacing: Space.m) { Text(t).type(.body).foregroundStyle(Color.ink); Button { Task { await desk.open() } } label: { Text("Try again") }.buttonStyle(MainButton()) }.card() }
            case .reading: reading
            case .choosing: if !desk.wanted.isEmpty, !desk.left.isEmpty { waiting } else { choosing }
            }
            if desk.step != .stopped, let t = desk.trouble { Text(t).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("scan-trouble") }
            if desk.step == .choosing || desk.step == .reading { list }
        }
        .background { EngineSpot(web: desk.engine.web).frame(width: 1, height: 1).opacity(0.02).accessibilityHidden(true) }
        .foot {
            if let s = desk.saving { VStack(spacing: Space.s) { ProgressLine(part: Double(s.done) / Double(max(1, s.of))); Text("Saving \(s.done) of \(s.of)").type(.detail, digits: true).foregroundStyle(Color.ink) }.card() }
            else if !desk.toSave.isEmpty { Button { Task { await desk.save() } } label: { Text("Save \(desk.toSave.count) pages") }.buttonStyle(MainButton()).accessibilityIdentifier("scan-save") }
        }
        .navigationDestination(item: $opens) { n in ScanLook(desk: desk, page: n) }
        .task { if desk.step == .opening { await desk.open(); to = max(1, desk.count) } }
        .onDisappear { if opens == nil { desk.close() } }
        .sensoryFeedback(.success, trigger: desk.saved.count) { a, b in b > a }
    }

    private var choosing: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Languages in the pages").type(.headline).foregroundStyle(Color.ink)
            FlowRow(spacing: Space.s) { ForEach(ScanTongue.allCases, id: \.self) { t in Choice(text: Text(t.name), isOn: desk.tongues.contains(t)) { if desk.tongues.remove(t) == nil { desk.tongues.insert(t) } }.accessibilityIdentifier("tongue-\(t.rawValue)") } }
            Text("Choose every language you see. More languages make the reading slower.").type(.detail).foregroundStyle(Color.muted)
            Text("Pages").type(.headline).foregroundStyle(Color.ink)
            FlowRow(spacing: Space.s) { Choice(text: Text("All \(desk.count) pages"), isOn: !isPart) { isPart = false }; Choice(text: Text("Some of them"), isOn: isPart) { isPart = true }.accessibilityIdentifier("scan-part") }
            if isPart {
                Stepper(value: $from, in: 1...max(1, desk.count)) { Text("From page \(from)").type(.body, digits: true).foregroundStyle(Color.ink) }
                Stepper(value: $to, in: 1...max(1, desk.count)) { Text("To page \(to)").type(.body, digits: true).foregroundStyle(Color.ink) }
            }
            Text("Pages that have words already are passed over.").type(.detail).foregroundStyle(Color.muted)
            Button { desk.begin(chosen) } label: { Text("Read the pages") }.buttonStyle(MainButton()).disabled(desk.tongues.isEmpty || desk.count == 0).accessibilityIdentifier("scan-begin")
        }
        .card()
    }
    private var reading: some View {
        let all = desk.wanted.filter { !desk.printed.contains($0) }.count, done = all - desk.left.count
        return VStack(alignment: .leading, spacing: Space.m) {
            Group { if let n = desk.now { Text("Reading page \(n)") } else { Text("Getting ready") } }.type(.headline, digits: true).foregroundStyle(Color.ink)
            ProgressLine(part: Double(done) / Double(max(1, all)))
            Text("\(done) of \(all) pages read").type(.detail, digits: true).foregroundStyle(Color.muted)
            Text("Keep this page open while it reads. Pages already read stay on this phone.").type(.detail).foregroundStyle(Color.muted)
            Button { desk.pause() } label: { Text("Pause") }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier("scan-pause")
        }
        .card()
    }
    private var waiting: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("\(desk.left.count) pages are still to be read").type(.headline, digits: true).foregroundStyle(Color.ink)
            Button { desk.go() } label: { Text("Go on") }.buttonStyle(MainButton()).accessibilityIdentifier("scan-go-on")
        }
        .card()
    }

    @ViewBuilder private var list: some View {
        let there = Set(desk.pages.map(\.page)), all = there.union(desk.saved).sorted()
        if !all.isEmpty {
            SectionTitle(title: "Pages read", trailing: Text("\(desk.saved.count) of \(desk.count) saved"))
            Text("Look at each page, correct what is wrong, then save.").type(.detail).foregroundStyle(Color.muted)
            LazyVStack(spacing: 0) {
                ForEach(all, id: \.self) { n in
                    let p = desk.pages.first { $0.page == n }
                    Button { Task { await desk.bring(n); if desk.pages.contains(where: { $0.page == n }) { opens = n } } } label: {
                        HStack(spacing: Space.m) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Page \(n)").type(.headline, digits: true).foregroundStyle(Color.ink)
                                state(p).type(.detail, digits: true).foregroundStyle(Color.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if p?.isSaved ?? true { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.right) } else if p?.isChecked == true { Image(systemName: "checkmark.circle").foregroundStyle(Color.brand) } else { Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted) }
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("scan-page-\(n)")
                    if n != all.last { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
    }
    private func state(_ p: ScanPage?) -> Text {
        guard let p, !p.isSaved else { return Text("Saved in your account") }
        if p.isChecked { return Text("Looked at, not saved yet") }
        if p.text.isEmpty { return Text("No words found") }
        return p.doubts.isEmpty ? Text("To look at") : Text("\(p.doubts.count) words to check")
    }
}

/// One page: its picture above, its words below, and the words the engine was unsure of.
private struct ScanLook: View {
    let desk: ScanDesk
    @State var page: Int
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var picked: TextSelection?
    @State private var shows: ScanPage.Doubt?
    @State private var image: UIImage?
    @State private var asks = false
    @FocusState private var types: Bool
    private var it: ScanPage? { desk.pages.first { $0.page == page } }
    private var next: Int? { desk.pages.first { $0.page > page && !$0.isChecked }?.page ?? desk.pages.first { !$0.isChecked && $0.page != page }?.page }

    var body: some View {
        VStack(spacing: Space.m) {
            if !types || shows != nil { picture }
            if let d = it?.doubts, !d.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: Space.s) { ForEach(Array(d.enumerated()), id: \.offset) { i, w in Choice(text: Text(verbatim: w.word), isOn: shows == w) { show(w) }.accessibilityIdentifier("scan-doubt-\(i)") } }.padding(.horizontal, Space.page)
                }
                .scrollIndicators(.hidden).accessibilityElement(children: .contain).accessibilityLabel(Text("Words to check"))
            }
            TextEditor(text: $text, selection: $picked).type(.body).foregroundStyle(Color.ink).scrollContentBackground(.hidden).focused($types).padding(Space.s).background(Color.card, in: .rect(cornerRadius: Size.inner))
                .overlay(alignment: .topLeading) { if text.isEmpty { Text("No words found. Type them here, or keep the page empty.").type(.body).foregroundStyle(Color.muted).padding(Space.l).allowsHitTesting(false) } }
                .padding(.horizontal, Space.page).accessibilityLabel(Text("Words of page \(page)")).accessibilityIdentifier("scan-text")
        }
        .background(Color.paper).navigationTitle(Text("Page \(page)")).navigationBarTitleDisplayMode(.inline)
        .foot { Button { good() } label: { Text(next == nil ? "This is right" : "This is right, next page") }.buttonStyle(MainButton()).disabled(text.count > ScanPage.longest).accessibilityIdentifier("scan-right") }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Remove the words of this page", systemImage: "trash", role: .destructive) { asks = true }.accessibilityIdentifier("scan-remove") } }
        .confirmationDialog(Text("Remove the words of this page?"), isPresented: $asks, titleVisibility: .visible) { Button("Remove", role: .destructive) { let n = page; Task { await desk.remove(n); dismiss() } } } message: { Text("Your file stays as it is. The page can be read again.") }
        .task(id: page) {
            text = it?.text ?? ""; shows = nil; picked = nil; image = nil
            image = try? await desk.reader.store?.picture(page, 1200, .light)
        }
        .onDisappear { desk.draft(page, text) }
    }
    private var picture: some View {
        GeometryReader { g in
            let high = g.size.width * desk.reader.shape
            ScrollViewReader { roll in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        if let image { Image(uiImage: image).resizable() } else { Color.white }
                        if let s = shows?.place { RoundedRectangle(cornerRadius: 4).fill(Color.yellow.opacity(0.35)).stroke(Color.brand, lineWidth: 2).frame(width: s.width * g.size.width + 8, height: s.height * high + 8).offset(x: s.minX * g.size.width - 4, y: s.minY * high - 4) }
                        VStack(spacing: 0) { ForEach(0..<20, id: \.self) { Color.clear.id($0) } }.allowsHitTesting(false)
                    }
                    .frame(width: g.size.width, height: high)
                }
                .onChange(of: shows) { _, d in if let d { withAnimation(Motion.settle) { roll.scrollTo(min(19, Int(d.place.midY * 20)), anchor: .center) } } }
            }
        }
        .frame(maxHeight: types ? 160 : .infinity).clipShape(.rect(cornerRadius: Size.inner)).padding(.horizontal, Space.page).accessibilityElement().accessibilityLabel(Text("Page \(page)")).accessibilityAddTraits(.isImage)
    }
    /// The same word may stand on the page several times: the one in the same order is taken.
    private func show(_ w: ScanPage.Doubt) {
        shows = w; var from = text.startIndex, at: Range<String.Index>?
        for d in it?.doubts ?? [] where d.word == w.word { guard let r = text.range(of: w.word, range: from..<text.endIndex) else { break }; at = r; from = r.upperBound; if d == w { break } }
        if let at { picked = TextSelection(range: at); types = true }
    }
    private func good() { let n = next; desk.check(page, text); types = false; if let n { withAnimation(Motion.quick) { page = n } } else { dismiss() } }
}
