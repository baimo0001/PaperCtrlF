import Foundation
import NaturalLanguage

// Scan all search terms on the same normalized page, including overlapping names.
struct TermMatcher {
    struct Node { var next = [UInt8:Int](); var term: Int? }
    private var nodes = [Node()]
    init(_ terms: [String]) {
        for (id,key) in terms.enumerated() {
            var n = 0
            for b in key.utf8 {
                if let next = nodes[n].next[b] { n = next }
                else {
                    let next = nodes.count
                    nodes.append(Node())
                    nodes[n].next[b] = next
                    n = next
                }
            }
            nodes[n].term = id
        }
    }
    func search(_ text: String) -> [Int:Int] {
        var counts = [Int:Int]()
        var bytes = [UInt8](), gaps = Set<Int>()
        bytes.reserveCapacity(text.utf8.count)
        for c in text.folding(options:[.widthInsensitive,.caseInsensitive],locale:Locale(identifier:"en_US_POSIX")) {
            if c.isWhitespace { gaps.insert(bytes.count) }
            else if c != "\u{00ad}" && c != "\u{200b}" { bytes.append(contentsOf:c.utf8) }
        }
        func letter(_ b: UInt8) -> Bool { (97...122).contains(b) || (48...57).contains(b) }
        for i in bytes.indices {
            if i>0 && letter(bytes[i]) && letter(bytes[i-1]) && !gaps.contains(i) { continue }
            var n = 0, j = i
            while j < bytes.count, let next = nodes[n].next[bytes[j]] {
                n = next; j += 1
                if let id = nodes[n].term {
                    if j < bytes.count && letter(bytes[j-1]) && letter(bytes[j]) && !gaps.contains(j) { continue }
                    counts[id,default:0] += 1
                }
            }
        }
        return counts
    }
}

