import Foundation

enum Kind: String, CaseIterable, Codable {
    case keyword = "关键词", formula = "公式", chapter = "章节", duplicate = "疑似重复"
    var icon: String {
        switch self {
        case .keyword: return "text.magnifyingglass"
        case .formula: return "function"
        case .chapter: return "list.bullet.indent"
        case .duplicate: return "square.on.square"
        }
    }
}

struct Settings: Codable, Equatable {
    var title = ""
    var custom = ""
    var selected: Set<Kind> = [.keyword,.chapter,.formula]
    var pinned: Set<String> = []
    var excluded: Set<String> = []
    var separate = true
    var offset = 0
    var limit = 3 // 0 is unbounded
    var excerpts = false
    var large = false
    var ocr = true
    var onlyCustom = false
    var groups: [[String]] {
        var terms = [[String]](), positions = [String:Int]()
        for line in customTerms {
            let parts = line.components(separatedBy:CharacterSet(charactersIn:"|｜")).map(\.trimmed).filter { !$0.searchKey.isEmpty }
            guard let key = parts.first?.searchKey else { continue }
            if let i = positions[key] { terms[i].append(contentsOf:parts.dropFirst()) }
            else { positions[key] = terms.count; terms.append(parts) }
        }
        return terms
    }
    var customTerms: [String] {
        var seen = Set<String>()
        return custom.components(separatedBy: CharacterSet(charactersIn: ",，、;；\r\n"))
            .map(\.trimmed).filter { !$0.isEmpty && seen.insert($0.searchKey).inserted }
    }
}

struct Project: Codable {
    var paths: [String]
    var options: Settings
}

struct Page {
    let text: String
    let ocr: Bool
    let sparse: Bool
    let thumbnail: Data?
    init(_ text: String, ocr: Bool = false, sparse: Bool = false, thumbnail: Data? = nil) {
        self.text = text
        self.ocr = ocr
        self.sparse = sparse
        self.thumbnail = thumbnail
    }
}
struct Source {
    let url: URL
    var name: String { url.deletingPathExtension().lastPathComponent }
    let pages: [Page]
    let outline: [(Int,String)]
}
struct Hit: Hashable, Comparable, Identifiable {
    let file: Int
    let page: Int
    var id: Self { self }
    static func <(lhs: Self, rhs: Self) -> Bool {
        (lhs.file,lhs.page) < (rhs.file,rhs.page)
    }
}
struct Entry: Identifiable {
    let kind: Kind
    let name: String
    let hits: [Hit]
    let score: Double
    var custom = false
    var id: String { kind.rawValue + "|" + name }
    var code = ""
    var sample = ""
    var examplePage: Hit? = nil
    var matched = [Hit:String]()
    func evidence(_ hit: Hit) -> String { kind == .duplicate ? "" : (matched[hit] ?? name) }
    var initial: String { code.first.map { ("A"..."Z").contains($0) ? String($0) : "#" } ?? "#" }
}

struct Catalog {
    var sources: [Source]
    var entries: [Entry]
    var missing: [String]
    var warnings: [String]
    var counts: [Kind: Int] { Dictionary(grouping: entries, by:\.kind).mapValues(\.count) }
    var total: Int { sources.reduce(0) { $0+$1.pages.count } }
    var autoTitle: String { sources.count == 1 ? sources[0].name : "开卷资料" }
    func page(_ h: Hit) -> Page { sources[h.file].pages[h.page] }
    func title(_ s: Settings) -> String { s.title.trimmed.isEmpty ? autoTitle : s.title.trimmed }
    func ranked(_ s: Settings) -> [Entry] {
        entries.filter { s.selected.contains($0.kind) && !s.excluded.contains($0.id)
            && (!s.onlyCustom || $0.kind != .keyword || $0.custom || s.pinned.contains($0.id)) }
    }
}

