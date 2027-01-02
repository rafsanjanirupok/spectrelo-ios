import SpectreloCore
import SwiftUI
import WebKit

/// Reads the words of pages that are only pictures. The engine is the website's own (tesseract) and lies in the app with
/// its languages, Bangla among them, which Apple's reader does not know. No picture and no word leaves the phone here.
final class ScanEngine: NSObject, WKNavigationDelegate {
    private static let door = "scan"
    let web: WKWebView
    private var picture = Data(), number = 0
    private var opening: CheckedContinuation<Void, any Error>?
    private var isOpen = false
    private final class Files: NSObject, WKURLSchemeHandler {
        weak var engine: ScanEngine?
        func webView(_ w: WKWebView, start t: any WKURLSchemeTask) { engine?.give(t) }
        func webView(_ w: WKWebView, stop t: any WKURLSchemeTask) {}
    }

    override init() {
        let c = WKWebViewConfiguration(), files = Files()
        c.websiteDataStore = .nonPersistent(); c.setURLSchemeHandler(files, forURLScheme: Self.door)
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: c)
        super.init()
        files.engine = self; web.navigationDelegate = self; web.isUserInteractionEnabled = false
    }

    private func give(_ t: any WKURLSchemeTask) {
        guard let u = t.request.url else { return }
        let name = u.lastPathComponent, body: Data?, kind: String
        func file(_ n: String, _ e: String) -> Data? { Bundle.main.url(forResource: n, withExtension: e).flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } }
        switch name {
        case "index.html": body = Data(#"<!doctype html><meta charset="utf-8"><script src="tesseract.js"></script><script src="scan.js"></script>"#.utf8); kind = "text/html"
        case "tesseract.js", "scan.js": body = file(name, "txt"); kind = "text/javascript"
        case "worker.js", "core.js": body = file("tesseract-" + name, "txt"); kind = "text/javascript"
        case _ where name.hasSuffix(".traineddata.gz"): body = file(String(name.dropLast(3)), "gz"); kind = "application/octet-stream"
        case _ where name.hasPrefix("page-"): body = picture; kind = "image/png"
        default: body = nil; kind = "text/plain"
        }
        t.didReceive(HTTPURLResponse(url: u, statusCode: body == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": kind, "Content-Length": String(body?.count ?? 0), "Access-Control-Allow-Origin": "*"])!)
        t.didReceive(body ?? Data()); t.didFinish()
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { isOpen = true; opening?.resume(); opening = nil }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: any Error) { opening?.resume(throwing: e); opening = nil }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { opening?.resume(throwing: e); opening = nil }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { isOpen = false; opening?.resume(throwing: URLError(.cancelled)); opening = nil }

    func start(_ tongues: Set<ScanTongue>) async throws {
        if !isOpen { try await withCheckedThrowingContinuation { k in opening = k; web.load(URLRequest(url: URL(string: Self.door + "://app/index.html")!)) } }
        _ = try await web.callAsyncJavaScript("await start(langs)", arguments: ["langs": ScanTongue.words(tongues)], in: nil, contentWorld: .page)
    }
    func read(_ image: UIImage, page: Int) async throws -> ScanPage {
        let r = try await answer(image, every: false)
        return ScanPage(page: page, text: r["text"] as? String ?? "", sure: (r["sure"] as? NSNumber)?.doubleValue, doubts: places(r["doubts"], image))
    }
    /// Every word of a picture with its place, for the labels of a drawing.
    func words(on image: UIImage) async throws -> [LabelReader.Word] {
        places(try await answer(image, every: true)["words"], image).map { .init(text: $0.word, sureness: Double($0.sure) / 100, x: $0.place.minX, y: $0.place.minY, w: $0.place.width, h: $0.place.height) }
    }
    private func answer(_ image: UIImage, every: Bool) async throws -> [String: Any] {
        guard let d = image.pngData() else { throw URLError(.cannotDecodeContentData) }
        picture = d; number += 1; defer { picture = Data() }
        return try await web.callAsyncJavaScript("return await read(url, every)", arguments: ["url": Self.door + "://app/page-\(number).png", "every": every], in: nil, contentWorld: .page) as? [String: Any] ?? [:]
    }
    private func places(_ all: Any?, _ image: UIImage) -> [ScanPage.Doubt] {
        let w = image.size.width * image.scale, h = image.size.height * image.scale
        return (all as? [[String: Any]] ?? []).compactMap { d in
            guard let word = d["word"] as? String, !word.isEmpty, let at = d["at"] as? [Double], at.count == 4 else { return nil }
            return .init(word: word, sure: (d["sure"] as? NSNumber)?.intValue ?? 0, place: CGRect(x: at[0] / w, y: at[1] / h, width: (at[2] - at[0]) / w, height: (at[3] - at[1]) / h))
        }
    }
    /// On white, and in the size the engine reads well: small drawings are enlarged up to twice, large ones made smaller.
    static func fit(_ image: UIImage) -> UIImage {
        let w = image.size.width * image.scale, h = image.size.height * image.scale, long = max(w, h, 1)
        let k = long > 2800 ? 2800 / long : long < 1400 ? min(2, 1400 / long) : 1, size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { c in UIColor.white.setFill(); c.fill(CGRect(origin: .zero, size: size)); image.draw(in: CGRect(origin: .zero, size: size)) }
    }
    func stop() { if isOpen { web.evaluateJavaScript("void stop()") } }
}

/// The work on one scan: its pages are read one by one, looked at, and only what was looked at is saved to the account.
@Observable
final class ScanDesk {
    enum Step: Equatable { case opening, locked(wasWrong: Bool), choosing, reading, stopped }
    private struct Kept: Codable { var tongues: Set<ScanTongue>, wanted: [Int], pages: [ScanPage] }

    let file: OwnFile
    private(set) var step = Step.opening
    private(set) var pages: [ScanPage] = []
    /// Pages whose words the account has already: the file's own, and those read before.
    private(set) var printed: Set<Int> = []
    private(set) var saved: Set<Int> = []
    private(set) var now: Int?
    private(set) var failed: Set<Int> = []
    private(set) var wanted: [Int] = []
    private(set) var saving: (done: Int, of: Int)?
    private(set) var trouble: LocalizedStringResource?
    var tongues: Set<ScanTongue>
    @ObservationIgnored let engine = ScanEngine()
    @ObservationIgnored let reader: ReaderModel
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var job: Task<Void, Never>?
    private static let folder = URL.applicationSupportDirectory.appending(path: "scans")
    static func forgetAll() { try? FileManager.default.removeItem(at: folder) }
    private var place: URL { Self.folder.appending(path: (file.versionID ?? file.id) + ".json") }

    init(_ f: OwnFile, app: AppModel) {
        file = f; self.app = app; tongues = ScanTongue.first(app.language.rawValue)
        var b = Book(f); b.at = nil; reader = ReaderModel(book: b, app: app)
    }
    var count: Int { reader.count }
    var left: [Int] { let there = Set(pages.map(\.page)); return wanted.filter { !there.contains($0) && !printed.contains($0) && !saved.contains($0) } }
    var toSave: [ScanPage] { pages.filter { $0.isChecked && !$0.isSaved } }

    func open(_ password: String? = nil) async {
        step = .opening; trouble = nil
        if let password { await reader.unlock(password) } else { await reader.open() }
        switch reader.state {
        case .locked(let wrong): step = .locked(wasWrong: wrong)
        case .stopped(let words): trouble = words; step = .stopped
        case .opening: return
        case .ready:
            if pages.isEmpty, let d = try? Data(contentsOf: place), let k = try? JSONDecoder().decode(Kept.self, from: d) { tongues = k.tongues; wanted = k.wanted; pages = k.pages }
            await look(); step = .choosing
        }
    }
    private func look() async {
        guard let s = try? await app.files.ask({ try await $0.scan(of: file, token: $1) }) else { return }
        printed = Set(s.pages.filter { !$0.isRead && $0.hasWords }.map(\.page)); saved = Set(s.pages.filter(\.isRead).map(\.page))
        for i in pages.indices where pages[i].isSaved { pages[i].isSaved = saved.contains(pages[i].page) } // taken back on another device
    }

    func begin(_ these: ClosedRange<Int>) { wanted = Array(Set(wanted).union(these)).sorted(); go() }
    func go() {
        guard job == nil, !tongues.isEmpty else { return }
        trouble = nil; failed = []; step = .reading; UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            var row = 0
            do {
                try await engine.start(tongues)
                for n in left {
                    try Task.checkCancellation(); withAnimation(Motion.quick) { now = n }
                    do {
                        guard let image = await picture(n) else { throw URLError(.cannotDecodeContentData) }
                        let p = try await engine.read(image, page: n)
                        withAnimation(Motion.settle) { pages = (pages.filter { $0.page != n } + [p]).sorted { $0.page < $1.page } }
                        keep(); row = 0
                    } catch is CancellationError { throw CancellationError()
                    } catch { failed.insert(n); row += 1; if row == 3 { throw error } }
                }
                if !failed.isEmpty { trouble = "Some pages could not be read. Press Go on to try them again." }
            } catch is CancellationError {
            } catch { trouble = "Reading stopped, because these pages could not be read. Press Go on to try again." }
            now = nil; job = nil; step = .choosing; UIApplication.shared.isIdleTimerDisabled = false
        }
    }
    func pause() { job?.cancel() }
    func close() { job?.cancel(); engine.stop(); keep(); UIApplication.shared.isIdleTimerDisabled = false }

    /// As large as the engine reads well, and never larger than the phone's memory likes.
    private func picture(_ n: Int) async -> UIImage? { await reader.store?.part(n, reader.shape > 1 ? Int(2600 / reader.shape) : 2600, CGRect(x: 0, y: 0, width: 1, height: 1), .light) }

    /// Read before and saved: its words come back to be looked at again.
    func bring(_ n: Int) async {
        guard !pages.contains(where: { $0.page == n }) else { return }
        do { let t = try await app.files.ask { try await $0.scanned(n, of: file, token: $1) }; pages = (pages + [ScanPage(page: n, text: t, sure: nil, doubts: [], isChecked: true, isSaved: true)]).sorted { $0.page < $1.page } } catch { trouble = ReaderModel.words(error) }
    }
    func check(_ n: Int, _ text: String) {
        guard let i = pages.firstIndex(where: { $0.page == n }) else { return }
        if pages[i].text != text || !pages[i].isChecked { pages[i].isSaved = false }
        pages[i].text = text; pages[i].isChecked = true; keep()
    }
    /// Left before it was said to be right: what was typed stays.
    func draft(_ n: Int, _ text: String) { if let i = pages.firstIndex(where: { $0.page == n }), pages[i].text != text { pages[i].text = text; pages[i].isChecked = false; pages[i].isSaved = false; keep() } }
    func save() async {
        let list = toSave; guard !list.isEmpty, saving == nil else { return }
        trouble = nil; saving = (0, list.count); defer { saving = nil }
        do {
            for start in stride(from: 0, to: list.count, by: 20) {
                let some = Array(list[start..<min(list.count, start + 20)])
                try await app.files.ask { try await $0.save(scans: some, in: tongues, of: file, token: $1) }
                for p in some { if let i = pages.firstIndex(of: p) { pages[i].isSaved = true }; saved.insert(p.page) }
                saving = (start + some.count, list.count); keep()
            }
            await app.files.load()
        } catch { trouble = ReaderModel.words(error) }
    }
    /// Off the phone and out of the account.
    func remove(_ n: Int) async {
        do {
            if saved.contains(n) { try await app.files.ask { try await $0.remove(scan: n, of: file, token: $1) }; saved.remove(n); await app.files.load() }
            withAnimation(Motion.settle) { pages.removeAll { $0.page == n }; wanted.removeAll { $0 == n } }; keep()
        } catch { trouble = ReaderModel.words(error) }
    }
    private func keep() {
        if pages.isEmpty { try? FileManager.default.removeItem(at: place); return }
        guard let d = try? JSONEncoder().encode(Kept(tongues: tongues, wanted: wanted, pages: pages)) else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        var f = Self.folder, v = URLResourceValues(); v.isExcludedFromBackup = true; try? f.setResourceValues(v)
        try? d.write(to: place, options: [.atomic, .completeFileProtection])
    }
}
