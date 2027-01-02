import SpectreloCore
import SwiftUI

enum PaperPress {
    static func print(_ file: URL, name: String) {
        let info = UIPrintInfo(dictionary: nil), press = UIPrintInteractionController.shared
        info.jobName = name; info.outputType = .general
        press.printInfo = info; press.printingItem = file
        press.present(animated: true)
    }
}

/// The sheet on A4: black on white, a question never cut in two when it fits on a page.
struct WorksheetPaper {
    enum Copy { case blank, mine, key }
    private static let page = CGSize(width: 595, height: 842), edge: CGFloat = 44, wide: CGFloat = 507
    let sheet: Worksheet, answers: Worksheet.Answers, copy: Copy, pictures: [String: UIImage]

    static func file(_ w: Worksheet, answers: Worksheet.Answers, copy: Copy, language: AppLanguage, exams: ExamsModel) async -> URL? {
        var all: [ExamPicture] = w.picture.map { [$0.picture] } ?? []
        for q in w.blocks.compactMap(w.question) {
            all += [q.picture].compactMap { $0 } + q.optionPictures.values
            switch q.media { case .covered(let i, _, _, _): if let i { all.append(i) }; case .compared(let p, _): all += p.compactMap(\.image); case nil: break }
        }
        var seen: [String: UIImage] = [:]
        for p in all where seen[p.id] == nil {
            guard let i = await exams.picture(p) else { return nil } // a sheet without its drawing would be a wrong one
            seen[p.id] = i
        }
        return WorksheetPaper(sheet: w, answers: answers, copy: copy, pictures: seen).draw(language)
    }

