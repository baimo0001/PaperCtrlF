import Foundation

enum Export {
    static func markdown(_ catalog: Catalog,_ settings: Settings,_ product: Product) -> String {
        let map = PageMap(catalog.sources,settings)
        func cell(_ text: String) -> String { text.flat.replacingOccurrences(of:"|",with:"｜").replacingOccurrences(of:"$",with:"＄") }
        var output = "# \(cell(catalog.title(settings))) · 速查索引\n\n\(map.explanation)。共 \(catalog.total) 页资料，选录 \(product.entries.count) 条。\n\n"
        if catalog.sources.count > 1 {
            output += "## 资料顺序\n\n"
            for line in product.notes { output += "- " + cell(line) + "\n" }
            output += "\n"
        }
        for kind in [Kind.chapter,.keyword,.formula,.duplicate] {
            let rows = product.entries.filter { $0.kind == kind }
            if rows.isEmpty { continue }
            let excerpts = settings.excerpts && kind == .keyword
            output += "## \(kind.rawValue)\n\n"
            if kind == .formula { output += "以下为公式线索，符号、上下标与分式请核对原页。\n\n" }
            output += excerpts ? "| 词条 | 所在页码 | 原句节选 |\n| --- | --- | --- |\n" : "| 条目 | 所在页码 |\n| --- | --- |\n"
            for row in rows {
                output += "| " + cell(row.name) + " | " + map.references(row.hits) + " |"
                if excerpts { output += " " + cell(row.sample) + " |" }
                output += "\n"
            }
            output += "\n"
        }
        return output
    }
    static func csv(_ catalog: Catalog,_ settings: Settings,_ product: Product) -> String {
        let map = PageMap(catalog.sources,settings)
        func row(_ fields:[String]) -> String {
            fields.map { field in
                var t = field.flat
                if let start = t.first, "=+-@＝＋－＠".contains(start) { t = "'"+t }
                return "\"" + t.replacingOccurrences(of:"\"",with:"\"\"") + "\""
            }.joined(separator:",") + "\r\n"
        }
        var output = "\u{feff}" + row(["类别","条目","所在页码","命中页数","示例页","原句节选","本次打印","资料对应"])
        for e in catalog.entries {
            let files = Set(e.hits.map(\.file)).sorted().map { product.notes.indices.contains($0) ? product.notes[$0] : catalog.sources[$0].name }
            output += row([e.kind.rawValue,e.name,map.references(e.hits),String(e.hits.count),e.examplePage.map(map.label) ?? "",e.sample,product.ids.contains(e.id) ? "是" : "否",files.joined(separator:" / ")])
        }
        return output
    }
    static func write(_ data: Data,to url: URL,protect sources: [URL]) throws {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        let file = try? resolved.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier
        for source in sources {
            let id = try? source.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier
            if resolved == source.standardizedFileURL.resolvingSymlinksInPath() ||
                (file != nil && id != nil && file!.isEqual(id)) {
                throw IndexError("这个文件是当前资料之一。请换一个文件名，以免覆盖原件。")
            }
        }
        try data.write(to:url,options:.atomic)
    }
}
