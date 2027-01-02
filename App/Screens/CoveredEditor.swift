import SpectreloCore
import SwiftUI
import Vision

/// What the editor starts with: nothing, a picture, or a set that is there already.
struct CoveredStart: Identifiable { let id = UUID(); var set: String?; var picture: ExamPicture? }

/// A picture, a cover over each label, and the answer under every cover.
struct CoveredEditor: View {
    private enum Tool: Hashable { case box, oval, move }
    private enum Found: Equatable { case reading, nothing, labels([LabelCover]) }
    let start: CoveredStart, saved: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CoveredDraft?
    @State private var given: CoveredDraft?
    @State private var tool = Tool.box
    @State private var picks = false
    @State private var asks = false
    @State private var asksTrash = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var found: Found?
    @State private var kept: Set<String> = []
    @State private var tag = ""
    @State private var engine: ScanEngine?
    @FocusState private var writes: String?
    private var isChanged: Bool { draft != nil && draft?.withoutChoice != given?.withoutChoice }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if draft != nil { form(Binding { draft ?? CoveredDraft(prompt: "", course: nil) } set: { draft = $0 }) } else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else { WaitingRows() }
                }
                .disabled(isBusy).page()
            }
            .scrollDismissesKeyboard(.interactively).softEdges().background(Color.paper).navigationTitle(Text("Covered labels")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { if isChanged { asks = true } else { dismiss() } } label: { Image(systemName: "xmark") }.disabled(isBusy).accessibilityLabel(Text("Close")).accessibilityIdentifier("cover-close")
                        .confirmationDialog(Text("Throw away what you wrote?"), isPresented: $asks, titleVisibility: .visible) { Button("Throw it away", role: .destructive) { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button { send() } label: { if isBusy { ProgressView() } else { Text("Save") } }.disabled(isBusy || draft?.fault != nil || !isChanged).accessibilityIdentifier("cover-save") }
            }
        }
        .background { if let engine { EngineSpot(web: engine.web).frame(width: 1, height: 1).opacity(0.02).accessibilityHidden(true) } }
        .task { await load() }
        .onDisappear { engine?.stop() }
        .task(id: draft?.course) { await PracticeModel.shared.loadTopics(of: draft?.course) }
        .interactiveDismissDisabled(isBusy || isChanged)
        .sheet(isPresented: $picks) { PicturePickSheet { p in draft?.picture = p; found = nil } }
    }

    @ViewBuilder private func form(_ d: Binding<CoveredDraft>) -> some View {
        Text("Draw a cover over each label. Every cover becomes a question of its own.").type(.body).foregroundStyle(Color.muted)
        if let p = d.wrappedValue.picture {
            tools(d)
            CoverCanvas(picture: p, draft: d, pen: tool == .oval ? .oval : tool == .box ? .box : .move, hints: hints) { new in writes = new }
                .id(p.id)
            Text(tool == .move ? "Drag the picture to move it. Two fingers make it larger." : "Draw over a label. Tap a cover to choose it, drag it to move it, and pull a corner to change its size.").type(.detail).foregroundStyle(Color.muted)
            HStack(spacing: Space.s) {
                Button { read(p, d.wrappedValue.covers) } label: { if found == .reading { ProgressView() } else { Label("Find the labels", systemImage: "text.viewfinder") } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(found == .reading || d.wrappedValue.room == 0).accessibilityIdentifier("cover-find")
                Button { picks = true } label: { Text("Other picture") }.buttonStyle(MainButton(fill: .card, text: .ink))
            }
            suggestions(d)
            list(d)
            VStack(alignment: .leading, spacing: Space.s) {
                Text("While you practise").type(.headline).foregroundStyle(Color.ink)
                Picker(selection: d.hidesAll) { Text("Cover one").tag(false); Text("Cover all").tag(true) } label: { Text("While you practise") }.pickerStyle(.segmented).accessibilityIdentifier("cover-mode")
                Text(d.wrappedValue.hidesAll ? "Every label is covered, and one of them is asked. Harder." : "Only the asked label is covered. The others stay as hints.").type(.detail).foregroundStyle(Color.muted)
            }
            PlanField(name: "Question, shown above the picture", limit: CoveredDraft.mostPrompt, text: d.prompt).accessibilityIdentifier("cover-prompt")
            if d.wrappedValue.id == nil { PracticeCoursePick(course: Binding { d.wrappedValue.course } set: { d.wrappedValue.course = $0; d.wrappedValue.topic = nil }) }
            let topics = d.wrappedValue.course.flatMap { PracticeModel.shared.topics[$0] } ?? []
            if !topics.isEmpty { PlanLine(name: "Chapter") { Picker(selection: d.topic) { Text("No chapter").tag(String?.none); ForEach(topics, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter") } } }
            PracticeText(title: "Explanation (optional)", text: d.explanation, lines: 1...8)
            tags(d)
            if d.wrappedValue.id != nil {
                Text("Your earlier answers stay with the version you saw. The question of a cover you take away is put away, not deleted.").type(.detail).foregroundStyle(Color.muted)
                Button { asksTrash = true } label: { Text("Move all its questions to the trash").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }
                    .confirmationDialog(Text("Move all questions of this picture to the trash?"), isPresented: $asksTrash, titleVisibility: .visible) { Button("Move to the trash", role: .destructive) { trash() } }
            }
            if isChanged, let f = d.wrappedValue.fault { words(f).type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("cover-fault") }
        } else {
            EmptyCard(symbol: "photo.badge.plus", words: "Start with a picture that has labels, for example a map or a drawing.")
            Button { picks = true } label: { Text("Choose a picture") }.buttonStyle(MainButton()).accessibilityIdentifier("cover-picture")
        }
        if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
    }
    private func tools(_ d: Binding<CoveredDraft>) -> some View {
        HStack(spacing: Space.s) {
            Picker(selection: $tool) { Text("Box").tag(Tool.box); Text("Oval").tag(Tool.oval); Text("Move").tag(Tool.move) } label: { Text("Tool") }.pickerStyle(.segmented)
            step("arrow.uturn.backward", "Undo", d.wrappedValue.canUndo) { d.wrappedValue.undo() }
            step("arrow.uturn.forward", "Redo", d.wrappedValue.canRedo) { d.wrappedValue.redo() }
        }
    }
    private func step(_ symbol: String, _ name: LocalizedStringResource, _ can: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).foregroundStyle(can ? Color.brand : .muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.disabled(!can).accessibilityLabel(Text(name))
    }
    private func list(_ d: Binding<CoveredDraft>) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("Covers: \(d.wrappedValue.covers.count)").type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("cover-count"); Spacer(minLength: 0)
                Button { writes = d.wrappedValue.add(x: 0.4, y: 0.45, w: 0.2, h: 0.08, isRound: tool == .oval) } label: { Label("Add a cover", systemImage: "plus").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.disabled(d.wrappedValue.room == 0).accessibilityIdentifier("cover-add")
            }
            ForEach(Array(d.wrappedValue.covers.enumerated()), id: \.element.id) { i, c in row(d, c, i + 1) }
        }
    }
    private func row(_ d: Binding<CoveredDraft>, _ c: LabelCover, _ n: Int) -> some View {
        let isChosen = d.wrappedValue.chosen == c.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s) {
                Text(n, format: .number).type(.caption, digits: true).foregroundStyle(isChosen ? Color.onBrand : .ink).frame(minWidth: 26, minHeight: 26).background(isChosen ? Color.brand : .track, in: .circle).accessibilityHidden(true)
                TextField(text: Binding { d.wrappedValue.covers.first { $0.id == c.id }?.label ?? "" } set: { t in if var new = d.wrappedValue.covers.first(where: { $0.id == c.id }) { new.label = String(t.prefix(CoveredDraft.mostLabel)); d.wrappedValue.put(new) } }) { Text("Answer for cover \(n)") }
                    .type(.body).foregroundStyle(Color.ink).focused($writes, equals: c.id).submitLabel(.done).accessibilityIdentifier("cover-label-\(n)")
                Button { withAnimation(Motion.quick) { d.wrappedValue.remove(c.id) } } label: { Image(systemName: "minus.circle").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("Take away cover \(n)"))
            }
            if d.wrappedValue.isTwice(c) { Text("Another cover has the same answer.").type(.caption).foregroundStyle(Color.wrong) }
            if isChosen {
                measure("From the left", c.x) { v in change(d, c, v) { $0.moved($1, 0) } }
                measure("From the top", c.y) { v in change(d, c, v) { $0.moved(0, $1) } }
                measure("Width", c.w) { v in change(d, c, v) { $0.resized(.bottomRight, $1, 0) } }
                measure("Height", c.h) { v in change(d, c, v) { $0.resized(.bottomRight, 0, $1) } }
            }
        }
        .padding(.leading, Space.m).padding(.vertical, Space.xs).background(Color.card, in: .rect(cornerRadius: Size.inner))
        .onChange(of: writes) { if writes == c.id { d.wrappedValue.chosen = c.id } }
    }
    private func measure(_ name: LocalizedStringResource, _ v: Double, _ act: @escaping (Double) -> Void) -> some View {
        Stepper { Text("\(Text(name)): \(Text(v, format: .percent.precision(.fractionLength(0))))").type(.detail, digits: true).foregroundStyle(Color.muted) } onIncrement: { act(0.01) } onDecrement: { act(-0.01) }.padding(.trailing, Space.m)
    }
    private func change(_ d: Binding<CoveredDraft>, _ c: LabelCover, _ by: Double, _ how: (LabelCover, Double) -> LabelCover) { d.wrappedValue.remember(); d.wrappedValue.put(how(c, by)) }
    private func tags(_ d: Binding<CoveredDraft>) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if !d.wrappedValue.tags.isEmpty {
                FlowRow(spacing: Space.s) {
                    ForEach(d.wrappedValue.tags, id: \.self) { t in
                        Button { d.wrappedValue.tags.removeAll { $0 == t } } label: { HStack(spacing: Space.xs) { Text(verbatim: t); Image(systemName: "xmark").font(.caption) }.type(.detail).foregroundStyle(Color.ink).padding(.horizontal, Space.m).frame(minHeight: Size.tap).background(Color.track, in: .capsule) }.accessibilityLabel(Text("Remove \(Text(verbatim: t))"))
                    }
                }
            }
            if d.wrappedValue.tags.count < CoveredDraft.mostTags {
                HStack(alignment: .bottom, spacing: Space.s) {
                    PlanField(name: "New tag", limit: 40, text: $tag)
                    Button { let t = tag.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty, !d.wrappedValue.tags.contains(t) { d.wrappedValue.tags.append(t) }; tag = "" } label: { Image(systemName: "plus").foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("Add the tag"))
                }
            }
        }
    }

    // MARK: Reading the labels on the phone

    private var hints: [LabelCover] { if case .labels(let l)? = found { l.filter { kept.contains($0.id) } } else { [] } }
    @ViewBuilder private func suggestions(_ d: Binding<CoveredDraft>) -> some View {
        switch found {
        case nil: Text("The phone reads the labels itself. The picture is not sent anywhere for this.").type(.detail).foregroundStyle(Color.muted)
        case .reading?: Text("Reading the picture").type(.detail).foregroundStyle(Color.muted)
        case .nothing?: Text("No labels were found. Draw the covers yourself.").type(.detail).foregroundStyle(Color.ink)
        case .labels(let all)?:
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Found on the picture").type(.headline).foregroundStyle(Color.ink)
                Text("Keep the ones you want. You can correct the words afterwards.").type(.detail).foregroundStyle(Color.muted)
                ForEach(all) { l in
                    Button { if !kept.insert(l.id).inserted { kept.remove(l.id) } } label: {
                        HStack(spacing: Space.m) { Image(systemName: kept.contains(l.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(kept.contains(l.id) ? Color.brand : .muted); Text(verbatim: l.label).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0) }.frame(minHeight: Size.tap).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle()).accessibilityAddTraits(kept.contains(l.id) ? .isSelected : [])
                }
                Button { d.wrappedValue.add(all.filter { kept.contains($0.id) }); found = nil } label: { Text("Cover these: \(kept.count)") }.buttonStyle(MainButton()).disabled(kept.isEmpty).accessibilityIdentifier("cover-these")
                Button { found = nil } label: { Text("Not now").type(.headline).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }
            }
            .card()
        }
    }
    private func read(_ p: ExamPicture, _ old: [LabelCover]) {
        found = .reading; writes = nil
        Task {
            guard let image = await model.exams.picture(p), let c = image.cgImage else { found = Found.nothing; return }
            let shape = Double(c.width) / Double(max(1, c.height))
            // Apple's reader does not know Bangla letters; the one for scans does.
            if model.language == .bangla, let words = try? await bangla(image) { show(LabelReader.labels(LabelReader.joined(words, shape: shape), shape: shape, besides: old)); return }
            var ask = RecognizeTextRequest(); ask.recognitionLevel = .accurate; ask.automaticallyDetectsLanguage = true
            let seen = (try? await ask.perform(on: c)) ?? [], words = seen.compactMap { o -> LabelReader.Word? in
                guard let t = o.topCandidates(1).first else { return nil }
                let b = o.boundingBox.cgRect // from the bottom left corner
                return .init(text: t.string, sureness: Double(t.confidence), x: b.minX, y: 1 - b.maxY, w: b.width, h: b.height)
            }
            show(LabelReader.labels(words, shape: shape, besides: old))
        }
    }
    private func show(_ all: [LabelCover]) { kept = Set(all.prefix(draft?.room ?? 0).map(\.id)); withAnimation(Motion.settle) { found = all.isEmpty ? Found.nothing : .labels(all) } }
    private func bangla(_ image: UIImage) async throws -> [LabelReader.Word] {
        let e = engine ?? ScanEngine(); engine = e
        try await e.start([.eng, .ben]); defer { e.stop() }
        return try await e.words(on: ScanEngine.fit(image))
    }

    // MARK: Work

    private func words(_ f: CoveredDraft.Fault) -> Text {
        switch f {
        case .noPicture: Text("Choose a picture")
        case .noCovers: Text("Draw at least one cover over a label.")
        case .noLabel(let n): Text("Write the answer for cover \(n).")
        case .noPrompt: Text("Write the question.")
        case .noCourse: Text("Choose the subject the questions belong to.")
        }
    }
    private func load() async {
        guard draft == nil else { return }
        let practice = PracticeModel.shared; practice.follow(model); trouble = nil; await practice.loadCourses()
        if let id = start.set {
            do { let d = CoveredDraft(try await practice.ask { try await $0.coveredSet(id, token: $1) }); given = d; draft = d } catch { trouble = SignInTrouble(error, google: false) }
        } else {
            var r: LocalizedStringResource = "What is under the cover?"; r.locale = model.language.locale
            let d = CoveredDraft(prompt: String(localized: r), course: practice.inUse.count == 1 ? practice.inUse[0].id : nil); given = d
            var mine = d; mine.picture = start.picture; draft = mine
        }
    }
    private func send() {
        guard let d = draft, d.fault == nil else { return }
        isBusy = true; trouble = nil; writes = nil
        Task { do { _ = try await PracticeModel.shared.ask { try await $0.save(covered: d, token: $1) }; PracticeModel.shared.changed(); saved(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
    private func trash() {
        guard let id = draft?.id else { return }; isBusy = true; trouble = nil
        Task { do { try await PracticeModel.shared.ask { try await $0.delete(covered: id, token: $1) }; PracticeModel.shared.changed(); saved(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// The picture under the finger: draw, move and pull covers; two fingers make it larger.
private struct CoverCanvas: View {
    enum Pen { case box, oval, move }
    private enum Act { case draw, drag(LabelCover), pull(LabelCover, LabelCover.Corner), pan(CGSize), nothing }
    let picture: ExamPicture
    @Binding var draft: CoveredDraft
    let pen: Pen, hints: [LabelCover], drawn: (String) -> Void
    @Environment(AppModel.self) private var model
    @State private var image: UIImage?
    @State private var hasFailed = false
    @State private var act: Act?
    @State private var line: (a: CGPoint, b: CGPoint)?
    @State private var zoom: CGFloat = 1
    @State private var zoomedFrom: CGFloat?
    @State private var shift = CGSize.zero
    private var ratio: CGFloat { picture.width > 0 && picture.height > 0 ? picture.width / picture.height : 1.6 }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color.white
                if let image { Image(uiImage: image).resizable() } else if hasFailed { Button { Task { await load() } } label: { Label("Load the picture again", systemImage: "arrow.clockwise").type(.detail).foregroundStyle(Color.night).frame(maxWidth: .infinity, maxHeight: .infinity) } } else { ProgressView().tint(Color.night).frame(maxWidth: .infinity, maxHeight: .infinity) }
                ForEach(hints) { h in Rectangle().stroke(Color.brand, style: .init(lineWidth: 2 / zoom, dash: [5 / zoom])).frame(width: h.w * g.size.width, height: h.h * g.size.height).offset(x: h.x * g.size.width, y: h.y * g.size.height) }
                ForEach(Array(draft.covers.enumerated()), id: \.element.id) { i, c in cover(c, i + 1, g.size) }
                if let line, let r = LabelCover.drawn(from: part(line.a, g.size), to: part(line.b, g.size)) {
                    Group { if pen == .oval { Ellipse().fill(Color.brand.opacity(0.45)) } else { Rectangle().fill(Color.brand.opacity(0.45)) } }.frame(width: r.w * g.size.width, height: r.h * g.size.height).offset(x: r.x * g.size.width, y: r.y * g.size.height)
                }
            }
            .frame(width: g.size.width, height: g.size.height).scaleEffect(zoom, anchor: .topLeading).offset(shift)
            .contentShape(.rect)
            .highPriorityGesture(finger(g.size), including: image == nil ? .subviews : .all)
            .simultaneousGesture(pinch(g.size))
        }
        .aspectRatio(ratio, contentMode: .fit).clipShape(.rect(cornerRadius: Space.m)).overlay { RoundedRectangle(cornerRadius: Space.m).stroke(Color.track) }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: hasFailed ? .contain : .ignore).accessibilityLabel(picture.alt.map { Text(verbatim: $0) } ?? Text("Picture for the question")).accessibilityHint(Text("Add and place covers with the list below.")).accessibilityIdentifier("cover-canvas")
        .task { await load() }
    }
    private func load() async { hasFailed = false; image = await model.exams.picture(picture); hasFailed = image == nil && !Task.isCancelled }
    private func cover(_ c: LabelCover, _ n: Int, _ s: CGSize) -> some View {
        let isChosen = draft.chosen == c.id, w = c.w * s.width, h = c.h * s.height, form = c.isRound ? AnyShape(Ellipse()) : AnyShape(RoundedRectangle(cornerRadius: 3 / zoom))
        return ZStack {
            form.fill(Color.brand.opacity(isChosen ? 0.55 : 0.75)); form.stroke(isChosen ? Color.ink : .clear, lineWidth: 2 / zoom)
            Text(n, format: .number).font(.system(size: 13 / zoom, weight: .semibold)).foregroundStyle(Color.onBrand)
            if isChosen { ForEach(Array(LabelCover.Corner.allCases.enumerated()), id: \.offset) { _, k in let p = corner(k, w, h); Circle().fill(Color.white).stroke(Color.ink, lineWidth: 1.5 / zoom).frame(width: 14 / zoom, height: 14 / zoom).position(p) } }
        }
        .frame(width: w, height: h).offset(x: c.x * s.width, y: c.y * s.height)
    }
    private func corner(_ k: LabelCover.Corner, _ w: CGFloat, _ h: CGFloat) -> CGPoint { CGPoint(x: k == .topLeft || k == .bottomLeft ? 0 : w, y: k == .topLeft || k == .topRight ? 0 : h) }
    /// A place on the picture as it lies there now, larger or moved.
    private func place(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - shift.width) / zoom, y: (p.y - shift.height) / zoom) }
    private func part(_ p: CGPoint, _ s: CGSize) -> (x: Double, y: Double) { (p.x / max(1, s.width), p.y / max(1, s.height)) }
    private func begin(_ p: CGPoint, _ s: CGSize) -> Act {
        if pen == .move { return .pan(shift) }
        let at = place(p), q = part(at, s)
        if let c = draft.covers.first(where: { $0.id == draft.chosen }) {
            for k in LabelCover.Corner.allCases { let o = corner(k, c.w * s.width, c.h * s.height); if hypot(at.x - c.x * s.width - o.x, at.y - c.y * s.height - o.y) * zoom < 20 { draft.remember(); return .pull(c, k) } }
        }
        if let c = draft.cover(at: q.x, q.y) { draft.chosen = c.id; return .drag(c) }
        return draft.room > 0 ? .draw : .nothing
    }
    private func finger(_ s: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard zoomedFrom == nil else { act = .nothing; line = nil; return }
                if act == nil { act = begin(v.startLocation, s) }
                let dx = v.translation.width / zoom / max(1, s.width), dy = v.translation.height / zoom / max(1, s.height)
                switch act {
                case .draw?: line = (place(v.startLocation), place(v.location))
                case .drag(let c)?:
                    guard hypot(v.translation.width, v.translation.height) > 3 else { return }
                    if draft.covers.first(where: { $0.id == c.id }).map({ $0.x == c.x && $0.y == c.y }) == true { draft.remember() }
                    draft.put(c.moved(dx, dy))
                case .pull(let c, let k)?: draft.put(c.resized(k, dx, dy))
                case .pan(let from)?: shift = held(CGSize(width: from.width + v.translation.width, height: from.height + v.translation.height), s)
                default: break
                }
            }
            .onEnded { v in
                if case .draw? = act {
                    if let r = LabelCover.drawn(from: part(place(v.startLocation), s), to: part(place(v.location), s)) { if let new = draft.add(x: r.x, y: r.y, w: r.w, h: r.h, isRound: pen == .oval) { drawn(new) } } else { draft.chosen = nil }
                }
                act = nil; line = nil
            }
    }
    private func pinch(_ s: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { v in
                let from = zoomedFrom ?? zoom; if zoomedFrom == nil { zoomedFrom = zoom; line = nil }
                let new = min(6, max(1, from * v.magnification)), k = new / zoom, at = v.startLocation
                shift = CGSize(width: at.x - (at.x - shift.width) * k, height: at.y - (at.y - shift.height) * k); zoom = new; shift = held(shift, s)
            }
            .onEnded { _ in zoomedFrom = nil; if zoom < 1.05 { withAnimation(Motion.quick) { zoom = 1; shift = .zero } } }
    }
    private func held(_ x: CGSize, _ s: CGSize) -> CGSize { CGSize(width: min(0, max(s.width - s.width * zoom, x.width)), height: min(0, max(s.height - s.height * zoom, x.height))) }
}