    private func draw(_ language: AppLanguage) -> URL? {
        let u = URL.temporaryDirectory.appending(path: "spectrelo-worksheet.pdf"), room = Self.page.height - Self.edge * 2
        var box = CGRect(origin: .zero, size: Self.page), y = Self.edge, isOpen = false
        guard let pdf = CGContext(u as CFURL, mediaBox: &box, [kCGPDFContextTitle: sheet.title, kCGPDFContextCreator: "Spectrelo"] as CFDictionary) else { return nil }
        func renderer(_ v: AnyView) -> ImageRenderer<some View> {
            let r = ImageRenderer(content: v.frame(width: Self.wide, alignment: .leading).fixedSize(horizontal: false, vertical: true).foregroundStyle(.black)
                .environment(\.locale, language.locale).environment(\.layoutDirection, language == .arabic ? .rightToLeft : .leftToRight).environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .medium))
            r.proposedSize = .init(width: Self.wide, height: nil); return r
        }
        func turn() { if isOpen { pdf.endPDFPage() }; pdf.beginPDFPage(nil); isOpen = true; y = Self.edge }
        turn()
        for group in groups {
            let all = group.map(renderer)
            var high: [CGFloat] = []
            for r in all { r.render { size, _ in high.append(size.height + 6) } }
            let sum = high.reduce(0, +)
            if y + sum > Self.page.height - Self.edge, sum <= room, y > Self.edge { turn() }
            for (r, h) in zip(all, high) {
                let k = min(1, room / h)
                if y + h * k > Self.page.height - Self.edge, y > Self.edge { turn() }
                r.render { size, paint in
                    pdf.saveGState(); pdf.translateBy(x: Self.edge, y: Self.page.height - y - size.height * k); pdf.scaleBy(x: k, y: k); paint(pdf); pdf.restoreGState()
                }
                y += h * k
            }
            y += 12
        }
        pdf.endPDFPage(); pdf.closePDF()
        return u
    }

    // MARK: What stands on it

    private func font(_ size: CGFloat, _ weight: String = "Regular") -> Font { Font(TypeStyle.font(size, weight) as CTFont) }
    private func words(_ t: Text, _ size: CGFloat = 11, _ weight: String = "Regular") -> AnyView { AnyView(t.font(font(size, weight)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)) }
    private func own(_ s: String, _ size: CGFloat = 11, _ weight: String = "Regular") -> AnyView { words(Text(verbatim: s), size, weight) }
    /// Long answers may run over a page, paragraph by paragraph.
    private func written(_ s: String) -> [AnyView] { s.split(whereSeparator: \.isNewline).map { own(String($0)) } }
    private func lines(_ n: Int) -> [AnyView] { (0..<n).map { _ in AnyView(VStack(spacing: 0) { Color.clear.frame(height: 24); Rectangle().fill(Color.gray).frame(height: 0.6) }) } }
    private var hasMine: Bool { copy != .blank }
    private var hasKey: Bool { copy == .key && sheet.isShown }

    private var groups: [[AnyView]] {
        var all: [[AnyView]] = [], top = [own(sheet.title, 20, "Bold")]
        let from = [sheet.course?.name, sheet.topic?.name].compactMap { $0 }.joined(separator: " · ")
        if !from.isEmpty { top.append(own(from, 10)) }
        top.append(AnyView(HStack(alignment: .bottom, spacing: 24) { blank("Name"); blank("Date").frame(width: 170) }.frame(height: 30, alignment: .bottom)))
        all.append(top)
        if !sheet.instructions.isEmpty { all.append(written(sheet.instructions)) }
        let numbers = sheet.numbers
        for b in sheet.blocks {
            let mine = hasMine ? answers[b.id]?.text ?? "" : "", head = b.label.isEmpty ? [] : [own(b.label, 12, "Bold")]
            switch b.kind {
            case .aims: if !sheet.goals.isEmpty { all.append([words(Text("Learning goals"), 12, "Bold")] + sheet.goals.map { own("• " + $0.text) }) }
            case .question: if let q = sheet.question(b) { all.append(question(q, numbers[b.id] ?? 0, answers[b.id])) }
            case .lines: all.append(head + (mine.isEmpty ? lines(b.lines) : written(mine)))
            case .box:
                let high = CGFloat(b.room.height * 72 / 25.4)
                all.append(head + [AnyView(own(mine).padding(8).frame(minHeight: high, alignment: .top).overlay { Rectangle().strokeBorder(Color.gray, lineWidth: 0.8) })])
            case .picture: if let p = sheet.picture { all.append([picture(p.picture), own([p.credit, p.licence].filter { !$0.isEmpty }.joined(separator: " · "), 8)]) }
            }
        }
        if hasKey { all += key(numbers) }
        all.append([words(Text("Made with Spectrelo for personal study."), 8)])
        return all
    }
    private func blank(_ name: LocalizedStringResource) -> some View { HStack(alignment: .bottom, spacing: 6) { Text(name).font(font(10)); Rectangle().fill(Color.gray).frame(height: 0.6) } }

    private func question(_ q: OwnQuestion, _ n: Int, _ a: Worksheet.Answer?) -> [AnyView] {
        var stem = q.stem
        if q.kind == .blanks { stem = OwnBlanks.pieces(hasKey ? q.key.model ?? q.stem : q.stem).map { switch $0 { case .words(let w): w; case .blank(let x, let hint): hasKey && !x.isEmpty ? x : "________" + (hint.map { " (\($0))" } ?? "") } }.joined() }
        var all = [words(Text(verbatim: "\(n). ").font(font(11, "Bold")) + Text(verbatim: stem))]
        if let p = q.picture { all.append(picture(p)) }
        switch q.media {
        case .covered(let i?, let boxes, let target, let hidesAll): all.append(covered(i, boxes, target, hidesAll))
        case .compared(let panels, _):
            all.append(AnyView(HStack(alignment: .top, spacing: 12) {
                ForEach(panels) { p in
                    let name = q.variant == "which" && !hasKey ? nil : p.label
                    VStack(alignment: .leading, spacing: 4) { if let i = p.image { picture(i) }; Text(verbatim: [p.id.uppercased(), name].compactMap { $0 }.joined(separator: " · ")).font(font(10)) }
                }
            }))
        default: break
        }
        let mine = hasMine ? a ?? .init() : .init()
        for p in q.parts {
            all.append(own("(\(p.id)) \(p.prompt) [\(p.marks.formatted())]"))
            if hasKey { all += p.points.map { own("• " + $0, 10) } } else if !hasMine { all += lines(3) }
        }
        if q.kind == .statements {
            let said = PracticeResponse(selected: mine.options)
            for (i, o) in q.options.enumerated() {
                let v = hasKey ? q.key.right?.contains(o.id) : said.says(o.id)
                let name = Text(verbatim: letter(i).lowercased() + ". " + o.text + "  "), sides = Text("T / F")
                all.append(option(v.map { Text($0 ? "T" : "F") }, name + sides, nil))
            }
        } else if !q.options.isEmpty {
            for (i, o) in q.options.enumerated() {
                let name = practiceOption(q, o), isAB = q.kind == .compared
                let line = isAB ? (hasKey || q.variant != "which" ? name : Text(verbatim: o.id.uppercased())) : Text(verbatim: letter(i) + ". ") + name
                all.append(option(mine.options.contains(o.id) ? Text(verbatim: "✓") : nil, line, q.optionPictures[o.id]))
            }
        } else if !mine.text.isEmpty { all += written(mine.text) } else if q.kind == .sum {
            all.append(AnyView(HStack(alignment: .bottom, spacing: 6) { Rectangle().fill(Color.gray).frame(width: 180, height: 0.6); if let u = q.sum?.unit { Text(verbatim: u).font(font(11)) } }.frame(height: 28, alignment: .bottom)))
        } else if q.kind != .blanks, q.kind != .written { all += lines(q.kind == .card ? 2 : 4) }
        return all
    }
    private func letter(_ i: Int) -> String { ["A", "B", "C", "D", "E", "F", "G", "H"][min(i, 7)] }
    private func option(_ mark: Text?, _ line: Text, _ p: ExamPicture?) -> AnyView {
        AnyView(HStack(alignment: .top, spacing: 8) {
            Rectangle().strokeBorder(Color.black, lineWidth: 0.8).frame(width: 14, height: 14).overlay { if let mark { mark.font(font(10, "Bold")) } }
            VStack(alignment: .leading, spacing: 4) { words(line); if let p { picture(p, 90) } }
        })
    }
    private func picture(_ p: ExamPicture, _ high: CGFloat = 300) -> AnyView {
        guard let i = pictures[p.id] else { return AnyView(EmptyView()) }
        return AnyView(Image(uiImage: i).resizable().scaledToFit().frame(maxHeight: high))
    }
    /// The hidden label stays hidden, unless this is the copy with the right answers.
    private func covered(_ p: ExamPicture, _ boxes: [OwnQuestion.Box], _ target: String?, _ hidesAll: Bool) -> AnyView {
        guard let i = pictures[p.id], i.size.width > 0, i.size.height > 0 else { return AnyView(EmptyView()) }
        let k = min(Self.wide / i.size.width, 300 / i.size.height), size = CGSize(width: i.size.width * k, height: i.size.height * k)
        let shut = boxes.filter { $0.id == target || hidesAll }
        return AnyView(ZStack {
            Image(uiImage: i).resizable()
            ForEach(shut) { b in
                let shape = b.isRound ? AnyShape(Ellipse()) : AnyShape(Rectangle()), isTarget = b.id == target, opens = isTarget && hasKey
                ZStack { shape.fill(opens ? Color.clear : isTarget ? .white : .gray); shape.stroke(Color.black, lineWidth: 1); if isTarget, !opens { Text(verbatim: "?").font(font(11, "Bold")) } }
                    .frame(width: b.w * size.width, height: b.h * size.height).position(x: (b.x + b.w / 2) * size.width, y: (b.y + b.h / 2) * size.height)
            }
        }
        .frame(width: size.width, height: size.height).environment(\.layoutDirection, .leftToRight))
    }
    private func key(_ numbers: [String: Int]) -> [[AnyView]] {
        var all: [[AnyView]] = [[words(Text("Right answers"), 14, "Bold")]]
        for b in sheet.blocks {
            guard let q = sheet.question(b) else { continue }
            let n = Text(verbatim: "\(numbers[b.id] ?? 0). ").font(font(11, "Bold"))
            var one: [AnyView] = []
            if q.kind == .statements {
                var line = n
                for (i, o) in q.options.enumerated() { let isTrue = q.key.right?.contains(o.id) == true; line = line + Text(verbatim: letter(i).lowercased() + " ") + Text(isTrue ? "T" : "F") + Text(verbatim: "  ") }
                one.append(words(line))
            } else if let r = q.key.right, !r.isEmpty, !q.options.isEmpty {
                var line = n, isFirst = true
                for (i, o) in q.options.enumerated() where r.contains(o.id) {
                    let before = (isFirst ? "" : "; ") + (q.kind == .compared ? "" : letter(i) + ". ")
                    line = line + Text(verbatim: before) + practiceOption(q, o); isFirst = false
                }
                one.append(words(line))
            } else if let s = q.key.sum, let v = s.answer {
                one.append(words(n + Text(verbatim: v.formatted(.number.precision(.significantDigits(1...10)).grouping(.never)) + (s.unit.map { " " + $0 } ?? ""))))
            } else if q.kind == .written {
                one.append(words(n)); for p in q.parts { if let m = p.model, !m.isEmpty { one += written("(\(p.id)) \(m)") } }
            } else if let m = q.key.model, !m.isEmpty {
                let plain = q.kind == .blanks ? OwnBlanks.pieces(m).map { switch $0 { case .words(let w): w; case .blank(let x, _): x } }.joined() : m
                one.append(words(n)); one += written(plain)
            } else { one.append(words(n + Text("This question has no model answer."))) }
            if let e = q.key.explanation, !e.isEmpty { one += written(e).map { AnyView($0.opacity(0.8)) } }
            all.append(one)
        }
        return all
    }
}
