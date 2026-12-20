import SwiftUI
import AppKit

struct Entries: View {
    @EnvironmentObject var app: Session
    var body: some View {
        let visible = app.visible
        let map = app.map
        VStack(spacing:0) {
            VStack(spacing:Spacing.row) {
                HStack(alignment:.center,spacing:Spacing.related) {
                    Text("索引条目").font(TypeStyle.heading).accessibilityAddTraits(.isHeader)
                    Text("\(visible.count)").font(TypeStyle.number).foregroundStyle(Palette.detail)
                    Spacer(minLength:0)
                    Menu {
                        Picker("显示",selection:$app.scope) {
                            ForEach(Scope.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Label(app.scope.rawValue,systemImage:app.scope == .all
                              ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
                     .help("按打印状态筛选")
                }
                SearchBox(query:$app.query, request:app.focusSearch) { step in
                    guard !visible.isEmpty else { return }
                    let old = visible.firstIndex { $0.id == app.selectedID } ?? 0
                    let target = min(visible.count - 1,max(0,old+step))
                    app.select(visible[target].id)
                }.frame(height:32)
                Picker("分类",selection:Binding(get:{app.category},set:{app.changeCategory($0)})) {
                    ForEach(Kind.allCases,id:\.self) { kind in
                        Text(kind == .duplicate ? "重复页" : kind.rawValue).tag(kind)
                    }
                }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
            }.padding(.horizontal,Spacing.edge).padding(.top,Spacing.related).padding(.bottom,Spacing.row)
            if !app.settings.selected.contains(app.category) {
                HStack {
                    Text("这类条目未参与打印").foregroundStyle(.secondary)
                    Spacer()
                    Button("加入打印") { app.update { $0.selected.insert(app.category) } }.buttonStyle(.link)
                }.font(TypeStyle.label).padding(.horizontal,Spacing.edge).padding(.bottom,Spacing.related)
            }
            if visible.isEmpty {
                VStack(spacing:Spacing.row) {
                    Image(systemName:app.category.icon).font(TypeStyle.symbol)
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(emptyText).font(TypeStyle.item).multilineTextAlignment(.center)
                    if !app.query.isEmpty || app.scope != .all {
                        Button("清除筛选") { app.query = ""; app.scope = .all }
                    } else if app.category == .keyword {
                        Button("自定义关键词…") { app.panel = .terms }
                    }
                }.padding(Spacing.edge).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollViewReader { proxy in
                    List(selection:Binding(get:{app.selectedID},set:{id in
                        // Keep nil selections from filtering out the current preview.
                        if let id, id != app.selectedID { app.select(id) }
                    })) {
                        ForEach(visible) { item in
                            EntryCell(item:item,pages:map.references(item.hits),
                                      inside:app.product?.ids.contains(item.id) == true,
                                      pinned:app.settings.pinned.contains(item.id),
                                      hidden:app.settings.excluded.contains(item.id))
                                .tag(item.id)
                                .listRowInsets(EdgeInsets(top:7,leading:12,bottom:7,trailing:12))
                                .listRowSeparator(.hidden)
                        }
                    }.listStyle(.inset).scrollContentBackground(.hidden)
                        .onChange(of:app.selectedID) { _,id in
                            if let id { proxy.scrollTo(id) }
                        }
                        .onChange(of:app.query) { _,query in
                            if query.isEmpty, let id = app.selectedID { proxy.scrollTo(id) }
                        }
                        .onAppear { if let id = app.selectedID { proxy.scrollTo(id) } }
                }
            }
            HStack(spacing:Spacing.related) {
                Button { app.panel = .terms } label: { Label("自定义关键词",systemImage:"plus") }
                    .buttonStyle(.borderless).foregroundStyle(Palette.ink).help("自定义关键词  ⌘K")
                Spacer(minLength:0)
                if app.rendering {
                    ProgressView().controlSize(.small)
                    Text("排版中…").font(TypeStyle.label)
                } else if let p = app.product {
                    ViewThatFits(in:.horizontal) {
                        Text("已排入 \(p.entries.count) / \(p.candidates) 条")
                        Text("\(p.entries.count) / \(p.candidates) 条")
                    }.font(TypeStyle.data).foregroundStyle(Palette.detail)
                     .accessibilityLabel("全部类别已排入 \(p.entries.count) 条，共 \(p.candidates) 条候选")
                     .help("共 \(p.candidates) 条候选，包含所有已勾选的类别")
                }
            }.padding(.horizontal,Spacing.edge).frame(height:Spacing.bar)
        }
        .onChange(of:app.query) { _,_ in syncSelection(preferExact:true) }
        .onChange(of:app.scope) { _,_ in syncSelection() }
        .onChange(of:app.product?.ids) { _,_ in if app.scope != .all { syncSelection() } }
    }
    private func syncSelection(preferExact:Bool = false) {
        let rows = app.visible
        if preferExact, let first = rows.first, first.name.searchKey == app.query.searchKey {
            if first.id != app.selectedID { app.select(first.id) }
        } else if !rows.contains(where:{ $0.id == app.selectedID }) {
            app.select(rows.first?.id)
        }
    }
    var emptyText: String {
        if !app.query.isEmpty || app.scope != .all { return "没有符合条件的词条" }
        return app.category == .duplicate ? "未检测到疑似重复页" : "未提取到\(app.category.rawValue)"
    }
}

private struct SearchBox: NSViewRepresentable {
    @Binding var query: String
    let request: Int
    let navigate: (Int) -> Void

    final class Delegate: NSObject, NSSearchFieldDelegate {
        var box: SearchBox
        var handled = 0
        init(_ box: SearchBox) { self.box = box }
        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            box.query = field.stringValue
        }
        func control(_ control:NSControl, textView:NSTextView, doCommandBy command:Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.moveDown(_:)): box.navigate(1)
            case #selector(NSResponder.moveUp(_:)): box.navigate(-1)
            case #selector(NSResponder.insertNewline(_:)): box.navigate(0)
            default: return false
            }
            return true
        }
    }
    func makeCoordinator() -> Delegate { Delegate(self) }
    func makeNSView(context:Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "查找词条或拼音"
        field.setAccessibilityLabel("查找词条或拼音")
        field.controlSize = .large
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return field
    }
    func updateNSView(_ field:NSSearchField,context:Context) {
        let delegate = context.coordinator
        delegate.box = self
        if field.stringValue != query { field.stringValue = query }
        if delegate.handled != request {
            delegate.handled = request
            DispatchQueue.main.async { field.window?.makeFirstResponder(field); field.selectText(nil) }
        }
    }
}

private struct EntryCell: View {
    @EnvironmentObject var app: Session
    @Environment(\.backgroundProminence) private var prominence
    let item: Entry
    let pages: String
    let inside: Bool
    let pinned: Bool
    let hidden: Bool
    @LocalState private var hovered = false
    var body: some View {
        let selected = app.selectedID == item.id
        let actions = hovered || selected
        let emphasized = prominence == .increased
        let text: AnyShapeStyle = emphasized ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.ink)
        let secondary: AnyShapeStyle = emphasized ? AnyShapeStyle(.primary) : AnyShapeStyle(selected ? Palette.ink : Palette.detail)
        HStack(spacing:Spacing.related) {
            VStack(alignment:.leading,spacing:Spacing.small) {
                HStack(spacing:Spacing.related) {
                    Text(item.name).lineLimit(1).truncationMode(.tail)
                        .font(TypeStyle.item).strikethrough(hidden).foregroundStyle(text)
                    if item.custom {
                        Image(systemName:"tag.fill").font(TypeStyle.label)
                            .foregroundStyle(secondary).help("自定义关键词").accessibilityLabel("自定义关键词")
                    } else if pinned && !actions {
                        Image(systemName:"pin.fill").font(TypeStyle.label).foregroundStyle(secondary)
                            .accessibilityLabel("已固定")
                    }
                }
                Text(pages).font(TypeStyle.data).lineLimit(1).foregroundStyle(secondary)
            }
            Spacer(minLength:0)
            if actions {
                HStack(spacing:0) {
                    if !item.custom {
                        tool(pinned ? "pin.fill" : "pin", pinned ? "取消固定" : "固定到打印版") { app.pin(item) }
                    }
                    tool(hidden ? "arrow.uturn.backward.circle" : "minus.circle",
                         hidden ? "恢复条目" : "从打印版排除") { app.exclude(item) }
                }
            } else if item.hits.count > 1 {
                Text("\(item.hits.count) 页").font(TypeStyle.data).foregroundStyle(secondary).fixedSize()
            }
            Group {
                if hidden { Image(systemName:"minus.circle") }
                else if inside { Image(systemName:"checkmark") }
                else { Image(systemName:"checkmark").hidden() }
            }.font(TypeStyle.label.weight(.semibold))
                .foregroundStyle(emphasized ? text : AnyShapeStyle(Palette.reference))
                .frame(width:16)
                .accessibilityLabel(hidden ? "已排除" : inside ? "已排入" : "未排入")
        }.contentShape(Rectangle()).onHover { hovered = $0 }
        .contextMenu {
            Button("核对原文") { app.select(item.id); app.original = true }
            if !item.custom { Button(pinned ? "取消固定" : "固定到打印版") { app.pin(item) } }
            Button(hidden ? "恢复条目" : "从打印版排除") { app.exclude(item) }
            Divider()
            Button("复制词条与页码") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.name+"\t"+pages,forType:.string)
            }
        }.help(item.name+"   "+pages+(inside ? "   已排入" : hidden ? "   已排除" : "   未排入"))
    }
    private func tool(_ symbol:String, _ title:String, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).frame(width:Spacing.tool,height:Spacing.tool).contentShape(Rectangle())
        }.buttonStyle(.borderless).help(title).accessibilityLabel(title)
    }
}
