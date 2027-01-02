import Foundation

/// An animated book nobody sells: for samples, pictures and tests. Its own small program, never the owner's.
public enum MadeUpSlides {
    /// As the server answers for the book. `open`: how many of its first slides are in the sample; nil for all.
    public static func book(open: Int? = nil) -> SlideBook {
        var first = 1
        let chapters = titles.indices.map { i in
            let n = slides[i].count; defer { first += n }
            return SlideBook.Chapter(number: i + 1, title: titles[i], first: first, slides: n, open: max(0, min(n, (open ?? .max) - first + 1)))
        }
        return SlideBook(chapters: chapters, programs: [.init(name: "anim.js", bytes: program.utf8.count)], styles: [.init(name: "base.css", bytes: style.utf8.count)], fonts: [])
    }
    public static func chapter(_ n: Int, open: Int? = nil) -> Slides {
        let c = book(open: open).chapters[n - 1]
        return Slides(css: "", s: Array(slides[n - 1].prefix(c.open)))
    }
    public static func part(_ name: String) -> Data { Data((name == "anim.js" ? program : style).utf8) }
    public static var contents: [(page: Int, title: String, level: Int)] {
        book().chapters.flatMap { c in [(c.first, c.title, 0)] + slides[c.number - 1].indices.dropFirst().map { (c.first + $0, heads[c.number - 1][$0], 1) } }
    }

