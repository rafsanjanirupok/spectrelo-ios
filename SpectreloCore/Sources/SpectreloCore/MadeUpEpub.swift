import Foundation

/// A tiny book of our own words as an EPUB, for pictures and tests: three chapters, nothing packed smaller.
enum MadeUpEpub {
    static func book(_ title: String, _ language: String) -> Data {
        func w(_ en: String, _ bn: String, _ ar: String) -> String { language == "bn" ? bn : language == "ar" ? ar : en }
        let names = [w("The quiet harbour", "শান্ত ঘাট", "الميناء الهادئ"), w("A letter by boat", "নৌকায় আসা চিঠি", "رسالة بالقارب"), w("The lamp", "প্রদীপ", "المصباح")]
        let line = w("The boats came home slowly, and the water kept the colour of the evening. Nobody at the harbour spoke, for the sea was telling a story of its own.",
                     "নৌকাগুলো ধীরে ঘরে ফিরল, আর জল সন্ধ্যার রং ধরে রাখল। ঘাটে কেউ কথা বলল না, কারণ সমুদ্র তখন নিজের গল্প বলছিল।",
                     "عادت القوارب ببطء، واحتفظ الماء بلون المساء. لم يتكلم أحد في الميناء، فقد كان البحر يروي قصته.")
        let turn = language == "ar" ? " page-progression-direction=\"rtl\"" : "", way = language == "ar" ? " dir=\"rtl\"" : ""
        func page(_ i: Int) -> String {
            let words = (0..<14).map { "<p>\($0 + 1). \(line)</p>" }.joined()
            return "<?xml version=\"1.0\" encoding=\"utf-8\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"\(way)><head><title>\(names[i])</title></head><body><h1>\(names[i])</h1>\(words)\(i == 0 ? "<p><a href=\"part3.xhtml\">\(names[2])</a></p>" : "")<script>document.body.textContent = 'a program of the book ran'</script></body></html>"
        }
        let items = (1...3).map { "<item id=\"p\($0)\" href=\"part\($0).xhtml\" media-type=\"application/xhtml+xml\"/>" }.joined(), order = (1...3).map { "<itemref idref=\"p\($0)\"/>" }.joined()
        let list = (0..<3).map { "<li><a href=\"part\($0 + 1).xhtml\">\(names[$0])</a></li>" }.joined()
        let parts: [(String, String)] = (0..<3).map { ("OEBPS/part\($0 + 1).xhtml", page($0)) }
        let frame: [(String, String)] = [
            ("mimetype", "application/epub+zip"),
            ("META-INF/container.xml", "<?xml version=\"1.0\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/book.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"),
            ("OEBPS/book.opf", "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:identifier id=\"id\">made-up</dc:identifier><dc:title>\(title)</dc:title><dc:language>\(language)</dc:language></metadata><manifest><item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\(items)</manifest><spine\(turn)>\(order)</spine></package>"),
            ("OEBPS/nav.xhtml", "<?xml version=\"1.0\" encoding=\"utf-8\"?><html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\"><head><title>\(title)</title></head><body><nav epub:type=\"toc\"><ol>\(list)</ol></nav></body></html>"),
        ]
        return Zip.stored(frame + parts)
    }

    /// Files one after the other, as they are.
    enum Zip {
        static func check(_ d: Data) -> UInt32 {
            var c: UInt32 = 0xFFFF_FFFF
            for b in d { c ^= UInt32(b); for _ in 0..<8 { c = c & 1 == 1 ? c >> 1 ^ 0xEDB8_8320 : c >> 1 } }
            return ~c
        }
        static func stored(_ files: [(String, String)]) -> Data {
            var out = Data(), list = Data()
            func two(_ n: Int) -> Data { Data([UInt8(n & 255), UInt8(n >> 8 & 255)]) }
            func four(_ n: UInt32) -> Data { Data((0..<4).map { UInt8(n >> (8 * UInt32($0)) & 255) }) }
            for (name, words) in files {
                let n = Data(name.utf8), d = Data(words.utf8), at = UInt32(out.count)
                // Version, UTF-8 names, not packed, 1 January 2026.
                let head = two(20) + two(0x0800) + two(0) + two(0) + two(0x5C21) + four(check(d)) + four(UInt32(d.count)) + four(UInt32(d.count)) + two(n.count) + two(0)
                out += four(0x0403_4B50) + head + n + d
                list += four(0x0201_4B50) + two(20) + head + two(0) + two(0) + two(0) + four(0) + four(at) + n
            }
            let start = UInt32(out.count)
            return out + list + four(0x0605_4B50) + two(0) + two(0) + two(files.count) + two(files.count) + four(UInt32(list.count)) + four(start) + two(0)
        }
    }
}
