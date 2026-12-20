// Hallmark v2.0.0 · redesign: full · scope: app · shape: app screen · theme: PaperCtrlF brand · modes: light+dark · signature: selected print row
// Hallmark · pre-emit critique: P4 H4 E4 S5 R4 V4 · eliminated the permanent settings column and repeated status bars
// Hallmark · finish-review: subagent · 2 findings · 2 resolved · contrast and compact excerpt verified in recaptures
import SwiftUI
import AppKit

@MainActor enum Brand {
    static let icon: NSImage = {
        if let url = Bundle.main.url(forResource:"AppIcon",withExtension:"icns"),
           let icon = NSImage(contentsOf:url) { return icon }
        return NSApp.applicationIconImage
    }()
}

enum Palette {
    private static func pair(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name:nil) { appearance in
            let n = appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed:CGFloat((n >> 16) & 255)/255, green:CGFloat((n >> 8) & 255)/255,
                           blue:CGFloat(n & 255)/255, alpha:1)
        })
    }
    static let canvas = pair(0xF0F1F4,0x202124)
    static let panel = pair(0xFAFAFB,0x2B2C2F)
    static let ink = pair(0x1D1D1F,0xF3F4F6)
    static let detail = pair(0x57595F,0xB9BCC3)
    static let reference = pair(0x006568,0x71D9CF)
    static let marker = pair(0xFFE598,0x705510)
    static let printHighlight = CGColor(srgbRed:1,green:229/255,blue:152/255,alpha:1)
    static let paperMark = NSColor(srgbRed:1,green:0.79,blue:0.16,alpha:0.46)
    static let focus = Color(nsColor:.keyboardFocusIndicatorColor)
    static let tint = Color.accentColor
    static let error = Color(nsColor:.systemRed)
}

enum TypeStyle {
    static let name = Font.system(size:34, weight:.bold)
    static let lead = Font.system(size:15)
    static let heading = Font.system(.title2,weight:.semibold)
    static let section = Font.system(.title3,weight:.semibold)
    static let item = Font.system(size:14,weight:.medium)
    static let text = Font.body
    static let label = Font.callout
    static let data = Font.callout.monospacedDigit()
    static let number = Font.body.monospacedDigit()
    static let symbol = Font.system(size:28,weight:.medium)
}

enum Spacing {
    static let small: CGFloat = 4
    static let related: CGFloat = 8
    static let row: CGFloat = 12
    static let edge: CGFloat = 16
    static let group: CGFloat = 24
    static let tool: CGFloat = 28
    static let bar: CGFloat = 48
}

struct SheetTitle: View {
    let title: String
    let summary: String?
    init(_ title: String, _ summary: String? = nil) {
        self.title = title
        self.summary = summary
    }
    var body: some View {
        VStack(alignment:.leading,spacing:Spacing.related) {
            Text(title).font(TypeStyle.heading).accessibilityAddTraits(.isHeader)
            if let summary {
                Text(summary).foregroundStyle(Palette.detail)
                    .lineSpacing(3).fixedSize(horizontal:false, vertical:true)
            }
        }
    }
}

struct SheetActions<Extra:View>: View {
    @Environment(\.dismiss) private var dismiss
    var enabled = true
    let apply: () -> Void
    @ViewBuilder var extra: () -> Extra
    var body: some View {
        HStack(spacing:Spacing.related) {
            extra()
            Spacer()
            Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("更新索引",action:apply)
                .keyboardShortcut(.defaultAction).disabled(!enabled)
        }.controlSize(.large)
    }
}

struct PageLimit: View {
    @EnvironmentObject var app: Session
    var body: some View {
        Picker("页数上限",selection:Binding(get:{app.settings.limit},set:{ n in app.update { $0.limit = n } })) {
            Text("1 页").tag(1)
            Text("2 页").tag(2)
            Text("3 页").tag(3)
            Text("全部").tag(0)
        }.pickerStyle(.segmented).labelsHidden()
         .help("设置索引页数上限，选“全部”可列出所有候选条目")
    }
}