struct PageMap {
    let separate: Bool
    let offset: Int
    let starts: [Int]
    init(_ sources: [Source], _ settings: Settings) {
        separate = sources.count > 1 && settings.separate
        offset = settings.offset
        var n = 0
        starts = sources.map { source in defer { n += source.pages.count }; return n }
    }
    static func letter(_ file: Int) -> String {
        var n = file + 1, result = ""
        while n > 0 { n -= 1; result = String(Unicode.Scalar(65+n%26)!) + result; n /= 26 }
        return result
    }
    func number(_ hit: Hit) -> Int { (separate ? 0 : starts[hit.file]) + hit.page + 1 + offset }
    func label(_ hit: Hit) -> String {
        (separate ? Self.letter(hit.file) : "") + String(number(hit))
    }
    func ranges(_ hits: [Hit]) -> [String] {
        var out: [String] = []
        var i = 0
        while i < hits.count {
            let first = hits[i]
            while i+1 < hits.count && hits[i].file == hits[i+1].file && hits[i].page+1 == hits[i+1].page { i += 1 }
            let last = hits[i]
            if first != last && number(first) <= 0 {
                out.append(label(first) + "至" + String(number(last)))
            } else {
                out.append(label(first) + (first == last ? "" : "–\(number(last))"))
            }
            i += 1
        }
        return out
    }
    func references(_ hits: [Hit]) -> String { ranges(hits).joined(separator: "、") }
    var explanation: String {
        let mode = separate ? "字母对应文件，数字为文件内页码" : (starts.count > 1 ? "按文件顺序连续计页" : "按 PDF 顺序计页")
        return mode + (offset == 0 ? "，从 1 开始" : "，偏移 \(offset > 0 ? "+" : "")\(offset)")
    }
    func key(_ file: Int, count: Int) -> String {
        separate ? Self.letter(file) : (label(Hit(file:file,page:0)) + "–" + label(Hit(file:file,page:count-1)))
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in:.whitespacesAndNewlines) }
    var flat: String { split(whereSeparator:\.isWhitespace).joined(separator:" ") }
    var searchKey: String {
        folding(options: [.widthInsensitive,.caseInsensitive],locale: Locale(identifier:"en_US_POSIX"))
            .filter { !$0.isWhitespace && $0 != "\u{00ad}" && $0 != "\u{200b}" }
    }
    func regex(_ pattern: String, _ template: String = "") -> String {
        replacingOccurrences(of:pattern,with:template,options:.regularExpression)
    }
    func has(_ pattern: String) -> Bool { range(of:pattern,options:.regularExpression) != nil }
    func shortened(_ limit: Int) -> String { count > limit ? String(prefix(limit-1)) + "…" : self }
    var pinyin: String {
        let abc = applyingTransform(.mandarinToLatin,reverse:false) ?? self
        return abc.folding(options:[.diacriticInsensitive,.widthInsensitive],locale:Locale(identifier:"zh_CN"))
            .uppercased().filter { !$0.isWhitespace }
    }
    var cleanedLines: [String] { components(separatedBy:.newlines).map(\.trimmed).filter { !$0.isEmpty } }
}

struct IndexError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class Job: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    let progress: (String,Double)->Void
    init(progress: @escaping (String,Double)->Void = {_,_ in}) { self.progress = progress }
    func cancel() { lock.withLock { stopped = true } }
    func check() throws { if lock.withLock({stopped}) { throw CancellationError() } }
}

enum Files {
    static func resource(_ name: String) -> URL {
        if let u = Bundle.main.url(forResource:name, withExtension:nil) { return u }
        return URL(fileURLWithPath:"Resources").appendingPathComponent(name)
    }
    static func dictionary(_ name: String) -> [String] {
        let items = (try? String(contentsOf:resource(name), encoding:.utf8)) ?? ""
        return items.cleanedLines.filter { !$0.hasPrefix("#") }.flatMap { $0.split(whereSeparator:\.isWhitespace).map(String.init) }
    }
}
