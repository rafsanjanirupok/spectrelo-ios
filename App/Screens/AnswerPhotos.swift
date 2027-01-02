import PhotosUI
import SpectreloCore
import SwiftUI

/// The photographed pages of one written answer: take or choose them, see each arrive, put them in order, take one out.
struct AnswerPhotos: View {
    let pages: AnswerPages, question: String, isFixed: Bool
    let load: (AnswerPage) async -> UIImage?
    @State private var scans = false
    @State private var chooses = false
    @State private var chosen: [PhotosPickerItem] = []
    @State private var isReading = false
    @State private var shown: AnswerPages.Page?
    @State private var note: LocalizedStringResource?

    var body: some View {
        let mine = pages.pages(of: question), waits = mine.count { [.waiting, .sending, .again].contains($0.state) }, room = pages.room(in: question)
        VStack(alignment: .leading, spacing: Space.s) {
            if !mine.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: Space.s) {
                        ForEach(Array(mine.enumerated()), id: \.element.id) { i, p in
                            Button { shown = p } label: { PageThumb(page: p, number: i + 1, pages: pages, load: load) }.buttonStyle(PressStyle()).accessibilityIdentifier("page-\(question)-\(i)")
                        }
                    }
                }
                .scrollIndicators(.hidden).animation(Motion.settle, value: mine.map(\.id))
            }
            Group {
                if mine.contains(where: { $0.state == .again }) { Text("No connection. The photos wait on this phone, and the app keeps trying.") }
                else if waits > 0 { Text("Sending \(waits) pages") } else if mine.contains(where: { if case .refused = $0.state { true } else { false } }) { Text("A photo was not accepted. Open it, remove it and add it again.") }
                else if !mine.isEmpty { Text("\(mine.count) pages sent") }
            }
            .type(.detail, digits: true).foregroundStyle(Color.muted).contentTransition(.opacity).animation(Motion.quick, value: waits).accessibilityIdentifier("pages-\(question)")
            if let note { Text(note).type(.detail).foregroundStyle(Color.wrong) }
            if !isFixed {
                HStack(spacing: Space.s) {
                    if PageScanner.isHere { way("Photograph pages", "doc.viewfinder", "scan") { scans = true } }
                    way("Choose photos", "photo.on.rectangle", "choose") { if UserDefaults.standard.string(forKey: "camera") == "made-up" { add([MadeUpPaper.page(mine.count), MadeUpPaper.page(mine.count + 1)]) } else { chooses = true } }
                    if isReading { ProgressView() }
                }
                .disabled(room == 0 || isReading)
                if room == 0, !pages.isClosed { Text("No more photos fit here. Remove one to add another.").type(.detail).foregroundStyle(Color.muted) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fullScreenCover(isPresented: $scans) { PageScanner { read($0) }.ignoresSafeArea() }
        .photosPicker(isPresented: $chooses, selection: $chosen, maxSelectionCount: max(1, room), selectionBehavior: .ordered, matching: .images)
        .onChange(of: chosen) { _, c in guard !c.isEmpty else { return }; chosen = []; isReading = true; Task { let all = await Pages.pictures(c); if all.count < c.count { note = "A photo could not be read. Choose another one." }; read(all) } }
        .fullScreenCover(item: $shown) { p in PageViewer(pages: pages, question: question, first: p.id, isFixed: isFixed, load: load) }
        .sensoryFeedback(.selection, trigger: mine.count)
    }
    private func way(_ words: LocalizedStringResource, _ symbol: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button { note = nil; act() } label: { Label { Text(words) } icon: { Image(systemName: symbol) }.type(.headline).foregroundStyle(Color.brand).padding(.horizontal, Space.m).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect) }
            .buttonStyle(PressStyle()).accessibilityIdentifier("\(id)-\(question)")
    }
    private func read(_ all: [UIImage]) { isReading = true; Task { let d = await Pages.jpegs(all); isReading = false; add(d) } }
    private func add(_ d: [Data]) { withAnimation(Motion.settle) { if pages.add(d, to: question) > 0 { note = "An answer can have up to 8 photos, so not all of them were added." } } }
}

/// Pages of an answer that is handed in.
struct AnswerPageRow: View {
    let pages: [AnswerPage]
    let load: (AnswerPage) async -> UIImage?
    @State private var shown: AnswerPages.Page?
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.s) {
                ForEach(Array(pages.enumerated()), id: \.element.id) { i, p in
                    let page = AnswerPages.Page(id: p.clientID, question: "", state: .sent, page: p)
                    Button { shown = page } label: { PageThumb(page: page, number: i + 1, pages: nil, load: load) }.buttonStyle(PressStyle())
                }
            }
        }
        .scrollIndicators(.hidden)
        .fullScreenCover(item: $shown) { p in PageViewer(fixed: pages, first: p.id, load: load) }
    }
}

