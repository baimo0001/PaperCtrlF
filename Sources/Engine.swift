import Foundation

enum Duplicates {
    // Use equality for sparse page rasters and short texts. For long pages,
    // compare sets of adjacent triples so a different page number can be ignored.
    static func analyze(_ books: [Source], job: Job) throws -> [Entry] {
        struct Group { var hits: [Hit]; let text: String; let triples: Set<UInt64>; var similar = false }
        var groups = [Group](), exact = [String:Int](), pictures = [Data:Int]()
        var inverted = [UInt64:[Int]]()
        for (file,source) in books.enumerated() {
            for (index,page) in source.pages.enumerated() {
                try job.check()
                let hit = Hit(file:file,page:index)
                let key = page.text.regex(#"(?m)^(?:第\s*)?\d{1,5}\s*(?:页)?[ \t]*$"#).searchKey
                if let bytes = page.thumbnail, !bytes.isEmpty, bytes.contains(where:{$0<200}) {
                    if let id = pictures[bytes] { groups[id].hits.append(hit); continue }
                    if key.count < 30 {
                        pictures[bytes] = groups.count
                        groups.append(Group(hits:[hit],text:"图像相同",triples:[])); continue
                    }
                }
                guard key.count >= 18 else { continue }
                if let id = exact[key] { groups[id].hits.append(hit); continue }
                var shingles = Set<UInt64>(), matched: Int?
                if key.count >= 85 {
                    let a = Array(key.unicodeScalars)
                    for i in 2..<a.count {
                        let value = UInt64(a[i-2].value)<<42 | UInt64(a[i-1].value)<<21 | UInt64(a[i].value)
                        shingles.insert(value)
                    }
                    var votes = [Int:Int]()
                    for v in shingles {
                        for n in inverted[v] ?? [] { votes[n,default:0] += 1 }
                    }
                    for id in votes.keys.sorted() {
                        let overlap = votes[id]!
                        let union = shingles.count+groups[id].triples.count-overlap
                        if Double(overlap) >= 0.89 * Double(union) { matched = id; break }
                    }
                }
                if let id = matched {
                    exact[key] = id; groups[id].similar = true; groups[id].hits.append(hit)
                } else {
                    exact[key] = groups.count
                    for v in shingles { inverted[v,default:[]].append(groups.count) }
                    groups.append(Group(hits:[hit],text:"文字相同",triples:shingles))
                }
            }
        }
        return groups.filter { $0.hits.count > 1 }.enumerated().map { i,g in
            let title = (g.similar ? "文字近似" : g.text) + " · \(i+1)"
            return Entry(kind:.duplicate,name:title,hits:g.hits,score:40)
        }
    }
}

enum Excerpt {
    // Prefer a sentence with a definition over a short running header on the same page.
    static func sentence(_ text: String, _ name: String, length: Int = 180) -> String {
        guard !name.isEmpty && name.count <= 200 else { return text.flat.shortened(length) }
        let options: String.CompareOptions = [.caseInsensitive,.widthInsensitive]
        var best: Range<String.Index>?, high = -10000
        var start = text.startIndex
        for _ in 0..<16 {
            guard start < text.endIndex, let hit = text.range(of:name,options:options,range:start..<text.endIndex) else { break }
            let line = text[hit.upperBound...].prefix(50).prefix { $0 != "\n" }
            let definition = ["是","为","指","表示","称为","等于","描述","随","用于","定义"].contains { line.prefix(8).contains($0) }
            let score = min(14,line.count) + (definition ? 16 : 0) + (line.contains("。") ? 12 : 0)
            if score > high { best = hit; high = score }
            if score >= 42 { break }
            start = hit.upperBound
        }
        if best == nil {
            let pattern = name.filter{ !$0.isWhitespace }.map { NSRegularExpression.escapedPattern(for:String($0)) }.joined(separator:#"\s*"#)
            best = text.range(of:pattern,options:[.regularExpression,.caseInsensitive])
        }
        guard let range = best else { return text.flat.shortened(length) }
        let ends: Set<Character> = ["。","！","？","；","!","?",";"]
        let before = text[..<range.lowerBound].suffix(length).reversed().prefix { !ends.contains($0) }
        let after = text[range.upperBound...].prefix(length).prefix { !ends.contains($0) }
        var left = String(before.reversed()), right = String(after)
        if let sep = left.lastIndex(of:"\n") {
            let previous = left[..<sep].split(separator:"\n").last?.count ?? 0
            if previous < 27 || left[sep...].count > 14 || sep == left.index(before:left.endIndex) {
                left = String(left[left.index(after:sep)...])
            }
        }
        if let sep = right.firstIndex(of:"\n") {
            let firstLine = right[..<sep]
            let nextLine = right[right.index(after:sep)...].prefix { $0 != "\n" }
            let heading = left.trimmed.isEmpty && firstLine.isEmpty
            let pageNumber = !nextLine.isEmpty && nextLine.allSatisfy(\.isNumber)
            let nextHeading = String(nextLine).has(#"^(?:第.{1,5}[章节]|[一二三四五六七八九十]+、|例\s*\d+)"#)
            if heading || pageNumber || nextHeading { right = String(firstLine) }
        }
        func joined(_ value: String) -> String {
            value.regex(#"(?<=\p{Han})\s+(?=\p{Han})"#).flat
        }
        let a = joined(left), b = joined(right), word = joined(String(text[range]))
        let budget = max(0,length-word.count)
        let take = min(a.count,max(budget/3,budget-b.count))
        let leading = a.count > take ? "…" : ""
        let tail = b.count > budget-take ? "…" : ""
        let l = String(a.suffix(take)), r = String(b.prefix(budget-take))
        let lspace = left.last?.isWhitespace == true && !l.isEmpty && word.first?.isASCII == true ? " " : ""
        let rspace = right.first?.isWhitespace == true && !r.isEmpty && word.last?.isASCII == true ? " " : ""
        return leading + l + lspace + word + rspace + r + tail
    }
}

enum Engine {
    static func build(_ books: [Source], settings: Settings, job: Job) throws -> Catalog {
        let pages = books.reduce(0) { $0+$1.pages.count }
        guard pages > 0 else { throw IndexError("没有找到 PDF 页面。") }
        guard !Discovery.known.isEmpty else { throw IndexError("未找到内置术语表。请重新打开完整的应用包。") }
        let discovered = try Discovery.candidates(books,job:job)
        let groups = settings.groups
        let custom = groups.flatMap { $0 }
        var names = [String](), weights = [Double](), keys = [String](), used = Set<String>()
        func add(_ name: String, _ weight: Double) {
            let key = name.searchKey
            guard !key.isEmpty, used.insert(key).inserted else { return }
            names.append(name); keys.append(key); weights.append(weight)
        }
        for name in custom { add(name,1000) }
        for name in Discovery.known { add(name,42+min(9,Double(name.count-2)*2)) }
        for (name,weight) in discovered { add(name,weight) }
        let matcher = TermMatcher(keys)
        var hits = Array(repeating:[Hit](),count:names.count)
        var counts = Array(repeating:0,count:names.count)
        var chapters = [String:Set<Hit>](), formulas = [String:(Double,Set<Hit>)]()
        var chapterScores = [String:Double]()
        var warnings = [String]()
        var index = 0
        for (file,source) in books.enumerated() {
            for item in Discovery.chapters(source,file:file) {
                chapters[item.name,default:[]].formUnion(item.hits)
                chapterScores[item.name] = item.score
            }
            let sparse = source.pages.indices.filter { source.pages[$0].sparse }.map { String($0+1) }
            if !sparse.isEmpty {
                warnings.append("\(source.name) 有 \(sparse.count) 页文字很少，请核对文件内第 \(sparse.prefix(16).joined(separator:"、"))\(sparse.count>16 ? " 等" : "") 页。")
            }
            for (j,page) in source.pages.enumerated() {
                try job.check()
                index += 1
                if index%6 == 0 { job.progress("核对页码 · \(index) / \(pages)",0.76+0.16*Double(index)/Double(pages)) }
                let hit = Hit(file:file,page:j)
                for (id,n) in matcher.search(page.text) {
                    hits[id].append(hit); counts[id] += n
                }
                for (name,weight) in Discovery.formulas(page.text) {
                    formulas[name,default:(weight,[])].1.insert(hit)
                }
            }
        }
        var entries = [Entry](), missing = [String]()
        // Short subwords produced by segmentation often have exactly the same
        // hits as a full technical term. Retain explicitly requested terms.
        var complete = [[Hit]:[String]]()
        for i in names.indices where !hits[i].isEmpty && weights[i] >= 42 && names[i].count >= 3 {
            complete[hits[i],default:[]].append(names[i])
        }
        let positions = Dictionary(uniqueKeysWithValues:keys.enumerated().map { ($0.element,$0.offset) })
        for group in groups {
            var matches = [Hit:String]()
            for term in group {
                guard let id = positions[term.searchKey] else { continue }
                for hit in hits[id] where matches[hit] == nil { matches[hit] = term }
            }
            if matches.isEmpty { missing.append(group.joined(separator:" / ")); continue }
            let name = group[0]
            entries.append(Entry(kind:.keyword,name:name,hits:matches.keys.sorted(),score:1000,
                                 custom:true,code:name.pinyin,matched:matches))
        }
        for id in names.indices {
            let manual = weights[id] > 900
            let found = hits[id]
            if found.isEmpty { continue }
            if weights[id] < 42, let stronger = complete[found],
               stronger.contains(where: { $0.count > names[id].count && $0.contains(names[id]) }) { continue }
            let freq = Double(found.count)/Double(pages)
            let boost = ["活化能","阿伦尼乌斯方程","阿仑尼乌斯公式","全混流反应器","停留时间分布","催化裂化","辛烷值","净资产收益率","购买力平价"].contains(names[id]) ? 12.0 : 0
            let score = boost + weights[id] + min(14,log(1+Double(counts[id]))*4) + min(5,Double(found.count)) - (freq > 0.35 && pages > 10 && !manual ? 12 : 0)
            let name = names[id]
            if !manual { entries.append(Entry(kind:.keyword,name:name,hits:found,score:score,code:name.pinyin)) }
            if name.count >= 4 && name.has(#"方程式?$|公式$|定律$|恒等式$|函数$|定理$"#) {
                formulas[name] = (72,Set(found))
            }
        }
        for (name,positions) in chapters {
            entries.append(Entry(kind:.chapter,name:name,hits:positions.sorted(),score:chapterScores[name] ?? 40))
        }
        for (name,item) in formulas {
            entries.append(Entry(kind:.formula,name:name,hits:item.1.sorted(),score:item.0 + min(10,Double(item.1.count)*2)))
        }
        job.progress("检查重复页面",0.93)
        entries += try Duplicates.analyze(books,job:job)
        job.progress("整理原句和索引",0.97)
        for i in entries.indices {
            try job.check()
            let row = entries[i]
            var best = "", maxScore = -Double.infinity
            for hit in row.hits.prefix(5) {
                let raw = books[hit.file].pages[hit.page].text
                let sentence = Excerpt.sentence(raw,row.evidence(hit),length:110)
                let score = (sentence.has(#"是指|指的是|定义|称为|又称|等于|表示|用于|指[\p{Han}]|是[\p{Han}]"#) ? 24.0 : 0.0)
                    + min(10,Double(sentence.count)/3) - (sentence.contains("索引") || sentence.contains("目录") ? 15 : 0)
                if score > maxScore { best = sentence; maxScore = score; entries[i].examplePage = hit }
            }
            entries[i].sample = best
        }
        entries.sort(by:ordered)
        return Catalog(sources:books,entries:entries,missing:missing,warnings:warnings)
    }

    static func ordered(_ x: Entry,_ y: Entry) -> Bool {
        if x.kind != y.kind { return x.kind.rawValue < y.kind.rawValue }
        if x.kind == .keyword { return (x.code,x.name) < (y.code,y.name) }
        return (x.hits[0],x.name) < (y.hits[0],y.name)
    }
}
