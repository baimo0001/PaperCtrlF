import AppKit
import CoreText

let fm = FileManager.default
let dir = URL(fileURLWithPath:"build/AppIcon.iconset")
try fm.createDirectory(at:dir,withIntermediateDirectories:true)
func icon(size:Int, scale:Int) throws {
    let pixels = size*scale
    let bmp = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let c = NSGraphicsContext(bitmapImageRep:bmp)!.cgContext
    c.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
    func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat,_ a:CGFloat = 1) -> CGColor { CGColor(srgbRed:r,green:g,blue:b,alpha:a) }
    func rr(_ x: Double,_ y: Double,_ w: Double,_ h: Double,_ r: Double) -> CGPath {
        CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)
    }
    func fill(_ path:CGPath,_ shade:CGColor) { c.addPath(path); c.setFillColor(shade); c.fillPath() }
    let base = rr(96,96,832,832,190)
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-13),blur:24,color:color(0,0.15,0.18,0.28))
    fill(base,color(0.01,0.30,0.35)); c.restoreGState()
    c.addPath(base);c.clip()
    let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[color(0.05,0.71,0.69),color(0.0,0.30,0.37)] as CFArray,locations:[0,1])!
    c.drawLinearGradient(gradient,start:CGPoint(x:200,y:910),end:CGPoint(x:780,y:82),options:[])
    c.saveGState()
    c.translateBy(x:505,y:535);c.rotate(by:0.155)
    fill(rr(-248,-301,462,574,48),color(0.72,0.90,0.88,0.79));c.restoreGState()
    c.saveGState()
    c.setShadow(offset:CGSize(width:3,height:-12),blur:26,color:color(0,0.12,0.15,0.28))
    fill(rr(288,222,465,592,50),color(1,1,0.988));c.restoreGState()
    let ink = color(0.04,0.27,0.31)
    fill(rr(347,692,218,36,18),ink)
    fill(rr(347,607,322,25,12),color(0.6,0.68,0.68))
    fill(rr(347,523,210,25,12),color(0.6,0.68,0.68))
    fill(rr(347,439,321,26,13),color(0.6,0.68,0.68))
    fill(rr(347,355,260,26,13),color(0.6,0.68,0.68))
    let gold = color(1,0.76,0.18)
    let path = CGMutablePath()
    path.move(to:CGPoint(x:606,y:814));path.addLine(to:CGPoint(x:606,y:671))
    path.addLine(to:CGPoint(x:648,y:700));path.addLine(to:CGPoint(x:690,y:671));path.addLine(to:CGPoint(x:690,y:814));path.closeSubpath()
    fill(path,gold)
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-6),blur:14,color:color(0,0.15,0.18,0.24))
    let glass = CGRect(x:433,y:333,width:280,height:280)
    c.setFillColor(color(0.90,1,0.99));c.fillEllipse(in:glass)
    fill(rr(452,449,231,56,16),gold)
    fill(rr(481,466,169,20,10),ink)
    c.setStrokeColor(ink);c.setLineWidth(57);c.setLineCap(.round)
    c.move(to:CGPoint(x:675,y:370));c.addLine(to:CGPoint(x:804,y:241));c.strokePath()
    c.setLineWidth(43);c.strokeEllipse(in:glass);c.restoreGState()
    let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
    try bmp.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
}
for size in [16,32,128,256,512] { for scale in [1,2] { try icon(size:size,scale:scale) } }

let content: [(String,[String])] = [
    ("第一章 反应动力学",["阿伦尼乌斯方程","在温度区间内，常用阿伦尼乌斯方程描述速率常数随温度的变化。","k = A exp(−Ea / RT)","A 为指前因子，Ea 为活化能，T 为热力学温度。"]),
    ("活化能与图解法",["取自然对数","ln k = ln A − Ea / (RT)","已知同一反应在不同温度下的速率常数，可作图估计活化能。","以 1/T 为横轴、ln k 为纵轴，直线斜率为 −Ea/R。"]),
    ("一级反应与半衰期",["在等温恒容的间歇反应器中","一级反应的半衰期与反应物的初始浓度无关。","t½ = ln(2) / k","比较不同温度下的半衰期，可结合阿伦尼乌斯方程分析变化。"]),
    ("第二章 理想反应器",["全混流反应器","全混流反应器中各处的组成一致，出口组成与釜内相同。","选取整个反应器作为控制体，再列出各组分的物料衡算。","常见缩写为 CSTR。"]),
    ("两种流动模型",["全混流反应器与平推流反应器","全混流反应器按出口条件确定反应速率。","平推流反应器的物料沿轴向前进，组成可以随位置变化。","查阅模型时注意区分 PFR 和 CSTR。"]),
    ("第三章 停留时间分布",["停留时间分布的测量","示踪剂应当跟随流体运动，且不影响被测体系。","常用实验方法有脉冲法和阶跃法。","比较不同设备时，可引入平均停留时间。"]),
    ("脉冲法",["瞬间加入示踪剂","在出口处测得示踪剂浓度随时间的变化，可归一化得到停留时间分布密度。","讨论实验结果时需注意采样间隔。"]),
    ("阶跃法",["改变入口示踪剂浓度","在适当的实验条件下，可由出口响应得到停留时间分布函数。","对比脉冲法与阶跃法时，先核对输入信号。"]),
    ("活化能与图解法",["取自然对数","ln k = ln A − Ea / (RT)","已知同一反应在不同温度下的速率常数，可作图估计活化能。","以 1/T 为横轴、ln k 为纵轴，直线斜率为 −Ea/R。"])
]
var box = CGRect(x:0,y:0,width:720,height:460)
let url = URL(fileURLWithPath:"Resources/反应工程示例.pdf")
let ctx = CGContext(url as CFURL,mediaBox:&box,nil)!
let teal = CGColor(srgbRed:0,green:0.34,blue:0.36,alpha:1)
func writeLine(_ text:String,_ x:Int,_ y:Int,_ size:CGFloat,_ bold:Bool = false) {
    let attr = NSAttributedString(string:text,attributes:[
        .init(kCTFontAttributeName as String): CTFontCreateWithName((bold ? "PingFangSC-Semibold" : "PingFangSC-Regular") as CFString,size,nil),
        .init(kCTForegroundColorAttributeName as String):bold ? teal : CGColor(gray:0.13,alpha:1)])
    ctx.textPosition = CGPoint(x:x,y:y)
    CTLineDraw(CTLineCreateWithAttributedString(attr),ctx)
}
for (i,pair) in content.enumerated() {
    ctx.beginPDFPage(nil)
    writeLine("PaperCtrlF    /    反应工程示例",48,414,14,true)
    writeLine(pair.0,48,342,28,true)
    ctx.setFillColor(teal);ctx.fill(CGRect(x:48,y:310,width:620,height:1))
    for (j,line) in pair.1.enumerated() { writeLine(line,48,260-j*47,16,j==0) }
    writeLine("\(i+1)",650,32,13)
    ctx.endPDFPage()
}
ctx.closePDF()