    private static let titles = ["Waves that move", "What a swing does"]
    private static let heads = [["Waves that move", "One wave", "Two waves together", "Ask yourself"], ["What a swing does", "Long and short", "Ask yourself"]]
    private static func slide(_ n: Int, _ i: Int, _ body: String, say: String = "") -> String {
        "<section><h1>\(heads[n][i])</h1>\(body)</section>" + (say.isEmpty ? "" : "<template class=\"say\"><p>\(say)</p></template>")
    }
    private static func quiz(_ id: String, _ ask: String, _ answers: [String], right: Int) -> String {
        "<p>\(ask)</p><div class=\"quiz\" data-q=\"\(id)\" data-right=\"\(right)\">" + answers.enumerated().map { "<button data-a=\"\($0.offset)\">\($0.element)</button>" }.joined() + "</div>"
    }
    private static let slides = [
        [
            slide(0, 0, "<p>This book is made up. It stands here to show how an animated book moves.</p><canvas data-draw=\"waves\" width=\"1500\" height=\"420\"></canvas>", say: "A wave carries energy. <b>The water stays.</b>"),
            slide(0, 1, "<canvas data-draw=\"wave\" width=\"1500\" height=\"420\"></canvas><label>Frequency <input type=\"range\" min=\"1\" max=\"6\" step=\"0.1\" value=\"2\"></label>", say: "Move the slider: more waves in the same time."),
            slide(0, 2, "<p class=\"fragment\">Where both go up, the sum is higher.</p><p class=\"fragment\">Where one goes up and one goes down, they cancel.</p><canvas data-draw=\"sum\" width=\"1500\" height=\"420\"></canvas>"),
            slide(0, 3, quiz("w1", "What moves along with a wave?", ["The water", "Energy", "Both"], right: 1)),
        ],
        [
            slide(1, 0, "<canvas data-draw=\"swing\" width=\"1500\" height=\"640\"></canvas>", say: "The same time for a big swing and a small one, nearly."),
            slide(1, 1, "<canvas data-draw=\"swings\" width=\"1500\" height=\"640\"></canvas><label>Length <input type=\"range\" min=\"1\" max=\"4\" step=\"0.1\" value=\"2\"></label>"),
            slide(1, 2, quiz("s1", "A longer swing takes", ["more time", "less time", "the same time"], right: 0)),
        ],
    ]
    private static let style = """
    .body{font-family:'Hind Siliguri','Anek Bangla',sans-serif;color:#1c1c28;background:#fff}
    .body section{padding:70px 90px;box-sizing:border-box}
    .body h1{font-size:76px;line-height:1.15;margin:0 0 30px;color:#3340b8}
    .body p{font-size:42px;line-height:1.45;margin:0 0 24px}
    .body canvas{display:block;width:100%;height:auto;border-radius:28px;background:#eef0ff;margin:16px 0 30px}
    .body label{display:flex;align-items:center;gap:30px;font-size:40px}
    .body input[type=range]{flex:1;height:60px;accent-color:#3340b8}
    .body .quiz{display:grid;gap:24px}
    .body .quiz button{font:inherit;font-size:42px;text-align:start;padding:28px 36px;border:3px solid #c9cdf5;border-radius:28px;background:#f7f8ff;color:inherit}
    .body .quiz button.right{border-color:#1d8a4b;background:#e5f6ec}
    .body .quiz button.wrong{border-color:#c0392b;background:#fdecea}
    .body.fl section{padding:44px 34px}
    .body.fl h1{font-size:54px}
    .body.fl p,.body.fl label,.body.fl .quiz button{font-size:35px}
    """
    private static let program = """
    const SIM = (() => {
      let run = 0
      const draw = {
        line(g, w, h, f, colour) { g.strokeStyle = colour; g.lineWidth = 9; g.beginPath(); for (let x = 0; x <= w; x += 6) g.lineTo(x, h / 2 + f(x / w)); g.stroke() },
        waves(g, w, h, t) { draw.line(g, w, h, x => 90 * Math.sin(12 * x - t), '#3340b8'); draw.line(g, w, h, x => 60 * Math.sin(20 * x - 1.6 * t), '#e07a3f') },
        wave(g, w, h, t, k) { draw.line(g, w, h, x => 130 * Math.sin(6.28 * k * x - k * t), '#3340b8') },
        sum(g, w, h, t) { const a = x => 60 * Math.sin(16 * x - t), b = x => 60 * Math.sin(16 * x + t); draw.line(g, w, h, a, '#aab1ee'); draw.line(g, w, h, b, '#f0c3a8'); draw.line(g, w, h, x => a(x) + b(x), '#1c1c28') },
        bob(g, x, long, t, colour) { const a = .5 * Math.cos(t * Math.sqrt(4 / long)), l = 140 * long; g.strokeStyle = '#1c1c28'; g.lineWidth = 6; g.beginPath(); g.moveTo(x, 20); g.lineTo(x + l * Math.sin(a), 20 + l * Math.cos(a)); g.stroke(); g.fillStyle = colour; g.beginPath(); g.arc(x + l * Math.sin(a), 20 + l * Math.cos(a), 46, 0, 7); g.fill() },
        swing(g, w, h, t) { draw.bob(g, w / 2, 3.4, t, '#3340b8') },
        swings(g, w, h, t, k) { draw.bob(g, w / 3, 2, t, '#e07a3f'); draw.bob(g, 2 * w / 3, k, t, '#3340b8') },
      }
      return { mount(body, done, scores) {
        const mine = ++run, slider = body.querySelector('input[type=range]')
        body.querySelectorAll('canvas').forEach(c => {
          const g = c.getContext('2d')
          const frame = now => { if (mine !== run || !c.isConnected) return; g.clearRect(0, 0, c.width, c.height); draw[c.dataset.draw](g, c.width, c.height, now / 600, slider ? +slider.value : 2); requestAnimationFrame(frame) }
          frame(performance.now())
        })
        body.querySelectorAll('.quiz').forEach(q => {
          const show = b => { b.classList.add(b.dataset.a === q.dataset.right ? 'right' : 'wrong'); q.querySelector('[data-a="' + q.dataset.right + '"]').classList.add('right') }
          if (q.dataset.q in scores) show(q.querySelector('[data-a="' + q.dataset.right + '"]'))
          q.addEventListener('click', e => { const b = e.target.closest('button'); if (b && !q.querySelector('.wrong,.right')) { show(b); done(q.dataset.q, b.dataset.a === q.dataset.right ? 1 : 0) } })
        })
      } }
    })()
    """
}
