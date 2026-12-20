import SwiftUI
import PDFKit

@main @MainActor
struct PreviewChecks {
    static var checks = 0
    static func check(_ condition:Bool,_ name:String) throws {
        if !condition { throw IndexError("检查失败，\(name)") }
        checks += 1
        print("✓ \(name)")
    }

    static func ready(_ app:Session) async throws {
        for _ in 0..<600 {
            if !app.rendering && !app.processing {
                if let problem = app.message { throw IndexError(problem) }
                return
            }
            try await Task.sleep(nanoseconds:50_000_000)
        }
        throw IndexError("等待排版超时")
    }

    static func main() async throws {
        let filter = Session()
        let names = ["表观活化能","活化能"]
        let entries = names.map { Entry(kind:.keyword,name:$0,hits:[Hit(file:0,page:0)],score:1) }
        filter.catalog = Catalog(sources:[],entries:entries,missing:[],warnings:[])
        filter.query = "活化能"
        try check(filter.visible.map(\.name) == ["活化能","表观活化能"] && filter.catalog?.entries.first?.name == names[0],
                  "屏幕搜索优先完整词名，保留原有条目顺序")
        let app = Session()
        app.demo()
        try await ready(app)
        try check(app.hasProduct && app.columns == .all && !app.showSettings,"默认显示词条和索引，排版收起")
        let original = app.product!
        let pdf = PDFDocument(data:original.data)!
        let term = "全混流反应器"
        app.query = term
        let target = app.visible.first { $0.name == term }!
        app.select(target.id)
        try check(app.map.references(target.hits) == "4–5" && app.hitNumber == 0,"搜索后词条与原页范围一致")
        try check(original.ids == Set(original.rowBounds.keys) && original.ids == Set(original.pageOf.keys),"每个入选条目有且仅有一个定位框")
        let page = pdf.page(at:app.printPage)!
        let rect = original.rowBounds[target.id]!
        try check(pdf.findString(term,withOptions:[]).contains {
            $0.pages.first === page && rect.contains(CGPoint(x:$0.bounds(for:page).midX,y:$0.bounds(for:page).midY))
        },"打印行定位框与 PDF 中的真实词条相交")
        try check(page.annotations.isEmpty,"导出的 PDF 没有屏幕标记")
        app.query = ""
        app.scope = .printed
        try check(app.visible.allSatisfy { original.ids.contains($0.id) },"已排入筛选与导出内容一致")
        app.exclude(target)
        try await ready(app)
        try check(!app.visible.contains { $0.id == target.id } && app.product?.rowBounds[target.id] == nil,"排除后没有残留标记")
        app.scope = .hidden
        app.select(target.id)
        try check(app.original && app.visible.map(\.id) == [target.id],"只在原文中显示被排除的词")
        app.pin(target)
        try await ready(app)
        try check(app.product?.rowBounds[target.id] != nil && !app.settings.excluded.contains(target.id),"重新固定会恢复打印位置")
        app.changeCategory(.duplicate)
        try check(app.scope == .all && app.original && app.hitNumber == 0,"切换到重复页按原文核对")
        app.update { $0.selected.removeAll() }
        try await ready(app)
        try check(!app.hasProduct && app.product?.rowBounds.isEmpty == true,"未选类别时预览与导出均为空")
        app.showSettings = true
        app.columns = .detailOnly
        app.reset()
        try check(!app.showSettings && app.columns == .all && app.selected == nil,"新建时恢复双栏默认值")
        print("通过 \(checks) 项界面状态检查")
    }
}
