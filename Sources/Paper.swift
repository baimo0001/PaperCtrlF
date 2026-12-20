import Foundation
import CoreGraphics
import CoreText
import AppKit

private enum Ink {
    static let text = CGColor(srgbRed:0.06,green:0.10,blue:0.13,alpha:1)
    static let accent = CGColor(srgbRed:0.00,green:0.29,blue:0.32,alpha:1)
    static let gray = CGColor(gray:0.30,alpha:1)
    static let shade = CGColor(srgbRed:0.905,green:0.946,blue:0.944,alpha:1)
    static let rule = CGColor(gray:0.79,alpha:1)
}

private struct Lettering {
    let font: CTFont
    let color: CGColor
    init(_ size: CGFloat, bold: Bool = false, color: CGColor = Ink.text, latin: Bool = false) {
        let face = latin ? (bold ? "HelveticaNeue-Bold" : "HelveticaNeue") : (bold ? "PingFangSC-Semibold" : "PingFangSC-Regular")
        font = CTFontCreateWithName(face as CFString,size,nil)
        self.color = color
    }
    func line(_ text: String) -> CTLine {
        let s = NSAttributedString(string:text, attributes:[
            .init(kCTFontAttributeName as String):font,
            .init(kCTForegroundColorAttributeName as String):color
        ])
        return CTLineCreateWithAttributedString(s)
    }
    func width(_ text: String) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line(text),nil,nil,nil)) }
    func fit(_ text: String,_ width: CGFloat) -> String {
        if self.width(text) <= width { return text }
        var lo = 0, hi = text.count
        while lo+1 < hi {
            let mid = (lo+hi)/2
            if self.width(String(text.prefix(mid))+"…") <= width { lo = mid } else { hi = mid }
        }
        return String(text.prefix(lo)) + "…"
    }
    func wrapped(_ text: String, width: CGFloat) -> [String] {
        if self.width(text) <= width { return [text] }
        var result = [String](), row = ""
        for c in text {
            if !row.isEmpty && self.width(row+String(c)) > width { result.append(row); row = "" }
            row.append(c)
        }
        if !row.isEmpty { result.append(row) }
        return result
    }
    func draw(_ ctx: CGContext,_ text: String,_ x: CGFloat,_ y: CGFloat,right: Bool=false) {
        let l = line(text)
        ctx.textPosition = CGPoint(x:x-(right ? CGFloat(CTLineGetTypographicBounds(l,nil,nil,nil)) : 0),y:Paper.height-y)
        CTLineDraw(l,ctx)
    }
}

struct Product {
    let data: Data
    let pages: Int
    let entries: [Entry]
    let candidates: Int
    let ids: Set<String>
    let pageOf: [String:Int]
    // First printed strip in PDF coordinates, for the reader only. The PDF
    // drawing, project files and exported bytes never contain a selection.
    let rowBounds: [String:CGRect]
    let overflow: Bool
    let notes: [String]
}
private struct Strip {
    let entry: Entry
    let pairs: [(String,String)]
    let excerpt: String
    var directory = false
}
private struct Placed {
    let strip: Strip
    let column: Int
    let y: CGFloat
    let head: Bool
    let initial: String
}
struct Paper {
    static let width: CGFloat = 595.276, height: CGFloat = 841.89
    let catalog: Catalog
    let settings: Settings
    let map: PageMap
    private let labelFont: Lettering, pageFont: Lettering, quoteFont: Lettering
    private let lineH: CGFloat, colW: CGFloat
    private let margin: CGFloat = 31, gutter: CGFloat = 19
    private let bottom: CGFloat = height-47
    private var tableH: CGFloat {
        let n = catalog.sources.count
        if n <= 1 || n > 18 { return 0 }
        return CGFloat((min(n,18)+2)/3)*15 + 13
    }
    init(_ catalog: Catalog,_ s: Settings) {
        self.catalog = catalog; settings = s; map = PageMap(catalog.sources,s)
        let size: CGFloat = s.large ? 11.5 : 9.7
        labelFont = Lettering(size)
        pageFont = Lettering(size-0.25,bold:true, color:Ink.accent,latin:true)
        quoteFont = Lettering(s.large ? 9.7 : 8.5,color:Ink.gray)
        lineH = s.large ? 16.1 : 13.45
        colW = (Self.width-2*margin-gutter)/2
    }
    private func measure(_ entry: Entry) -> [Strip] {
        let width = colW-20
        var lines = [(String,String)]()
        var names = labelFont.wrapped(entry.name.flat,width:width)
        let last = names.removeLast()
        lines += names.map { ($0,"") }
        let pieces = map.ranges(entry.hits)
        var remaining = width-labelFont.width(last)-9
        var text = last
        var line = ""
        for part in pieces {
            let candidate = line.isEmpty ? part : line + "、" + part
            if pageFont.width(candidate) > remaining {
                lines.append((text,line)); text = ""; remaining = width
                line = part
            } else { line = candidate }
        }
        lines.append((text,line))
        var excerpt = ""
        if settings.excerpts && entry.kind == .keyword && !entry.sample.isEmpty {
            let prefix = entry.examplePage.map { map.label($0)+"  " } ?? ""
            // Centre the printed extract on the actual hit, even in very long sentences.
            let shortened = Excerpt.sentence(entry.sample,entry.examplePage.map(entry.evidence) ?? entry.name,length:settings.large ? 20 : 24)
            excerpt = quoteFont.fit(prefix + shortened,width)
        }
        var strips = [Strip]()
        for i in stride(from:0,to:lines.count,by:26) {
            let end = min(lines.count,i+26)
            var chunk = Array(lines[i..<end])
            if i>0 { chunk.insert((labelFont.fit(entry.name+"（续）",width),""),at:0) }
            strips.append(Strip(entry:entry,pairs:chunk,excerpt:end == lines.count ? excerpt : "",directory:false))
        }
        return strips
    }

