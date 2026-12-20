import Foundation
import PDFKit
import CoreGraphics

@main
struct Checks {
    static var checks = 0
    static func check(_ valid: Bool, _ title: String) throws {
        guard valid else { throw IndexError("失败 · "+title) }
        checks += 1; print("✓ "+title)
    }
    static func main() throws {
        let dir = URL(fileURLWithPath:"build/checks")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let job = Job()
        let demo = Files.resource("反应工程示例.pdf")
        let sources = try Reader.load([demo],ocr:false,job:job)
        var s = Settings()
        let c = try Engine.build(sources,settings:s,job:job)
        let map = PageMap(sources,s)
        func refs(_ t: String) -> String { map.references(c.entries.first { $0.name == t && $0.kind == .keyword }?.hits ?? []) }
        try check(c.total == 9,"读取 9 页示例")
        try check(refs("阿伦尼乌斯方程") == "1、3","阿伦尼乌斯方程的非连续页")
        try check(refs("全混流反应器") == "4–5","全混流反应器连续两页")
        try check(refs("活化能") == "1–2、9","合并范围并保留重复页")
        try check(refs("停留时间分布") == "6–8","停留时间分布连续三页")
        let dup = c.entries.first { $0.kind == .duplicate }!
        try check(map.references(dup.hits)=="2、9","发现重复页")
        try check(c.entries.contains{$0.kind == .formula && $0.name.hasPrefix("k = A")},"英文线性公式")
        try check(c.entries.filter{$0.kind == .chapter}.count == 3,"示例的三个章节起始页")
        try check(c.entries.allSatisfy { $0.name != "阿伦" && $0.name != "估计活化" },"抑制分词残片")
        try check(c.entries.first { $0.name == "全混流反应器" }!.sample.contains("出口组成"),"提取定义原句")
        try check(c.entries.filter { $0.name == "活化能" }.first?.initial == "H","中文按拼音分组")
        let paper = try Paper(c,s).render()
        let readback = PDFDocument(data:paper.data)!
        try check(readback.pageCount == 1 && readback.string!.contains("停留时间分布"),"索引 PDF 含真实文本")
        try check(abs(readback.page(at:0)!.bounds(for:.mediaBox).height-841.89) < 0.1,"纸张为 A4")
        try check(!paper.ids.contains(dup.id),"默认不打印疑似重复组")
        try paper.data.write(to:dir.appendingPathComponent("sample.pdf"))
        let csv = Export.csv(c,s,paper)
        let md = Export.markdown(c,s,paper)
        try check(csv.contains("2、9") && csv.contains("文字相同") && csv.hasPrefix("\u{feff}"),"全部候选导出 CSV")
        try check(md.contains("| 活化能 | 1–2、9 |") && !md.contains("文字相同"),"只导出选中项到 Markdown")
        try Data(md.utf8).write(to:dir.appendingPathComponent("sample.md"))
        let sample = Source(url:dir.appendingPathComponent("A.pdf"),
            pages:[Page("第一章 国际金融\n利率平价与购买力平价\n货币\n政策。ROE = 净利润 / 平均净资产"),Page("净资产收益率与资产负债率。ROE 和 ROA。")],outline:[])
        let second = Source(url:dir.appendingPathComponent("B.pdf"),pages:[Page("公司财报\n净资产收益率的分析。Roe及其使用局限。"),Page("总资产周转率")],outline:[])
        let docs = [sample,second]
        s.custom = "货币政策，ROE；未出现测试词、ROE\n公司财报"
        let custom = try Engine.build(docs,settings:s,job:job)
        try check(custom.missing == ["未出现测试词"],"多种分隔符、去重与未命中")
        try check(custom.entries.contains{$0.custom && $0.name=="货币政策" && $0.hits.count==1},"跨行中文关键词")
        try check(custom.entries.contains{$0.name=="购买力平价"} && custom.entries.contains{$0.name=="资产负债率"},"国际金融与财报术语")
        let roe = custom.entries.first { $0.name == "ROE" }!
        try check(PageMap(docs,s).references(roe.hits) == "A1–2、B1","英文大小写与多文件独立页码")
        try check(TermMatcher(["roe"]).search("heroes").isEmpty,"英文词界")
        try check(PageMap.letter(26)=="AA" && PageMap.letter(52)=="BA","文件代号跨越 Z")
        s.separate = false; s.offset = 4
        try check(PageMap(docs,s).references(roe.hits) == "5–6、7","连续编号与页码偏移")
        s.onlyCustom = true; s.selected = [.keyword];s.excluded = [roe.id]
        let pinned = try Paper(custom,s).render()
        try check(pinned.entries.count == 2 && pinned.entries.allSatisfy(\.custom),"仅打印自定义词且排除 ROE")
        let decoded = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(Project(paths:[demo.path],options:s)))
        try check(decoded.options == s && decoded.paths == [demo.path],"项目设置往返")
        let testSource = dir.appendingPathComponent("origin.pdf")
        try Data("keep".utf8).write(to:testSource)
        do { try Export.write(Data(),to:testSource,protect:[testSource]);throw IndexError("原件保护失效") }
        catch { try check(try Data(contentsOf:testSource) == Data("keep".utf8),"保护原件不被导出覆盖") }
        let pages = (0..<420).map { Page("第 \($0) 页示例") }
        let huge = Source(url:demo,pages:pages,outline:[])
        let hits = (0..<420).filter { $0%2==0 }.map { Hit(file:0,page:$0) }
        let entries = (0...310).map { i in Entry(kind:.keyword,name:"索引测试\(i)",hits:i == 0 ? hits:[Hit(file:0,page:i)],score:Double(310-i),code:"S",sample:"这是一句原文，测试打印换行。") }
        let volume = Catalog(sources:[huge],entries:entries,missing:[],warnings:[])
        s = Settings();s.limit = 2; s.large = true; s.excerpts = true; s.pinned = [entries.last!.id]
        var result = try Paper(volume,s).render()
        try check(result.pages==2 && result.entries.count < entries.count && result.ids.contains(entries.last!.id),"420 页资料，版面上限和低分固定项")
        try check(PDFDocument(data:result.data)!.string!.contains("419"),"高频关键词保留最后一页")
        s.pinned = Set(entries.map(\.id))
        result = try Paper(volume,s).render()
        try check(result.pages > 2 && result.overflow && result.entries.count == entries.count,"强制保留超页告警")
        s.limit = 0
        result = try Paper(volume,s).render()
        try check(!result.overflow && result.ids.count == entries.count,"不限页数保留全部条目")
        let collection = (0...29).map { Source(url:dir.appendingPathComponent("文件\($0+1).pdf"),pages:[Page("资料")],outline:[]) }
        let many = Catalog(sources:collection,entries:[roe],missing:[],warnings:[])
        let directory = try Paper(many,Settings()).render()
        let printed = PDFDocument(data:directory.data)!.string!
        try check(printed.contains("文件30") && printed.contains("AD"),"多于 18 份资料时仍有完整文件代号")
        var aliases = Settings();aliases.custom = "净资产收益率|ROE，阿伦尼乌斯方程|阿仑尼乌斯公式"
        let merged = try Engine.build(docs,settings:aliases,job:job)
        let mergedROE = merged.entries.first { $0.name == "净资产收益率" }!
        try check(mergedROE.hits == roe.hits && mergedROE.evidence(roe.hits[0]) == "ROE","别名合并、同页去重且保留实际命中词")
        try check(merged.missing.count == 1 && merged.missing[0].contains("阿仑尼乌斯公式"),"所有别名都未命中时报告缺失")
        let phrase = Excerpt.sentence("阿仑尼乌斯公式\n速率常数一般不受浓度影响。阿仑尼乌斯公式是建\n立在阿仑尼乌斯假说的前提下。其他内容","阿仑尼乌斯公式")
        try check(phrase == "阿仑尼乌斯公式是建立在阿仑尼乌斯假说的前提下","跨行原句优先于页内同名标题")
        try check(!Discovery.phrase("。求总转") && !Discovery.phrase("影响较大。"),"过滤句号和残句")
        let bad = Job(); bad.cancel()
        do { _ = try Engine.build(sources,settings:s,job:bad); throw IndexError("取消任务失效") }
        catch is CancellationError { try check(true,"任务可取消") }
        if CommandLine.arguments.contains("--ocr") {
            let scanned = dir.appendingPathComponent("scan.pdf")
            var rect = CGRect(x:0,y:0,width:720,height:460)
            let ctx = CGContext(scanned as CFURL,mediaBox:&rect,nil)!
            let doc = PDFDocument(url:demo)!; let page = doc.page(at:0)!
            ctx.beginPDFPage(nil);ctx.draw(Reader.raster(page,side:1950)!,in:rect);ctx.endPDFPage();ctx.closePDF();withExtendedLifetime(doc) {}
            let scan = try Reader.load([scanned],ocr:true,job:job)
            try check(scan[0].pages[0].ocr && scan[0].pages[0].text.searchKey.contains("活化能"),"无文本层中文扫描页的 Vision OCR")
        }
        print("通过 \(checks) 项检查")
    }
}
