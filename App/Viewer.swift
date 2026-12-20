import SwiftUI
import PDFKit

struct Detail: View {
    @EnvironmentObject var app: Session
    @LocalState private var zoom = 1.0

    var body: some View {
        let entry = app.selected
        let total = app.original ? entry?.hits.count ?? 0 : app.product?.pages ?? 0
        let current = app.original ? app.hitNumber : app.printPage
        VStack(spacing:0) {
            if app.original {
                if let entry, let c = app.catalog, entry.hits.indices.contains(app.hitNumber) {
                    OriginalPage(entry:entry,hit:entry.hits[app.hitNumber],catalog:c,zoom:zoom)
                } else {
                    placeholder("选择词条查看原页",symbol:"doc.text.magnifyingglass")
                }
            } else if let p = app.product, p.pages > 0 {
                let row = entry.flatMap { p.pageOf[$0.id] == current ? p.rowBounds[$0.id] : nil }
                SinglePage(data:p.data,url:nil,index:current,term:"",zoom:zoom,row:row)
                    .padding(.horizontal,Spacing.edge).padding(.top,Spacing.edge)
                    .accessibilityLabel("索引预览，第 \(current+1) 页，共 \(total) 页")
            } else {
                placeholder("还没有排入词条",symbol:"doc.plaintext")
            }
            if total > 0 { pageTools(current:current,total:total) }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
         .background(Palette.canvas.ignoresSafeArea())
         .onChange(of:app.original) { _,original in
             zoom = 1
             if !original, let id = app.selectedID, let page = app.product?.pageOf[id] {
                 app.printPage = page
             }
         }
    }

    private func pageTools(current:Int,total:Int) -> some View {
        HStack(spacing:Spacing.related) {
            if app.original {
                Text("命中页").font(TypeStyle.label).foregroundStyle(Palette.detail)
                    .frame(maxWidth:.infinity,alignment:.leading)
            } else if app.product?.overflow == true {
                Button { app.panel = .diagnostics } label: {
                    Label("已超页",systemImage:"exclamationmark.triangle")
                }.help("超过页数上限，查看原因").frame(maxWidth:.infinity,alignment:.leading)
            } else {
                Menu {
                    Picker("页数上限",selection:Binding(get:{app.settings.limit},set:{ n in app.update { $0.limit = n } })) {
                        ForEach(1...3,id:\.self) { Text("最多 \($0) 页").tag($0) }
                        Text("不限页数").tag(0)
                    }
                } label: {
                    Label(app.settings.limit == 0 ? "不限页数" : "最多 \(app.settings.limit) 页",systemImage:"doc")
                }.fixedSize().menuStyle(.borderlessButton).help("A4 索引的页数上限")
                 .frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack(spacing:Spacing.small) {
                arrow(-1).disabled(current<=0)
                Text("\(total == 0 ? 0 : current+1) / \(total)")
                    .font(TypeStyle.number).fixedSize().frame(minWidth:48)
                    .accessibilityLabel("第 \(total == 0 ? 0 : current+1) 页，共 \(total) 页")
                arrow(1).disabled(current+1>=total)
            }
            Menu {
                Picker("缩放",selection:$zoom) {
                    Text("适合窗口").tag(1.0)
                    Text("放大至 1.5 倍").tag(1.5)
                    Text("放大至 2 倍").tag(2.0)
                    Text("放大至 3 倍").tag(3.0)
                }
            } label: {
                Label(zoom == 1 ? "适合窗口" : "\(zoom.formatted()) 倍",systemImage:"plus.magnifyingglass")
            }.menuStyle(.borderlessButton).fixedSize().help("调整预览大小")
             .disabled(total == 0).frame(maxWidth:.infinity,alignment:.trailing)
        }.buttonStyle(.borderless)
         .padding(.horizontal,Spacing.edge).frame(height:Spacing.bar)
    }
    private func arrow(_ delta:Int) -> some View {
        Button {
            if app.original { app.hitNumber += delta }
            else { app.printPage += delta }
        } label: {
            Image(systemName:delta < 0 ? "chevron.left" : "chevron.right")
                .frame(width:Spacing.tool,height:Spacing.tool).contentShape(Rectangle())
        }.tint(Palette.ink).accessibilityLabel(delta < 0 ? "上一页" : "下一页")
         .help(delta < 0 ? "上一页" : "下一页")
    }
    private func placeholder(_ message:String,symbol:String) -> some View {
        VStack(spacing:Spacing.row) {
            Image(systemName:symbol).font(TypeStyle.symbol).foregroundStyle(Palette.detail).accessibilityHidden(true)
            Text(message).font(TypeStyle.section)
            if !app.original {
                Button("选择打印内容") { app.showSettings = true }
            } else {
                Button("查找词条") { app.columns = .all; app.focusSearch += 1 }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(Spacing.edge)
    }
}

private struct OriginalPage: View {
    @EnvironmentObject var app: Session
    let entry: Entry
    let hit: Hit
    let catalog: Catalog
    let zoom: Double

    var body: some View {
        let book = catalog.sources[hit.file]
        let page = book.pages[hit.page]
        let match = entry.evidence(hit)
        let text = Excerpt.sentence(page.text,match,length:225)
        let map = app.map
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:Spacing.related) {
                Text(book.name).font(TypeStyle.text).lineLimit(1).truncationMode(.middle)
                    .help(book.name)
                Text("第 \(hit.page+1) 页").foregroundStyle(Palette.detail).font(TypeStyle.data).fixedSize()
                Spacer(minLength:0)
                Menu {
                    ForEach(Array(entry.hits.enumerated()),id:\.element) { i,ref in
                        Button(map.label(ref)+"    "+catalog.sources[ref.file].name+" 第 \(ref.page+1) 页") { app.hitNumber = i }
                    }
                } label: { Text("索引 "+map.label(hit)) }.fixedSize()
            }.padding(.horizontal,Spacing.edge).frame(height:44)
            SinglePage(data:nil,url:book.url,index:hit.page,term:match,zoom:zoom)
                .padding(.horizontal,Spacing.edge)
            VStack(alignment:.leading,spacing:Spacing.related) {
                HStack(alignment:.firstTextBaseline,spacing:Spacing.related) {
                    Text(entry.name).lineLimit(2).font(TypeStyle.section).textSelection(.enabled)
                    if !match.isEmpty && match != entry.name {
                        Text("原文作“\(match)”").lineLimit(1).foregroundStyle(Palette.detail)
                    }
                    Spacer(minLength:0)
                    Text(page.ocr ? "OCR 节选" : "原文节选")
                        .font(TypeStyle.label).foregroundStyle(Palette.detail).fixedSize()
                }
                let snippet = Text(excerpt(text,term:match))
                    .lineSpacing(5).font(TypeStyle.text).foregroundStyle(Palette.ink)
                    .frame(maxWidth:.infinity,alignment:.leading)
                // Use the text's actual line metrics to avoid clipping the next line.
                snippet.lineLimit(3,reservesSpace:true).fixedSize(horizontal:false,vertical:true)
                    .hidden().accessibilityHidden(true)
                    .overlay(alignment:.topLeading) {
                        ScrollView { snippet.textSelection(.enabled) }
                            .id(hit)
                    }
                if entry.kind == .formula || entry.kind == .duplicate {
                    Text(entry.kind == .formula ? "公式仅供定位，请核对原页中的分式和上下标。" : "请翻页比较图片与推导过程。所有原页均保留。")
                        .font(TypeStyle.label).foregroundStyle(Palette.detail)
                }
            }.frame(maxWidth:760,alignment:.leading).padding(.horizontal,Spacing.group)
             .padding(.top,Spacing.edge).frame(maxWidth:.infinity)
        }
    }

    private func excerpt(_ text:String,term:String) -> AttributedString {
        guard !text.isEmpty else { return AttributedString("本页没有可提取文字，请查看上方原页。") }
        var result = AttributedString(text)
        if !term.isEmpty, let range = result.range(of:term,options:[.caseInsensitive,.widthInsensitive]) {
            result[range].backgroundColor = Palette.marker
            result[range].foregroundColor = Palette.ink
        }
        return result
    }
}

private struct SinglePage: NSViewRepresentable {
    let data: Data?
    let url: URL?
    let index: Int
    let term: String
    let zoom: Double
    var row: CGRect? = nil
    final class State {
        var source: URL?
        var buffer: Data?
        var doc: PDFDocument?
        var index = -1
        var term = ""
        var zoom: Double = 0
        var marker: PDFAnnotation?
    }
    func makeCoordinator() -> State { State() }
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePage
        view.displayBox = .cropBox
        view.backgroundColor = NSColor(Palette.canvas)
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top:4,left:4,bottom:4,right:4)
        view.pageShadowsEnabled = true
        view.autoScales = true
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {
        let s = context.coordinator
        if s.buffer != data || s.source != url {
            s.doc = url.flatMap(PDFDocument.init(url:)) ?? data.flatMap(PDFDocument.init(data:))
            s.buffer = data; s.source = url; s.index = -1
        }
        if s.index != index {
            view.highlightedSelections = []
            guard let page = s.doc?.page(at:index)?.copy() as? PDFPage else { view.document = nil; return }
            let single = PDFDocument()
            single.insert(page,at:0)
            view.document = single
            s.index = index; s.term = ""; s.zoom = 0; s.marker = nil
        }
        var locate = false
        if s.term != term {
            let selections = term.isEmpty ? [] : view.document?.findString(term,withOptions:[.caseInsensitive,.widthInsensitive]) ?? []
            for selection in selections { selection.color = Palette.paperMark }
            view.highlightedSelections = selections
            s.term = term; locate = true
        }
        // Highlight the exact column and line, even for a substring or a repeated name.
        // The annotation belongs solely to the disposable page copy displayed by PDFView.
        if s.marker?.bounds != row, let page = view.document?.page(at:0) {
            if let old = s.marker { page.removeAnnotation(old); s.marker = nil }
            if let row {
                let mark = PrintMarker(bounds:row,forType:.square,withProperties:nil)
                mark.source = s.doc?.page(at:index)?.pageRef
                mark.shouldPrint = false
                page.addAnnotation(mark)
                s.marker = mark
            }
            locate = true
        }
        if s.zoom != zoom || (locate && zoom > 1) {
            s.zoom = zoom
            view.autoScales = true
            DispatchQueue.main.async {
                guard s.zoom == zoom, s.index == index else { return }
                view.layoutSubtreeIfNeeded()
                view.autoScales = true
                if zoom>1 && view.scaleFactorForSizeToFit>0 {
                    view.scaleFactor = view.scaleFactorForSizeToFit*zoom
                    if let marker = s.marker, let page = marker.page {
                        view.go(to:marker.bounds.insetBy(dx:-8,dy:-20),on:page)
                    } else if let first = view.highlightedSelections?.first { view.go(to:first) }
                }
            }
        }
    }
}

// PDFKit composites the annotation separately from the original text on screen.
// Replay just the selected strip from the unannotated A4 page on top of the
// tint, keeping both the term and its page numbers at their original contrast.
private final class PrintMarker: PDFAnnotation {
    var source: CGPDFPage?
    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let source else { return }
        context.saveGState()
        context.addPath(CGPath(roundedRect:bounds,cornerWidth:2,cornerHeight:2,transform:nil))
        context.clip()
        context.setFillColor(Palette.printHighlight)
        context.fill(bounds)
        context.drawPDFPage(source)
        context.restoreGState()
    }
}
