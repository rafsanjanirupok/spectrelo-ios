import SpectreloCore
import SwiftUI

/// Words of own files in one file, to take to NotebookLM or another tool. Nothing is sent from here.
struct PacketPage: View {
    @Environment(AppModel.self) private var model
    @State private var chosen: [SourcePacket.Choice] = []
    @State private var find = ""
    @State private var packet: SourcePacket?
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        let files = model.files, all = files.all ?? []
        ScrollViewReader { view in
            SmallPage(title: "Export for NotebookLM", line: Text("Put words of your files into one file, for NotebookLM or any tool you choose.")) {
                Label("You do this yourself: the app is not connected to any of these tools and sends them nothing. You decide where the file goes.", systemImage: "info.circle").type(.detail).foregroundStyle(Color.muted)
                SectionTitle(title: "1. Choose your files")
                if files.all == nil { if let t = files.trouble { TroubleCard(trouble: t) { Task { await files.load() } } } else { WaitingRows() } } else {
                    if !all.contains(where: \.hasText) { EmptyCard(symbol: "doc.text", words: "None of your files has words to take out yet. A scan has none until it was read.") }
                    if all.count > 5 { FindField(text: $find, name: "Find a file") }
                    ForEach(all.filter { $0.kind != .link && (find.isEmpty || $0.title.localizedStandardContains(find)) }.sorted { $0.hasText && !$1.hasText }) { row($0) }
                }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button { look(view) } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("See what goes in") } }.buttonStyle(MainButton()).disabled(isBusy || chosen.isEmpty).accessibilityIdentifier("packet-look")
                if let packet { PacketResult(packet: packet).id("packet-result") }
            }
        }
        .task { if files.all == nil { await files.load() } }
    }
    private func row(_ f: OwnFile) -> some View {
        let at = chosen.firstIndex { $0.file == f.id }, can = f.hasText && (at != nil || chosen.count < API.mostPacketFiles)
        return VStack(alignment: .leading, spacing: Space.s) {
            Button { withAnimation(Motion.quick) { packet = nil; if let at { chosen.remove(at: at) } else { chosen.append(.init(f.id)) } } } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: at == nil ? "square" : "checkmark.square.fill").font(.title3).foregroundStyle(at == nil ? Color.muted : .brand)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: f.title).type(.headline).foregroundStyle(Color.ink).lineLimit(2)
                        (f.hasText ? f.pages.map { Text("Pages: \($0)") } ?? Text("With words") : Text("No words to take out")).type(.detail, digits: true).foregroundStyle(Color.muted)
                    }
                    .multilineTextAlignment(.leading); Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle()).disabled(!can).accessibilityAddTraits(at == nil ? [] : .isSelected).accessibilityIdentifier("packet-\(f.id)")
            if at != nil {
                HStack(spacing: Space.s) { PlanField(name: "From page", limit: 5, text: part(f.id, \.from), isNumber: true); PlanField(name: "To page", limit: 5, text: part(f.id, \.to), isNumber: true) }
                Text("Leave both empty for the whole file.").type(.caption).foregroundStyle(Color.muted)
            }
        }
        .card(Space.m).opacity(f.hasText ? 1 : 0.6)
    }
    private func part(_ id: String, _ k: WritableKeyPath<SourcePacket.Choice, String> & Sendable) -> Binding<String> {
        Binding { chosen.first { $0.file == id }?[keyPath: k] ?? "" } set: { v in if let i = chosen.firstIndex(where: { $0.file == id }) { chosen[i][keyPath: k] = v; packet = nil } }
    }
    private func look(_ view: ScrollViewProxy) {
        isBusy = true; trouble = nil; let c = chosen
        Task {
            do { let p = try await PracticeModel.shared.ask { try await $0.packet(c, token: $1) }; if c == chosen { packet = p; try? await Task.sleep(for: .milliseconds(100)); withAnimation(Motion.settle) { view.scrollTo("packet-result", anchor: .top) } } } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

private struct PacketResult: View {
    let packet: SourcePacket
    @Environment(AppModel.self) private var model
    @State private var files: [URL] = []
    @State private var tool = ""
    @State private var title = ""
    @State private var answer = ""
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var say = Say()
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "2. Check exactly what is in it")
            Text("Letters in all: \(packet.count)").type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("packet-count")
            if packet.isLarge { warn("This is a lot of text. Many tools take less at a time. If it is refused, take fewer pages.") }
            if packet.isCut { warn("The limit of \(packet.most) letters was reached, so the last pages were left out.") }
            LazyVStack(alignment: .leading, spacing: Space.m) { ForEach(packet.items) { item($0) } }
            if packet.count > 0 {
                SectionTitle(title: "3. Take the file with you")
                ForEach(files, id: \.self) { u in
                    ShareLink(item: u) { Label { Text(name(u.pathExtension)) } icon: { Image(systemName: "square.and.arrow.up") } }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("packet-file-\(u.pathExtension)")
                }
                Button { UIPasteboard.general.string = packet.written(markdown: false, labels, on: day(.long)); say("Copied") } label: { Label("Copy the words", systemImage: "doc.on.doc") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("packet-copy")
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("How to use it in NotebookLM").type(.headline).foregroundStyle(Color.ink)
                    Text("1. Save the file, or copy the words."); Text("2. Open NotebookLM and make a notebook."); Text("3. Add the file as a source, or paste the words."); Text("4. Ask there, and check the answers against your own pages.")
                    if let u = URL(string: "https://notebooklm.google.com/") { Link(destination: u) { Label("Open NotebookLM", systemImage: "arrow.up.right").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap) }.accessibilityHint(Text("Opens outside the app")) }
                }
                .type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).card()
            }
            SectionTitle(title: "4. Bring an answer back (optional)")
            Text("It becomes a note that says it came from another tool and was not checked.").type(.detail).foregroundStyle(Color.muted)
            PlanField(name: "Name of the tool", limit: 80, text: $tool).accessibilityIdentifier("packet-tool")
            PlanField(name: "Title of the note (optional)", limit: 160, text: $title)
            PracticeText(title: "The answer", text: Binding { answer } set: { answer = String($0.prefix(100_000)) }, lines: 4...12).accessibilityIdentifier("packet-answer")
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            Button { keep() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save as a note") } }.buttonStyle(MainButton()).disabled(isBusy || blank(tool) || blank(answer)).accessibilityIdentifier("packet-keep")
        }
        .says(say)
        .task(id: packet.count) { files = make() }
    }
    private func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func name(_ ending: String) -> LocalizedStringResource { switch ending { case "md": "Save or share Markdown (.md)"; case "txt": "Save or share plain text (.txt)"; default: "Save or share a PDF" } }
    private func warn(_ words: LocalizedStringResource) -> some View { Label { Text(words) } icon: { Image(systemName: "exclamationmark.triangle") }.type(.detail).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).card(Space.m) }
    private func item(_ i: SourcePacket.Item) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(verbatim: i.title).type(.headline).foregroundStyle(Color.ink)
            Text(verbatim: [i.author, i.licence ?? labels.noLicence].compactMap { $0 }.joined(separator: " · ")).type(.detail).foregroundStyle(Color.muted)
            if i.isPersonal { Text("For your own study only. Its licence may not allow copies for others, so keep the file to yourself.").type(.detail).foregroundStyle(Color.ink) }
            if i.pages.isEmpty { Text("The chosen pages have no words.").type(.detail).foregroundStyle(Color.muted) }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(i.pages) { p in
                    DisclosureGroup { (p.text.isEmpty ? Text("No words on this page") : Text(verbatim: p.text)).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) } label: {
                        HStack { (p.title.map { Text(verbatim: $0) } ?? Text("Page \(p.page)")).lineLimit(1); Spacer(minLength: Space.s); Text("Letters: \(p.count)").foregroundStyle(Color.muted) }.type(.detail, digits: true).foregroundStyle(Color.ink).frame(minHeight: Size.tap)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }
    private var labels: SourcePacket.Labels {
        func w(_ r: LocalizedStringResource) -> String { var r = r; r.locale = model.language.locale; return String(localized: r) }
        return .init(title: w("Export for NotebookLM"), made: w("Made with Spectrelo."), exported: w("Made on"), author: w("Writer"), licence: w("Licence"), version: w("Version of the file"), pages: w("Pages"), page: w("Page"), personal: w("For personal use only"), noLicence: w("No licence is written down"), empty: w("No words on this page"))
    }
    private func day(_ s: Date.FormatStyle.DateStyle) -> String { Date.now.formatted(Date.FormatStyle(date: s, time: .omitted, locale: model.language.locale)) }
    private func make() -> [URL] {
        guard packet.count > 0 else { return [] }
        let on = PlanDate.text(.now), folder = URL.temporaryDirectory, md = packet.written(markdown: true, labels, on: day(.long)), txt = packet.written(markdown: false, labels, on: day(.long))
        return [("md", Data(md.utf8)), ("txt", Data(txt.utf8)), ("pdf", pdf(txt))].compactMap { ending, data in let u = folder.appending(path: packet.name(ending, on: on)); return (try? data.write(to: u, options: .atomic)) == nil ? nil : u }
    }
    private func pdf(_ words: String) -> Data {
        let line = NSMutableParagraphStyle(); line.baseWritingDirection = .natural; line.alignment = .natural; line.paragraphSpacing = 4
        let text = NSAttributedString(string: words, attributes: [.font: TypeStyle.font(11, "Regular"), .paragraphStyle: line, .foregroundColor: UIColor.black]), press = UIPrintPageRenderer(), page = CGRect(x: 0, y: 0, width: 595, height: 842)
        press.addPrintFormatter(UISimpleTextPrintFormatter(attributedText: text), startingAtPageAt: 0)
        press.setValue(page, forKey: "paperRect"); press.setValue(page.insetBy(dx: 48, dy: 48), forKey: "printableRect")
        return UIGraphicsPDFRenderer(bounds: page).pdfData { c in for i in 0..<press.numberOfPages { c.beginPage(); press.drawPage(at: i, in: page) } }
    }
    private func keep() {
        isBusy = true; trouble = nil; let a = answer, t = tool.trimmingCharacters(in: .whitespacesAndNewlines), n = title.trimmingCharacters(in: .whitespacesAndNewlines), f = packet.items.first?.id
        Task { do { try await PracticeModel.shared.ask { try await $0.keep(answer: a, of: t, title: n, file: f, token: $1) }; answer = ""; title = ""; say("Saved in your notes") } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}