private struct PageThumb: View {
    let page: AnswerPages.Page, number: Int, pages: AnswerPages?
    let load: (AnswerPage) async -> UIImage?
    @State private var image: UIImage?
    var body: some View {
        RoundedRectangle(cornerRadius: Space.s).fill(.white).frame(width: 84, height: 112)
            .overlay { if page.page?.isRemoved == true { Text("Removed").type(.caption).foregroundStyle(Color.night) } else if let image { Image(uiImage: image).resizable().scaledToFill() } else { ProgressView().tint(Color.night) } }
            .clipShape(.rect(cornerRadius: Space.s))
            .overlay(alignment: .bottomLeading) { Text(number, format: .number).type(.caption, digits: true).foregroundStyle(Color.night).padding(.horizontal, Space.s).background(.white.opacity(0.9), in: .capsule).padding(Space.xs) }
            .overlay(alignment: .topTrailing) { sign.font(.footnote.bold()).padding(Space.xs).background(.white.opacity(0.9), in: .circle).padding(Space.xs) }
            .contentShape(.rect).accessibilityElement(children: .ignore).accessibilityLabel(Text("Page \(number)")).accessibilityValue(says)
            .task(id: page.id) { image = await Self.small(page, pages, load) }
    }
    @ViewBuilder private var sign: some View {
        switch page.state {
        case .waiting, .sending: ProgressView().controlSize(.mini).tint(Color.night)
        case .again: Image(systemName: "wifi.slash").foregroundStyle(Color.night)
        case .refused: Image(systemName: "exclamationmark").foregroundStyle(Color.red)
        case .sent: if pages != nil { Image(systemName: "checkmark").foregroundStyle(Color.night) }
        }
    }
    private var says: Text { switch page.state { case .waiting, .sending: Text("Sending"); case .again: Text("Not sent"); case .refused: Text("Not accepted"); case .sent: Text("Sent") } }
    static func small(_ p: AnswerPages.Page, _ pages: AnswerPages?, _ load: (AnswerPage) async -> UIImage?) async -> UIImage? {
        if let d = pages?.picture(p), let i = UIImage(data: d) { return await i.byPreparingThumbnail(ofSize: CGSize(width: 252, height: 252 * i.size.height / max(1, i.size.width))) }
        guard let there = p.page, !there.isRemoved else { return nil }; return await load(there)
    }
}

/// One page large, with what can be done with it.
private struct PageViewer: View {
    let question: String, isFixed: Bool, first: String
    let load: (AnswerPage) async -> UIImage?
    private let pages: AnswerPages?, given: [AnswerPages.Page]
    @Environment(\.dismiss) private var dismiss
    @State private var at: String?
    @State private var asks = false
    init(pages: AnswerPages, question: String, first: String, isFixed: Bool, load: @escaping (AnswerPage) async -> UIImage?) { self.pages = pages; self.question = question; self.first = first; self.isFixed = isFixed; self.load = load; given = [] }
    init(fixed: [AnswerPage], first: String, load: @escaping (AnswerPage) async -> UIImage?) { pages = nil; question = ""; isFixed = true; self.first = first; self.load = load; given = fixed.map { .init(id: $0.clientID, question: "", state: .sent, page: $0) } }
    private var all: [AnswerPages.Page] { pages?.pages(of: question) ?? given }
    var body: some View {
        let all = all, i = all.firstIndex { $0.id == at ?? first } ?? 0
        NavigationStack {
            ZStack { if all.indices.contains(i) { Large(page: all[i], pages: pages, load: load).id(all[i].id) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
                .safeAreaInset(edge: .bottom) {
                    if all.indices.contains(i) { VStack(spacing: Space.s) {
                        if case .refused(let why?) = all[i].state { Text(verbatim: why).type(.detail).foregroundStyle(Color.wrong) }
                        if pages?.trouble != nil { Text("That did not work. Try again.").type(.detail).foregroundStyle(Color.wrong) }
                        HStack(spacing: 0) {
                            tool("chevron.backward", "Previous page", i > 0) { at = all[i - 1].id }
                            if !isFixed, all.count > 1 { tool("arrow.uturn.backward", "Move this page earlier", i > 0) { at = all[i].id; pages?.move(all[i].id, by: -1) } }
                            if !isFixed { tool("trash", "Remove this page", all[i].state != .sending) { asks = true } }
                            if !isFixed, all.count > 1 { tool("arrow.uturn.forward", "Move this page later", i < all.count - 1) { at = all[i].id; pages?.move(all[i].id, by: 1) } }
                            tool("chevron.forward", "Next page", i < all.count - 1) { at = all[i + 1].id }
                        }
                        .glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .padding(Space.m) }
                }
                .confirmationDialog("Remove this page?", isPresented: $asks, titleVisibility: .visible) {
                    Button("Remove this page", role: .destructive) { let id = all[i].id, next = all.count > 1 ? all[i == all.count - 1 ? i - 1 : i + 1].id : nil; Task { await pages?.remove(id); if pages?.trouble == nil { if let next { at = next } else { dismiss() } } } }
                }
                .navigationTitle(Text("Page \(i + 1) of \(max(1, all.count))")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("close-page") } }
        }
    }
    private func tool(_ symbol: String, _ words: LocalizedStringResource, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.quick) { act() } } label: { Image(systemName: symbol).font(.headline).foregroundStyle(Color.ink).opacity(on ? 1 : 0.3).frame(width: 56, height: Size.button).contentShape(.rect) }.buttonStyle(.plain).disabled(!on).accessibilityLabel(Text(words))
    }
    private struct Large: View {
        let page: AnswerPages.Page, pages: AnswerPages?
        let load: (AnswerPage) async -> UIImage?
        @State private var image: UIImage?
        @State private var failed = false
        var body: some View {
            ZStack {
                if page.page?.isRemoved == true { Text("This photo was removed after the time photos of answers are kept. The marks and comments stay.").type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(Space.page) }
                else if let image { PageZoom(image: image, shape: image.size.height / max(1, image.size.width), tapped: { _ in }, sharp: { _, _ in nil }) }
                else if failed { Button { Task { await go() } } label: { Label("Load the picture again", systemImage: "arrow.clockwise").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) } } else { ProgressView() }
            }
            .task { await go() }
        }
        private func go() async {
            failed = false
            if let d = pages?.picture(page) { image = UIImage(data: d) } else if let p = page.page, !p.isRemoved { image = await load(p); failed = image == nil && !Task.isCancelled }
        }
    }
}
