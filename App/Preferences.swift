import SwiftUI
import UniformTypeIdentifiers

struct Preferences: View {
    @EnvironmentObject var app: Session

    private func setting<T>(_ path: WritableKeyPath<Settings,T>) -> Binding<T> {
        Binding(get:{app.settings[keyPath:path]},set:{ v in app.update { $0[keyPath:path] = v } })
    }

    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("排版").font(TypeStyle.heading).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { app.showSettings = false } label: {
                    Image(systemName:"xmark.circle.fill").symbolRenderingMode(.hierarchical)
                        .font(TypeStyle.section).frame(width:Spacing.tool,height:Spacing.tool)
                }.buttonStyle(.borderless).accessibilityLabel("收起排版").help("收起排版  ⌃⌘S")
            }.padding(.horizontal,Spacing.edge).frame(height:Spacing.bar)
            ScrollView {
                VStack(alignment:.leading,spacing:Spacing.edge) {
                    VStack(alignment:.leading,spacing:Spacing.related) {
                        Text("索引标题").font(.headline)
                        TextField("索引标题",text:setting(\.title),prompt:Text(app.catalog?.autoTitle ?? "索引标题"))
                            .textFieldStyle(.roundedBorder).accessibilityLabel("索引标题")
                            .controlSize(.large)
                    }
                    VStack(alignment:.leading,spacing:Spacing.related) {
                        HStack {
                            Text("页数上限").font(.headline)
                            Spacer()
                            Text("A4").font(TypeStyle.label).foregroundStyle(Palette.detail)
                        }
                        PageLimit().controlSize(.large)
                    }
                    Divider()
                    includedCategories
                    Divider()
                    VStack(alignment:.leading,spacing:Spacing.row) {
                        Text("纸张与页码").font(.headline)
                        Toggle("附关键词原句节选",isOn:setting(\.excerpts))
                        Toggle("大号文字",isOn:setting(\.large))
                        if app.urls.count > 1 {
                            HStack {
                                Text("页码")
                                Spacer()
                                Picker("页码",selection:setting(\.separate)) {
                                    Text("每份单独编号").tag(true)
                                    Text("连续编号").tag(false)
                                }.labelsHidden().fixedSize()
                            }
                        }
                        HStack(spacing:Spacing.small) {
                            Text("页码偏移")
                            Spacer()
                            TextField("偏移",value:setting(\.offset),format:.number.grouping(.never))
                                .frame(width:64).multilineTextAlignment(.trailing)
                                .textFieldStyle(.roundedBorder).accessibilityLabel("页码偏移")
                            Stepper("调整偏移",value:setting(\.offset),in:-9999...9999).labelsHidden()
                        }.help("若 PDF 第 5 页印着 1，填写 −4。前置页将对应 0 或负数。")
                        Text("PDF 第 1 页对应索引 \(app.map.label(Hit(file:0,page:0)))")
                            .foregroundStyle(Palette.detail).font(TypeStyle.label)
                    }
                    Divider()
                    sources
                    if !app.warnings.isEmpty {
                        Button { app.panel = .diagnostics } label: {
                            Label("查看 \(app.warnings.count) 项提示",systemImage:"exclamationmark.triangle")
                        }.buttonStyle(.link)
                    }
                }.padding(.horizontal,Spacing.edge).padding(.top,Spacing.related).padding(.bottom,Spacing.group)
            }
        }.background(Palette.panel)
    }

    private var includedCategories: some View {
        let options = app.settings
        let counts = app.catalog?.counts ?? [:]
        return VStack(alignment:.leading,spacing:Spacing.row) {
            Text("打印内容").font(.headline)
            ForEach(Kind.allCases,id:\.self) { kind in
                let count = counts[kind] ?? 0
                Toggle(isOn:Binding(get:{options.selected.contains(kind)},set:{ value in
                    app.update { if value { $0.selected.insert(kind) } else { $0.selected.remove(kind) } }
                })) {
                    HStack {
                        Text(kind.rawValue)
                        Spacer()
                        Text("\(count)").font(TypeStyle.data).foregroundStyle(Palette.detail)
                    }
                }.disabled(count == 0)
            }
            Button { app.panel = .terms } label: {
                HStack {
                    Label("自定义关键词",systemImage:"tag")
                    Spacer()
                    Text("\(options.groups.count)").font(TypeStyle.data).foregroundStyle(Palette.detail)
                }.contentShape(Rectangle())
            }.buttonStyle(.borderless)
        }
    }

    private var sources: some View {
        VStack(alignment:.leading,spacing:Spacing.row) {
            HStack {
                Text("复习资料").font(.headline)
                Spacer()
                Button("管理…") { app.panel = .sources }.buttonStyle(.link)
            }
            if let c = app.catalog {
                ForEach(Array(c.sources.indices.prefix(3)),id:\.self) { i in
                    let source = c.sources[i]
                    HStack(spacing:Spacing.related) {
                        if app.map.separate {
                            Text(PageMap.letter(i)).font(TypeStyle.label.weight(.semibold))
                                .foregroundStyle(Palette.reference).frame(minWidth:16)
                        } else { Image(systemName:"doc.richtext").foregroundStyle(.secondary) }
                        Text(source.name).lineLimit(1).truncationMode(.middle).help(source.url.path)
                        Spacer(minLength:0)
                        Text("\(source.pages.count) 页").font(TypeStyle.data).foregroundStyle(Palette.detail).fixedSize()
                    }
                }
                if c.sources.count > 3 {
                    Button("另有 \(c.sources.count-3) 份资料…") { app.panel = .sources }
                        .buttonStyle(.link).font(TypeStyle.label)
                }
            }
        }
    }
}