enum Discovery {
    static let known = Files.dictionary("Terms.txt")
    static let stop = Set(Files.dictionary("Stopwords.txt").map(\.searchKey))
    static let suffixes = ["方程","理论","现象","效应","机制","机理","定律","准则","法则","常数","因子","系数","强度","体系","能力","方式","风险","收益","成本","模型","比率","原理","系统","反应","方法","过程","定理","公式","指数","曲线","温度","策略","制度","问题","关系","结构","函数","周期","定价","条件","规律","因素","分析","法","率","度","值","器","量","性","化","力","差","法案","操作","效益","时间","分布","效应","算法","设计","实验","机制","分类","指标"]
    static func technical(_ x: String) -> Bool { suffixes.contains { x.hasSuffix($0) } }
    static func phrase(_ x: String) -> Bool {
        let key = x.lowercased()
        guard x.allSatisfy(\.isLetter) else { return false }
        if stop.contains(key) || x.count > 22 || x.count < 2 { return false }
        if x.has(#"^[\p{Han}]{2,10}$"#) {
            return !x.has(#"^(?:估计|改变|两种|取自|其|的|了|将|该|应为|当|使|对|以|可|各|有|是|及|从|按|在|与|和|为|不|第|若|或|则|已|非要|下列|如何|求|用|由|此|得|等|称|如|什么|根据|一个|大于|小于|计算|发生|不同)|(?:的|时|为|得|有|中|和|比之|了|是|上|与|及|或|所|下|越|可|后|由|称|在|之|内|从|各|大|小|对|当|到|于|将|以|其|至|等|吗|较|用)$"#)
        }
        return x.has(#"^(?:[A-Z]{2,9}|[A-Za-z][a-z]{3,20})$"#)
    }
    // Repetition across pages matters more than high frequency within a single table.
    static func candidates(_ sources: [Source], job: Job) throws -> [(String,Double)] {
        var docs = [String:Int](), pretty = [String:String](), head = Set<String>(), joined = Set<String>()
        let tokenizer = NLTokenizer(unit:.word)
        tokenizer.setLanguage(.simplifiedChinese)
        let all = sources.reduce(0) { $0+$1.pages.count }
        var idx = 0
        for source in sources {
            for page in source.pages {
                try job.check()
                idx += 1
                if idx%8 == 0 { job.progress("提取术语 · \(idx) / \(all)",0.62 + 0.14 * Double(idx)/Double(all)) }
                autoreleasepool {
                    let content = page.text.regex(#"(?<=\p{Han})[ \t]+(?=\p{Han})"#)
                    var seen = Set<String>()
                    func add(_ x: String, heading: Bool=false, compound: Bool=false) {
                        let key = x.lowercased()
                        if pretty[key] == nil { pretty[key] = x }
                        if heading { head.insert(key) }
                        if compound { joined.insert(key) }
                        seen.insert(key)
                    }
                    for line in content.cleanedLines where line.count <= 18 {
                        let short = line.regex(#"^(?:[一二三四五六七八九十\d.、()（）]+\s*|第[一二三四五六七八九十\d]+[章节]\s*)"#)
                        if short.count >= 3 && phrase(short) && (technical(short) || short.count <= 5) && !short.contains("的") { add(short,heading:true) }
                    }
                    tokenizer.string = content
                    var last = ""
                    var end = content.startIndex
                    tokenizer.enumerateTokens(in:content.startIndex..<content.endIndex) { range,_ in
                        let word = String(content[range])
                        let ok = phrase(word)
                        if ok { add(word) }
                        if !last.isEmpty && end == range.lowerBound && word.count <= 4 &&
                            word.first?.isASCII == false && last.first?.isASCII == false &&
                            technical(word) && phrase(last+word) {
                            add(last+word, compound:true)
                        }
                        last = ok ? word : ""
                        end = range.upperBound
                        return true
                    }
                    for key in seen { docs[key,default:0] += 1 }
                }
            }
        }
        var out = [(String,Double)]()
        for (key,n) in docs {
            guard let word = pretty[key] else { continue }
            let title = head.contains(key)
            let domain = technical(word)
            let acronym = word.first?.isASCII == true && word == word.uppercased()
            let english = word.first?.isASCII == true
            let minCount = word.count == 2 && !acronym ? (all > 25 ? 4 : 2) : (all > 2 ? 2 : 1)
            guard title || n >= minCount || (domain && word.count >= 4 && !joined.contains(key)) else { continue }
            if n > max(4,all*3/4) && !domain { continue }
            var weight = (domain ? 8.0 : 0.0) + (title ? 11 : 0) + (acronym ? 6 : 0)
            weight += min(9, Double(word.count-2)*3) + log(Double(n)+1)*4
            if english && !acronym { weight -= 4 }
            if word.count == 2 && !domain { weight -= 4 }
            if word.count == 2 && !domain && !title && n < 3 && !acronym && all >= 5 { continue }
            out.append((word,weight))
        }
        return Array(out.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.prefix(650))
    }

    static func chapters(_ book: Source, file: Int) -> [Entry] {
        var titles = [String: (String, Int)]()
        func insert(_ title: String, _ page: Int) {
            let key = title.searchKey
            if titles[key] == nil && title.count >= 2 { titles[key] = (title,page) }
        }
        for (page,name) in book.outline { insert(name,page) }
        
        if titles.count < 2 {
            for (i,p) in book.pages.enumerated() {
                let lines = p.text.cleanedLines
                let found = lines.filter { l in
                    guard l.count >= 3 && l.count <= 42 else { return false }
                    guard !l.has(#"[。；！？=＝…]|\s{1,}\d{1,3}$|的$|^第[零〇一二三四五六七八九十百\d\s]+[章节篇讲]$"#) else { return false }
                    return l.has(#"(?i)^(?:第\s*[零〇一二三四五六七八九十百\d\s]+[章节篇部讲单元]|chapter\s+\d+|(?:\d{1,2}\.){1,3}\d{1,2}\s+[\p{Han}A-Za-z]|[一二三四五六七八九十]+、\s*[\p{Han}A-Za-z])"#)
                }
                // A slide listing the entire syllabus isn't a chapter start.
                let chapters = found.filter { $0.has(#"^第.{1,6}[章篇讲]"#) }
                if chapters.count > 1 { continue }
                for title in found where found.count < 3 || chapters.contains(title) { insert(title,i) }
            }
        }
        return titles.values.map { title,i in
            let score = title.has(#"(?i)^(?:第.{1,6}[章篇讲]|chapter\s+\d+)"#) ? 85.0 : title.has(#"^第.{1,6}节"#) ? 61 : 41
            return Entry(kind:.chapter,name:title,hits:[Hit(file:file,page:i)],score:score)
        }
    }

    static func formulas(_ text: String) -> [(String,Double)] {
        var out = [(String,Double)]()
        for line in text.cleanedLines where line.count < 125 {
            let x = line.flat.regex(#"^[•·▪]\s*"#).replacingOccurrences(of:"＝",with:"=")
            if x.count <= 22 && x.has(#"(?:方程式?|公式|定律|定理|恒等式|等温式|速率式|衡算式|关系式|积分通式|设计式|计算式|分布函数|判据)$"#) {
                let title = x.regex(#"^[\d、.一二三四五六七八九十()（）\s•\-]+|\s+"#)
                if title.count >= 4 && title.count <= 17 && !title.has(#"[，。？：:；→=]|^(?:的|按|解|从|用|第|当|求|为|将|及|是|在|说明)|(?:对比|重题|常用公式|如下|得到|可得|根据|下列|上述|建立|由此|见下|代入|写出|推导|已知|什么|必须|称为|得出|是指)"#) {
                    out.append((title,58))
                }
            }
            let parts = x.components(separatedBy:CharacterSet(charactersIn:"，。；;：:、！？"))
            for part in parts {
                let equation = part.trimmed
                guard equation.count >= 4, equation.count <= 46, !equation.has(#"(?:∫|∑|,|exp|ln|log|=√|=−|÷)$|(?:^|\s)(?:课件|解:)|[=≈]\s*[0-9.]+\s*[A-Za-z(]"#), equation.has(#"[=≈≡∝≤≥]"#),
                      !equation.has(#"(?:^|[=≈≡∝≤≥])\s*[=≈≡∝≤≥]|[=≈≡∝≤≥+\-÷−/×(（]$|^[=≈≡∝≤≥,./]|[\p{Co}\x{FFFD}]"#),
                      equation.has(#"[\p{L}]"#) else { continue }
                let sides = equation.components(separatedBy:CharacterSet(charactersIn:"=≈≡∝≤≥"))
                guard let left = sides.first?.trimmed, let right = sides.last?.trimmed, left.count <= 16,
                      left.has(#"\p{L}"#), right.has(#"\p{L}|∫|∑|√"#),
                      !left.has(#"^(?:则|当|若|如|其中|取|已知|得|所以|式中|设|按|令|即|在|和|由|求|当时|代入|假设)"#) else { continue }
                let chinese = equation.filter { $0.isLetter && !$0.isASCII && $0.unicodeScalars.contains { $0.value >= 0x3400 && $0.value < 0xa000 } }.count
                if chinese > 0 && (!equation.has(#"[+÷×*/−\-]|[（(]"#) || chinese<2 || equation.has(#"的|而|时|将|可以|为|等于|比起|若|进行|可得|得到|因此|即|取值"#)) { continue }
                if !equation.has(#"[+×*/−\-÷√∑∫^Δπ²³]|exp|ln|log"#) && !right.has(#"^[a-zA-Zα-ω]{2,8}$"#) { continue }
                if right.has(#"^[\d.]+\s*(?:[a-zA-Z%°℃]+(?:[·/^\-]\w+)*|[\p{Han}]+)$"#) { continue }
                if equation.filter({ $0=="(" || $0=="（" }).count != equation.filter({$0==")" || $0=="）"}).count { continue }
                let score: Double = chinese >= 3 ? 50 : (equation.contains("exp") || equation.contains("ln") || equation.contains("∫") ? 46 : 32)
                out.append((equation,score))
            }
        }
        return out
    }
}