    private func arrange(_ rows: [Strip],finalPage: Int = -1,cut: CGFloat = 0) -> [[Placed]] {
        guard !rows.isEmpty else { return [] }
        var pages = [[Placed]]()
        var column = 0
        var y: CGFloat = 0
        var lastKind: Kind?, lastInitial = "", wasDirectory = false
        func start() { y = 73 + (pages.count == 1 ? tableH : 0); lastKind = nil; lastInitial = "" }
        pages.append([]); start()
        for row in rows {
            let e = row.entry
            let height = CGFloat(row.pairs.count)*lineH + 2.35 + (row.excerpt.isEmpty ? 0 : lineH-1.0)
            let end = (pages.count == finalPage && column == 0 && !pages[pages.count-1].isEmpty) ? cut : bottom
            if y+height+(e.kind != lastKind || row.directory != wasDirectory ? 22 : 0) > end {
                if column==1 { pages.append([]) }
                column = 1-column; start()
            }
            let head = lastKind != e.kind || row.directory != wasDirectory
            if head { y += 21 }
            let initial = e.kind == .keyword && lastInitial != e.initial ? e.initial : ""
            pages[pages.count-1].append(Placed(strip:row,column:column,y:y,head:head,initial:initial))
            wasDirectory = row.directory; lastKind = e.kind; lastInitial = e.initial; y += height
        }
        return pages
    }