struct TermsSheet: View {
    @EnvironmentObject var app: Session
    @Environment(\.dismiss) var dismiss
    @LocalState private var draft = ""
    @LocalState private var manualOnly = false
    @LocalState private var issue = ""
    @FocusState private var editing: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:Spacing.edge) {
            SheetTitle("自定义关键词","每行一个词，或用逗号、顿号、分号分隔。用竖线合并不同写法，索引会采用第一个名称，列出所有匹配页。")
            VStack(alignment:.leading,spacing:Spacing.related) {
                TextEditor(text:$draft).font(TypeStyle.item).padding(Spacing.related)
                    .scrollContentBackground(.hidden).focused($editing)
                    .background(Palette.panel,in:RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(
                        editing ? Palette.focus : Palette.detail.opacity(0.45),lineWidth:editing ? 2 : 1))
                    .frame(height:180).accessibilityLabel("要查找的关键词")
                Text("示例　阿伦尼乌斯方程 | 阿仑尼乌斯公式")
                    .foregroundStyle(Palette.detail).font(TypeStyle.label).textSelection(.enabled)
            }
            HStack {
                Toggle("关键词仅保留自定义和固定项",isOn:$manualOnly)
                Spacer()
                Button("清空") { draft = "" }.disabled(draft.isEmpty).buttonStyle(.borderless)
            }
            if !issue.isEmpty { Label(issue,systemImage:"exclamationmark.circle").foregroundStyle(Palette.error) }
            SheetActions(apply:apply) {
                Button("导入 TXT…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.plainText]
                    if panel.runModal() == .OK, let url = panel.url {
                        do { draft += (draft.isEmpty ? "" : "\n") + (try String(contentsOf:url,encoding:.utf8)); issue = "" }
                        catch { issue = "请使用 UTF-8 编码的纯文本文件。" }
                    }
                }
            }
        }.padding(Spacing.group).frame(width:524)
        .onAppear { draft = app.settings.custom; manualOnly = app.settings.onlyCustom; editing = true }
    }

    private func apply() {
        var s = app.settings; s.custom = draft; s.onlyCustom = manualOnly
        if s.customTerms.contains(where:{$0.count>200}) { issue = "单个词条请控制在 200 字以内。"; return }
        s.selected.insert(.keyword)
        for group in s.groups { s.excluded.remove(Kind.keyword.rawValue+"|"+group[0]) }
        let sample = app.example
        dismiss(); app.start(app.urls,options:s,sample:sample)
    }
}

struct ManageSources: View {
    @EnvironmentObject var app: Session
    @Environment(\.dismiss) var dismiss
    @LocalState private var paths = [URL]()
    @LocalState private var ocr = true

