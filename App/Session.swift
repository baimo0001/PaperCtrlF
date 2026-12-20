import SwiftUI
import PDFKit
import UniformTypeIdentifiers

enum OutputKind: String {
    case pdf, markdown = "md", table = "csv", project = "paperctrlf"
    var label: String {
        switch self {
        case .pdf: return "速查索引"
        case .markdown: return "索引"
        case .table: return "全部条目"
        case .project: return "索引项目"
        }
    }
}
enum Panel: String,Identifiable { case terms, diagnostics, help, sources; var id: String { rawValue } }
enum Scope: String, CaseIterable { case all = "全部", printed = "已排入", left = "未排入", pinned = "已固定", hidden = "已排除" }

@MainActor
final class Session: ObservableObject {
    @Published var catalog: Catalog?
    @Published var product: Product?
    @Published var settings = Settings()
    @Published var query = ""
    @Published var category: Kind = .keyword
    @Published var scope: Scope = .all
    @Published var selectedID: String?
    @Published var original = false
    @Published var printPage = 0
    @Published var hitNumber = 0
    @Published var progress: Double = 0
    @Published var stage = ""
    @Published var processing = false
    @Published var rendering = false
    @Published var message: String?
    @Published var savedURL: URL?
    @Published var panel: Panel?
    @Published var showSettings = false
    @Published var columns: NavigationSplitViewVisibility = .all
    @Published var focusSearch = 0
    @Published var resetPrompt = false
    @Published var example = false
    private var active: Job?
    private var redraw: Job?
    private var pendingURLs = [URL]()
    private var clearBanner: Task<Void,Never>?

    var urls: [URL] { catalog?.sources.map(\.url) ?? [] }
    var selected: Entry? { catalog?.entries.first { $0.id == selectedID } }
    var hasProduct: Bool { (product?.pages ?? 0) > 0 && !rendering && !processing }
    var title: String { catalog?.title(settings) ?? "PaperCtrlF" }
    var map: PageMap { PageMap(catalog?.sources ?? [],settings) }
    var warnings: [String] {
        guard let c = catalog else { return [] }
        var notes = c.warnings
        if !c.missing.isEmpty { notes.insert("没有匹配到以下词语。请核对原文写法或检查扫描页。\n"+c.missing.joined(separator:"、"),at:0) }
        let count = c.sources.flatMap(\.pages).filter(\.ocr).count
        if count > 0 { notes.append("\(count) 页使用了本机文字识别。请检查数字、术语与公式。") }
        if product?.overflow == true { notes.insert("固定条目或文件对照超出页数上限，已保留全部固定内容。可减少固定项或关闭原句节选。",at:0) }
        if c.entries.isEmpty { notes.insert("没有找到可用条目。请添加关键词或开启扫描页识别。",at:0) }
        return notes
    }
    var visible: [Entry] {
        let term = query.searchKey
        var rows = catalog?.entries.filter { entry in
            guard entry.kind == category else { return false }
            let inside = product?.ids.contains(entry.id) ?? false
            switch scope {
            case .all: break
            case .printed: if !inside { return false }
            case .left: if inside { return false }
            case .pinned: if !settings.pinned.contains(entry.id) && !entry.custom { return false }
            case .hidden: if !settings.excluded.contains(entry.id) { return false }
            }
            return term.isEmpty || entry.name.searchKey.contains(term) || entry.code.lowercased().contains(term) || entry.matched.values.contains(where: { $0.searchKey.contains(term) })
        } ?? []
        // Prioritize the literal name in the on-screen list only. A shorter
        // concept may also occur inside an earlier term in pinyin order.
        if !term.isEmpty, let exact = rows.firstIndex(where: { $0.name.searchKey == term }), exact > 0 {
            let match = rows.remove(at:exact)
            rows.insert(match,at:0)
        }
        return rows
    }