    func render(job: Job = Job()) throws -> Product {
        let candidates = catalog.ranked(settings)
        let ids = Set(candidates.filter { $0.custom || settings.pinned.contains($0.id) }.map(\.id))
        guard !candidates.isEmpty else {
            return Product(data:Data(),pages:0,entries:[],candidates:0,ids:[],pageOf:[:],rowBounds:[:],overflow:false,notes:[])
        }
        var priority = [String:Double]()
        let kinds = Set(candidates.map(\.kind))
        let formulaLabels = Set(candidates.filter { $0.kind == .formula && $0.score >= 58 }.map(\.name))
        let allocations: [Kind:Int] = [.keyword:16,.chapter:6,.formula:4,.duplicate:3]
        // Reserve a few places for each enabled category, then share the rest by relevance.
        for kind in kinds {
            let subset = candidates.filter { $0.kind == kind }.sorted {
                $0.score == $1.score ? Engine.ordered($0,$1) : $0.score > $1.score
            }
            for (i,e) in subset.enumerated() {
                var score = e.score
                if kind == .keyword && formulaLabels.contains(e.name) && e.name.count > 3 { score -= 24 }
                if kind == .formula && e.name.has(#"[=≈∫]"#) { score -= 9 }
                if kind == .chapter && i > 42 && kinds.contains(.keyword) { score -= 15 }
                if i < (allocations[kind] ?? 0) && kinds.count > 1 { score += 100 }
                if ids.contains(e.id) { score += 10000 }
                priority[e.id] = score
            }
        }
        let byScore = candidates.sorted {
            let x = priority[$0.id]!, y = priority[$1.id]!
            if x == y { return Engine.ordered($0,$1) }
            return x > y
        }
        let maximum = settings.limit == 0 ? candidates.count : min(candidates.count,max(105*settings.limit,ids.count))
        let pool = Array(byScore.prefix(maximum))
        var measured = [String:[Strip]]()
        for item in pool { try job.check(); measured[item.id] = measure(item) }
        let order: [Kind:Int] = [.chapter:0,.keyword:1,.formula:2,.duplicate:3]
        let sorted = pool.sorted {
            if $0.kind != $1.kind { return order[$0.kind]! < order[$1.kind]! }
            return Engine.ordered($0,$1)
        }
        var directoryRows = [Strip]()
        if catalog.sources.count > 18 {
            for (i,book) in catalog.sources.enumerated() {
                let key = map.key(i,count:book.pages.count)
                let title = book.name
                let e = Entry(kind:.chapter,name:title,hits:[],score:0)
                let width = max(70,colW-32-pageFont.width(key))
                let names = labelFont.wrapped(title,width:width)
                let pairs = names.enumerated().map { ($0.element, $0.offset == 0 ? key : "") }
                directoryRows.append(Strip(entry:e,pairs:pairs,excerpt:"",directory:true))
            }
        }
        func layout(_ n: Int) -> ([Entry],[[Placed]]) {
            let selected = Set(pool.prefix(n).map(\.id))
            let rows = sorted.filter { selected.contains($0.id) }
            return (rows,arrange(directoryRows + rows.flatMap { measured[$0.id] ?? [] }))
        }
        var n = pool.count
        if settings.limit > 0 {
            var lo = max(1,ids.count), hi = pool.count
            while lo < hi {
                try job.check()
                let mid = (lo+hi+1)/2
                if layout(mid).1.count <= settings.limit { lo = mid } else { hi = mid-1 }
            }
            n = lo
        }
        var (rows,pages) = layout(n)
        if let last = pages.last, last.count >= 6 {
            // Balance a sparse final sheet without breaking entries across columns.
            let start: CGFloat = 73 + (pages.count == 1 ? tableH : 0)
            func endOf(_ item: Placed) -> CGFloat {
                item.y + CGFloat(item.strip.pairs.count)*lineH + 2.35 + (item.strip.excerpt.isEmpty ? 0 : lineH-1)
            }
            if let left = last.last(where: { $0.column == 0 }) {
                let leftDepth = endOf(left)-start
                let rightDepth = last.last(where: { $0.column == 1 }).map { endOf($0)-start } ?? 0
                if leftDepth - rightDepth > lineH * 3 {
                    let cuts = start + (leftDepth + rightDepth)/2 + 13
                    let balanced = arrange(pages.flatMap { $0.map(\.strip) },finalPage:pages.count,cut:cuts)
                    if balanced.count == pages.count { pages = balanced }
                }
            }
        }
        let overflow = settings.limit > 0 && pages.count > settings.limit
        var targets = [String:Int]()
        var bounds = [String:CGRect]()
        var rect = CGRect(x:0,y:0,width:Self.width,height:Self.height)
        let buffer = NSMutableData()
        guard let out = CGDataConsumer(data:buffer as CFMutableData),
              let ctx = CGContext(consumer:out,mediaBox:&rect,[kCGPDFContextTitle:catalog.title(settings)+" · 速查索引",kCGPDFContextCreator:"PaperCtrlF"] as CFDictionary)
        else { throw IndexError("无法建立索引 PDF。") }
        let notes = catalog.sources.enumerated().map { map.key($0.offset,count:$0.element.pages.count)+"  "+$0.element.name }
        for (p,page) in pages.enumerated() {
            if p%4 == 0 { try job.check() }
            ctx.beginPDFPage(nil)
            drawSheet(ctx,page:page,index:p,total:pages.count,items:rows.count)
            for item in page where !item.strip.directory {
                let id = item.strip.entry.id
                guard targets[id] == nil else { continue }
                targets[id] = p
                let height = lineH * CGFloat(item.strip.pairs.count)
                bounds[id] = CGRect(x:margin + CGFloat(item.column)*(colW+gutter) + 14,
                                    y:Self.height - item.y - height, width:colW-14, height:height+0.5)
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return Product(data:buffer as Data,pages:pages.count,entries:rows,candidates:candidates.count,ids:Set(rows.map(\.id)),pageOf:targets,rowBounds:bounds,overflow:overflow,notes:notes)
    }

    private func drawSheet(_ c: CGContext,page: [Placed],index: Int,total: Int,items: Int) {
        let right = Self.width-margin
        func fill(_ x: CGFloat,_ y: CGFloat,_ width: CGFloat,_ height: CGFloat,_ color: CGColor) {
            c.setFillColor(color)
            c.fill(CGRect(x:x,y:Self.height-y-height,width:width,height:height))
        }
        let title = Lettering(18,bold:true)
        let small = Lettering(8.7,color:Ink.gray)
        let tag = Lettering(9.5,bold:true,color:Ink.accent,latin:true)
        let body = Lettering(9.0)
        let section = Lettering(9.3,bold:true,color:Ink.accent)
        let numbers = Lettering(12,bold:true,color:Ink.accent,latin:true)
        title.draw(c,title.fit(catalog.title(settings).flat,385),margin,41)
        section.draw(c,"速查索引",right-53,39,right:true)
        numbers.draw(c,String(format:"%02d / %02d",index+1,total),right,39,right:true)
        small.draw(c,map.explanation + "   ·   \(catalog.sources.count) 份资料，\(catalog.total) 页   ·   \(items) 条索引",margin,58)
        let keywords = page.filter { $0.strip.entry.kind == .keyword }
        if let start = keywords.first?.strip.entry.initial, let end = keywords.last?.strip.entry.initial {
            tag.draw(c,start==end ? start : start+"   –   "+end,right,58,right:true)
        }
        fill(margin,65,right-margin,1.05,Ink.accent)
        if index == 0 && tableH > 0 {
            let cell = (right-margin+8)/3
            for (i,source) in catalog.sources.prefix(18).enumerated() {
                let x = margin+CGFloat(i%3)*cell, y = 81+CGFloat(i/3)*15
                let key = map.key(i,count:source.pages.count)
                tag.draw(c,key,x,y)
                let gap = max(15,tag.width(key)+7)
                body.draw(c,body.fit(source.name,cell-gap-8),x+gap,y)
            }
        }
        let top = 73 + (index == 0 ? tableH : 0)
        if page.contains(where:{$0.column == 1}) { fill(Self.width/2,top,0.45,bottom-top,Ink.rule) }
        for item in page {
            let strip = item.strip
            let x = margin+CGFloat(item.column)*(colW+gutter), y = item.y
            if item.head {
                fill(x,y-20,colW,16,Ink.shade)
                let title: String
                if strip.directory { title = "文件对照   /   按导入顺序" } else { switch strip.entry.kind {
                case .keyword: title = "关键词   /   拼音 A–Z"
                case .chapter: title = "章节   /   按出现顺序"
                case .formula: title = "公式线索   /   请核对原式"
                case .duplicate: title = "疑似重复   /   保留原页"
                }}
                section.draw(c,title,x+5,y-8.8)
                section.draw(c,strip.directory ? "编号" : "所在页码",x+colW-4,y-8.8,right:true)
            } else { fill(x+16,y-1.65,colW-17,0.27,Ink.rule) }
            let baseline = y+lineH-3
            if !item.initial.isEmpty { tag.draw(c,item.initial,x+2,baseline) }
            for (i,pair) in strip.pairs.enumerated() {
                let pos = baseline+CGFloat(i)*lineH
                labelFont.draw(c,pair.0,x+16,pos)
                pageFont.draw(c,pair.1,x+colW-2,pos,right:true)
            }
            if !strip.excerpt.isEmpty { quoteFont.draw(c,strip.excerpt,x+16,baseline+CGFloat(strip.pairs.count)*lineH-1) }
        }
        fill(margin,Self.height-40,right-margin,0.65,Ink.rule)
        tag.draw(c,"PaperCtrlF",margin,Self.height-26)
        let guide = map.separate ? (catalog.sources.count > 18 ? "文件代号见卷首对照表" : "文件代号见第 1 页") + "  ·  A3–5 表示 A 文件第 3 至 5 页" : "连续页码用短横线连接  ·  索引页不计入资料页码"
        small.draw(c,guide,right,Self.height-26,right:true)
    }
}