    var body: some View {
        VStack(alignment:.leading,spacing:Spacing.edge) {
            SheetTitle("管理资料","按实际装订顺序排列。移除资料只影响当前索引。")
            List {
                ForEach(Array(paths.enumerated()),id:\.element) { i,path in
                    HStack(spacing:Spacing.related) {
                        Text(PageMap.letter(i)).font(TypeStyle.item).foregroundStyle(Palette.reference).frame(width:24)
                        Text(path.lastPathComponent).lineLimit(1).truncationMode(.middle).help(path.path)
                        Spacer(minLength:0)
                        HStack(spacing:0) {
                            control("上移",symbol:"chevron.up") { paths.swapAt(i,i-1) }.disabled(i==0)
                            control("下移",symbol:"chevron.down") { paths.swapAt(i,i+1) }.disabled(i+1==paths.count)
                            control("从当前索引中移除",symbol:"minus.circle") { paths.remove(at:i) }
                        }
                    }.padding(.vertical,Spacing.small)
                }
            }.listStyle(.inset).scrollContentBackground(.hidden)
             .background(Palette.panel,in:RoundedRectangle(cornerRadius:10)).frame(height:244)
             .overlay { if paths.isEmpty { Text("添加 PDF 以建立索引").foregroundStyle(Palette.detail) } }
            Toggle("自动识别几乎没有可读文字的页面",isOn:$ocr)
            SheetActions(enabled:!paths.isEmpty,apply:{
                var options = app.settings; options.ocr = ocr
                let sample = app.example && paths == app.urls
                dismiss(); app.start(paths,options:options,sample:sample)
            }) {
                Button("添加 PDF…") {
                    let p = NSOpenPanel(); p.allowedContentTypes = [.pdf]; p.allowsMultipleSelection = true
                    if p.runModal() == .OK {
                        for url in p.urls where !paths.contains(url) { paths.append(url) }
                    }
                }
            }
        }.padding(Spacing.group).frame(width:570)
        .onAppear { paths = app.urls; ocr = app.settings.ocr }
    }
    private func control(_ title:String,symbol:String,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).frame(width:Spacing.tool,height:Spacing.tool).contentShape(Rectangle())
        }.buttonStyle(.borderless).accessibilityLabel(title).help(title)
    }
}

struct InformationSheet: View {
    @EnvironmentObject var app: Session
    @Environment(\.dismiss) var dismiss
    let help: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            SheetTitle(help ? "使用 PaperCtrlF" : "识别与排版提示",help ? "给纸质资料装上 Ctrl+F" : nil)
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    if help {
                        paragraph("导入最终定稿的 PDF","按 ⌘O 或拖入文件。在“管理资料”里调整文件顺序。示例模式下直接导入会替换示例。")
                        paragraph("在原文中核对词条","按 ⌘F 查找候选词，点击词条后切换到“原文”。按 ⌘K 添加必须打印的词。英文不区分大小写，中文按原字匹配。")
                        paragraph("控制打印范围","点“排版”选择打印内容。页数是上限，条目按相关性入选。图钉强制保留条目，减号暂时排除，搜索框只筛选屏幕上的列表。固定项过多时会保留内容并提示超页。")
                        paragraph("对齐资料页码","默认从 PDF 第一面开始计数。A3–5 指 A 文件第 3 至 5 页。若 PDF 第 5 页印着 1，偏移填 −4。偏移对所有文件统一生效。")
                        paragraph("识别范围","公式为名称或文本片段。扫描页、不同版式及公式图片可能漏识别，打印前请对照原页。重复检测以文字为主，不能判断图片不同的页面是否等价。")
                        paragraph("与 AI2Word 配合","用 AI2Word 整理 Word，排好版后导出 PDF。将其交给 PaperCtrlF 生成独立索引。需要改成 Word 表格时，在更多菜单导出 Markdown，再在 AI2Word 导入。")
                        paragraph("保存与隐私","⌘S 保存含文件路径、词表及设置的本地项目。再次打开时重新读取原文件。不会上传资料。⌘E 导出索引，⌘P 直接打印。")
                    } else {
                        if app.warnings.isEmpty { Text("没有发现缺少文字的页面或未匹配的自定义词。") }
                        ForEach(app.warnings,id:\.self) { note in
                            Label { Text(note).textSelection(.enabled) } icon: { Image(systemName:"info.circle").foregroundStyle(Palette.detail) }
                        }
                        Divider()
                        paragraph("公式与重复页","公式只用于定位，请核对原页。文字相同的课件可能有不同的图片或推导步骤，应用会保留每一页。")
                        paragraph("调整识别","可在“管理资料”中启用扫描页识别，在“自定义关键词”中补充原文的其他写法。")
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,8)
            }.frame(maxHeight:360)
            HStack { Spacer();Button("完成") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(Spacing.group).frame(width:520)
    }
    private func paragraph(_ heading:String,_ body:String) -> some View {
        VStack(alignment:.leading,spacing:4) { Text(heading).bold();Text(body).lineSpacing(3).foregroundStyle(Palette.detail).fixedSize(horizontal:false,vertical:true) }
    }
}
