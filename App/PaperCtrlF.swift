import SwiftUI
import UniformTypeIdentifiers

@main
struct PaperCtrlF: App {
    @StateObject private var session = Session()
    var body: some Scene {
        Window("PaperCtrlF", id:"main") {
            RootView().environmentObject(session)
                .onOpenURL { session.receive([$0]) }
                .frame(minWidth:820,minHeight:580)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width:1180,height:774)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("新建索引") { session.resetPrompt = true }.keyboardShortcut("n")
                    .disabled(session.catalog == nil || session.processing)
                Button("导入 PDF…") { session.choose() }.keyboardShortcut("o").disabled(session.processing)
                Button("打开索引项目…") { session.choose(openProject:true) }.keyboardShortcut("o",modifiers:[.command,.shift]).disabled(session.processing)
                Button("打开示例资料") { session.demo() }.disabled(session.catalog != nil || session.processing)
                Divider()
                Button("保存索引项目…") { session.save(.project) }.keyboardShortcut("s").disabled(session.catalog == nil || session.processing)
                Button("导出索引 PDF…") { session.save(.pdf) }.keyboardShortcut("e").disabled(!session.hasProduct)
                Button("导出 Markdown…") { session.save(.markdown) }.disabled(!session.hasProduct)
                Button("导出全部 CSV…") { session.save(.table) }.disabled(session.catalog == nil || session.processing || session.rendering)
            }
            CommandGroup(replacing:.printItem) {
                Button("打印索引…") { session.printIndex() }.keyboardShortcut("p").disabled(!session.hasProduct)
            }
            CommandMenu("索引") { Group {
                Button("查找词条") { session.columns = .all; session.focusSearch += 1 }.keyboardShortcut("f")
                Button("自定义关键词…") { session.panel = .terms }.keyboardShortcut("k")
                Button("管理资料…") { session.panel = .sources }
                Button(session.original ? "查看索引预览" : "核对原文") { session.original.toggle() }.keyboardShortcut("1",modifiers:[.command,.option])
                Button("显示或隐藏排版") { session.showSettings.toggle() }.keyboardShortcut("s",modifiers:[.control,.command])
                Button("检查识别结果…") { session.panel = .diagnostics }
                Button("重新读取资料") { session.start(session.urls,options:session.settings,refresh:true,sample:session.example) }.keyboardShortcut("r")
            }.disabled(session.catalog == nil || session.processing) }
            CommandGroup(replacing:.help) {
                Button("PaperCtrlF 使用帮助") { session.panel = .help }.keyboardShortcut("?",modifiers:.command)
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: Session
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @LocalState private var dropping = false
    var body: some View {
        GeometryReader { box in
            let compact = box.size.width < 1110
            ZStack {
                if app.catalog != nil {
                    NavigationSplitView(columnVisibility:$app.columns) {
                        Entries()
                            .navigationSplitViewColumnWidth(min:290,ideal:344,max:420)
                            .toolbar {
                                ToolbarItemGroup(placement:.primaryAction) {
                                    Button("管理资料",systemImage:"doc.on.doc") { app.panel = .sources }
                                        .help("管理资料和装订顺序")
                                    Button("添加 PDF",systemImage:"plus") { app.choose() }.help("添加 PDF  ⌘O")
                                }
                            }
                    } detail: {
                        VStack(spacing:0) {
                            HStack(spacing:0) {
                                VStack(spacing:0) {
                                    if compact {
                                        viewMode.controlSize(.large).padding(.top,Spacing.related)
                                            .frame(maxWidth:.infinity).background(Palette.canvas)
                                    }
                                    Detail()
                                }.frame(minWidth:338)
                                if app.showSettings && !compact {
                                    Divider()
                                    Preferences().frame(width:276)
                                }
                            }
                            if let url = app.savedURL {
                                Divider()
                                saved(url)
                            }
                        }
                        .navigationTitle(app.title)
                        .navigationSubtitle(app.catalog.map { "\($0.sources.count) 份 PDF，共 \($0.total) 页" } ?? "")
                        .toolbar { documentTools(compact:compact) }
                    }
                    .navigationSplitViewStyle(.balanced)
                    .disabled(app.processing)
                } else {
                    Welcome().navigationTitle("PaperCtrlF")
                        .toolbar {
                            ToolbarItem { Button("帮助",systemImage:"questionmark.circle") { app.panel = .help }
                                .help("使用帮助") }
                        }.disabled(app.processing)
                }
                if app.processing {
                    Palette.panel.opacity(opaque ? 1 : 0.95).ignoresSafeArea()
                    VStack(spacing:Spacing.edge) {
                        Image(systemName:"doc.text.magnifyingglass")
                            .font(TypeStyle.symbol).foregroundStyle(Palette.reference).accessibilityHidden(true)
                        Text("正在建立索引").font(TypeStyle.heading)
                        ProgressView(value:app.progress).frame(width:300).accessibilityLabel("索引进度")
                        Text(app.stage).lineLimit(1).truncationMode(.middle)
                            .frame(width:340).foregroundStyle(Palette.detail)
                        Button("取消") { app.cancel() }.keyboardShortcut(.cancelAction).controlSize(.large)
                    }
                } else if dropping {
                    RoundedRectangle(cornerRadius:18).fill(Palette.tint.opacity(0.10))
                        .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(Palette.tint,lineWidth:3))
                        .padding(Spacing.row).allowsHitTesting(false).accessibilityHidden(true)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .dropDestination(for:URL.self) { urls,_ in
            guard !app.processing && !urls.isEmpty else { return false }
            app.receive(urls); return true
        } isTargeted: { dropping = $0 }
        .sheet(item:$app.panel) { p in
            switch p {
            case .terms: TermsSheet()
            case .diagnostics: InformationSheet(help:false)
            case .help: InformationSheet(help:true)
            case .sources: ManageSources()
            }
        }
        .alert("无法完成操作",isPresented:Binding(get:{app.message != nil},set:{if !$0 { app.message = nil }})) {
            Button("好") { app.message = nil }
        } message: { Text(app.message ?? "") }
        .alert("新建索引？",isPresented:$app.resetPrompt) {
            Button("取消",role:.cancel) {}
            Button("新建",role:.destructive) { app.reset() }
        } message: { Text("当前未保存的调整会丢失。原始 PDF 和已导出的文件会保留。") }
    }

    private func saved(_ url:URL) -> some View {
        HStack(spacing:Spacing.row) {
            Label("已保存  "+url.lastPathComponent,systemImage:"checkmark.circle.fill")
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength:0)
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("关闭",systemImage:"xmark") { app.savedURL = nil }
                .labelStyle(.iconOnly).buttonStyle(.borderless).frame(width:Spacing.tool,height:Spacing.tool)
        }.padding(.horizontal,Spacing.edge).padding(.vertical,Spacing.related)
    }

    private var viewMode: some View {
        Picker("查看",selection:$app.original) {
            Text("索引预览").tag(false)
            Text("原文").tag(true)
        }.pickerStyle(.segmented).labelsHidden().fixedSize()
    }

    @ToolbarContentBuilder
    private func documentTools(compact: Bool) -> some ToolbarContent {
        if !compact {
            ToolbarItem(placement:.principal) { viewMode }
        }
        ToolbarItemGroup(placement:.primaryAction) {
            if !app.warnings.isEmpty && !compact {
                Button("识别提示",systemImage:"exclamationmark.triangle") { app.panel = .diagnostics }
                    .help("有 \(app.warnings.count) 项识别提示")
            }
            Button {
                app.showSettings.toggle()
            } label: {
                if compact {
                    Label("排版",systemImage:"slider.horizontal.3").labelStyle(.iconOnly)
                } else {
                    Label("排版",systemImage:"slider.horizontal.3").labelStyle(.titleAndIcon)
                }
            }.help("显示或隐藏排版设置  ⌃⌘S")
             .accessibilityValue(app.showSettings ? "已展开" : "已收起")
             .popover(isPresented:Binding(get:{compact && app.showSettings},set:{ if compact {app.showSettings = $0} })) {
                 Preferences().frame(width:288,height:472)
             }
            Menu {
                Button("管理资料…",systemImage:"doc.on.doc") { app.panel = .sources }
                Button("自定义关键词…",systemImage:"tag") { app.panel = .terms }
                Button("保存索引项目…",systemImage:"folder") { app.save(.project) }
                Divider()
                Button("打印索引…",systemImage:"printer") { app.printIndex() }.disabled(!app.hasProduct)
                Button("导出 Markdown 给 AI2Word…",systemImage:"doc.text") { app.save(.markdown) }.disabled(!app.hasProduct)
                Button("导出全部 CSV…",systemImage:"tablecells") { app.save(.table) }.disabled(app.rendering)
                Divider()
                Button("检查识别结果…",systemImage:"text.viewfinder") { app.panel = .diagnostics }
                Button("使用帮助",systemImage:"questionmark.circle") { app.panel = .help }
                Button("新建索引",systemImage:"doc.badge.plus") { app.resetPrompt = true }
            } label: { Label("更多",systemImage:"ellipsis.circle") }.menuIndicator(.hidden).help("更多操作")
        }
        ToolbarItem(placement:.primaryAction) {
            Button { app.save(.pdf) } label: {
                Label("导出 PDF",systemImage:"square.and.arrow.up").labelStyle(.titleAndIcon)
            }.buttonStyle(.borderedProminent).disabled(!app.hasProduct).help("导出索引 PDF  ⌘E")
        }
    }
}

struct Welcome: View {
    @EnvironmentObject var app: Session
    var body: some View {
        VStack(spacing:0) {
            Spacer()
            Image(nsImage:Brand.icon)
                .resizable().interpolation(.high).scaledToFit().frame(width:116,height:116)
                .accessibilityHidden(true)
            Text("PaperCtrlF").font(TypeStyle.name).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader).padding(.top,Spacing.related)
            Text("拖入 PDF，生成可单独打印的 A4 索引。")
                .font(TypeStyle.lead).foregroundStyle(Palette.detail).padding(.top,Spacing.related)
            VStack(spacing:Spacing.row) {
                Button { app.choose() } label: {
                    Label("导入 PDF…",systemImage:"plus").frame(width:202)
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                Button { app.choose(openProject:true) } label: {
                    Label("打开已有项目…",systemImage:"folder").frame(width:202)
                }
            }.controlSize(.extraLarge).padding(.top,32)
            Button("试用反应工程示例") { app.demo() }
                .buttonStyle(.link).padding(.top,Spacing.edge)
            Spacer()
            HStack(spacing:Spacing.related) {
                Label("在 Mac 上处理，原文件保持不变",systemImage:"lock")
                    .foregroundStyle(Palette.detail).font(TypeStyle.label)
                Spacer()
                Toggle("自动识别扫描页",isOn:$app.settings.ocr)
                    .help("对缺少文字的页面进行本机文字识别")
            }.padding(Spacing.group)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.panel.ignoresSafeArea())
    }
}