    func select(_ id: String?) {
        selectedID = id; hitNumber = 0
        if let id, let p = product?.pageOf[id] { printPage = p }
        else if id != nil { original = true }
    }
    func changeCategory(_ kind: Kind) {
        category = kind; query = ""; scope = .all
        let rows = visible
        select(rows.first { product?.ids.contains($0.id) == true }?.id ?? rows.first?.id)
    }
    func reset() {
        active?.cancel(); redraw?.cancel(); active = nil; redraw = nil
        processing = false; rendering = false; catalog = nil; product = nil; savedURL = nil
        original = false; settings = Settings(); example = false
        showSettings = false; columns = .all
        selectedID = nil; printPage = 0; query = ""; hitNumber = 0; scope = .all; category = .keyword
    }
    func choose(openProject: Bool = false) {
        guard !processing else { return }
        let dialog = NSOpenPanel()
        dialog.title = openProject ? "打开索引项目" : "选择复习资料"
        dialog.prompt = openProject ? "打开" : "添加"
        dialog.allowedContentTypes = openProject ? [UTType(filenameExtension:"paperctrlf") ?? .json] : [.pdf]
        dialog.allowsMultipleSelection = !openProject
        if dialog.runModal() == .OK { receive(dialog.urls) }
    }
    func demo() {
        let url = Files.resource("反应工程示例.pdf")
        start([url],options:Settings(),refresh:true,sample:true)
    }
    func receive(_ paths: [URL]) {
        if processing { pendingURLs.append(contentsOf:paths); return }
        if let url = paths.first(where:{$0.pathExtension.lowercased()=="paperctrlf"}) {
            do {
                let p = try JSONDecoder().decode(Project.self,from:Data(contentsOf:url))
                guard !p.paths.isEmpty, p.paths.allSatisfy({$0.lowercased().hasSuffix(".pdf")}), (0...3).contains(p.options.limit),
                      (-9999...9999).contains(p.options.offset), p.options.customTerms.allSatisfy({ $0.count <= 200 }) else { throw IndexError("项目的文件列表或排版设置无效。") }
                start(p.paths.map { URL(fileURLWithPath:$0) },options:p.options,refresh:true)
            } catch { message = "项目读取失败。\n" + error.localizedDescription }
            return
        }
        let additions = paths.filter { $0.isFileURL && $0.pathExtension.lowercased()=="pdf" }
        guard !additions.isEmpty else { message = "请拖入 PDF 或 PaperCtrlF 项目。"; return }
        var next = example ? [] : urls
        let count = next.count
        for path in additions where !next.contains(path.standardizedFileURL) { next.append(path.standardizedFileURL) }
        if next.count == count { message = "所选 PDF 已在资料列表中。"; return }
        start(next,options:example ? Settings() : settings)
    }
    func start(_ paths: [URL], options s: Settings,refresh: Bool=false,sample: Bool=false) {
        if paths.isEmpty { reset(); return }
        active?.cancel(); redraw?.cancel(); redraw = nil; rendering = false
        processing = true; stage = "读取资料"; progress = 0; savedURL = nil
        let job = Job { [weak self] label,p in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.processing else { return }
                self.stage = label; self.progress = p
            }
        }
        active = job
        var cache = [URL:Source]()
        if !refresh && s.ocr == settings.ocr { for b in catalog?.sources ?? [] { cache[b.url] = b } }
        let previous = cache
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { () throws -> (Catalog,Product) in
                let sources = try Reader.load(paths,ocr:s.ocr,job:job,cache:previous)
                let catalog = try Engine.build(sources,settings:s,job:job)
                job.progress("生成 A4 预览",0.99)
                return (catalog,try Paper(catalog,s).render(job:job))
            }
            DispatchQueue.main.async {
                guard self.active === job else { return }
                self.active = nil; self.processing = false
                switch result {
                case .success(let (c,product)):
                    self.catalog = c; self.settings = s; self.product = product; self.example = sample
                    self.changeCategory(Kind.allCases.first { (c.counts[$0] ?? 0) > 0 } ?? .keyword)
                    self.printPage = self.selectedID.flatMap { product.pageOf[$0] } ?? 0; self.original = false
                case .failure(let error):
                    if !(error is CancellationError) { self.message = error.localizedDescription }
                    if self.catalog != nil { self.reflow() }
                }
                if !self.pendingURLs.isEmpty {
                    let paths = self.pendingURLs; self.pendingURLs = []
                    self.receive(paths)
                }
            }
        }
    }
    func cancel() { pendingURLs = []; active?.cancel(); stage = "正在取消…" }
    func update(_ f: (inout Settings)->Void) {
        var copy = settings; f(&copy)
        copy.offset = max(-9999,min(9999,copy.offset))
        guard copy != settings else { return }
        settings = copy
        reflow()
    }
    func reflow() {
        guard let c = catalog, !processing else { return }
        redraw?.cancel()
        let job = Job(), s = settings
        redraw = job; rendering = true; savedURL = nil
        DispatchQueue.global(qos:.userInitiated).asyncAfter(deadline:.now()+0.15) {
            let result = Result { try Paper(c,s).render(job:job) }
            DispatchQueue.main.async {
                guard self.redraw === job else { return }
                self.rendering = false; self.redraw = nil
                switch result {
                case .success(let product):
                    self.product = product
                    self.printPage = self.selectedID.flatMap { product.pageOf[$0] } ?? min(self.printPage,max(0,product.pages-1))
                case .failure(let error):
                    self.product = nil
                    if !(error is CancellationError) { self.message = error.localizedDescription }
                }
            }
        }
    }
    func pin(_ item: Entry) {
        update { s in
            if s.pinned.contains(item.id) { s.pinned.remove(item.id) }
            else {
                s.pinned.insert(item.id); s.excluded.remove(item.id); s.selected.insert(item.kind)
            }
        }
    }
    func exclude(_ item: Entry) {
        update { s in
            if s.excluded.contains(item.id) { s.excluded.remove(item.id) }
            else { s.excluded.insert(item.id); s.pinned.remove(item.id) }
        }
    }
    func save(_ type: OutputKind) {
        guard let catalog, let product else { return }
        let dialog = NSSavePanel()
        dialog.title = type == .project ? "保存索引项目" : "导出" + type.label
        dialog.canCreateDirectories = true
        let ext = type.rawValue
        dialog.allowedContentTypes = [UTType(filenameExtension:ext) ?? .data]
        dialog.nameFieldStringValue = title.regex(#"[/:\n]"#,"-").shortened(64) + "－" + type.label + "." + ext
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            let data: Data
            switch type {
            case .pdf: data = product.data
            case .table: data = Data(Export.csv(catalog,settings,product).utf8)
            case .markdown: data = Data(Export.markdown(catalog,settings,product).utf8)
            case .project:
                data = try JSONEncoder().encode(Project(paths:urls.map(\.path),options:settings))
            }
            try Export.write(data,to:url,protect:urls)
            savedURL = url; clearBanner?.cancel()
            clearBanner = Task {
                try? await Task.sleep(nanoseconds:8_000_000_000)
                if !Task.isCancelled { savedURL = nil }
            }
        } catch { message = error.localizedDescription }
    }
    func printIndex() {
        guard hasProduct, let product, let doc = PDFDocument(data:product.data) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.paperSize = NSSize(width:Paper.width,height:Paper.height)
        let op = doc.printOperation(for:info,scalingMode:.pageScaleDownToFit,autoRotate:true)
        op?.showsPrintPanel = true
        op?.run()
    }
}

// Explicit wrapper for builds with only the command line tools installed.
typealias LocalState<Value> = SwiftUI.State<Value>
