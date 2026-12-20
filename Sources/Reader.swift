import Foundation
import PDFKit
import Vision

enum Reader {
    static func load(_ urls: [URL], ocr: Bool, job: Job, cache: [URL:Source] = [:]) throws -> [Source] {
        guard !urls.isEmpty else { throw IndexError("请先添加 PDF。") }
        var books = [Source]()
        for (index,url) in urls.enumerated() {
            try job.check()
            if let existing = cache[url] { books.append(existing); continue }
            let name = url.lastPathComponent
            guard let doc = PDFDocument(url:url) else { throw IndexError("打不开“\(name)”。请检查文件是否存在且为有效的 PDF。") }
            guard !doc.isLocked else { throw IndexError("“\(name)”有打开密码。请先在预览中解锁并另存可读取的副本。") }
            guard doc.pageCount > 0 else { throw IndexError("“\(name)”没有页面。") }
            var outline = [(Int,String)]()
            func visit(_ parent: PDFOutline, level: Int) {
                guard level < 4 else { return }
                for i in 0..<parent.numberOfChildren {
                    guard let item = parent.child(at:i) else { continue }
                    let action = item.action as? PDFActionGoTo
                    if let title = item.label?.flat, !title.isEmpty, let page = (item.destination ?? action?.destination)?.page {
                        let p = doc.index(for:page)
                        if p < doc.pageCount && !title.has(#"(?i)^(?:slide|幻灯片|page)\s*\d+$"#) {
                            outline.append((p,title))
                        }
                    }
                    visit(item,level:level+1)
                }
            }
            if let root = doc.outlineRoot { visit(root,level:0) }
            var pages = [Page]()
            for i in 0..<doc.pageCount {
                try job.check()
                let progress = 0.62 * (Double(index) + Double(i)/Double(doc.pageCount))/Double(urls.count)
                let label = "\(name)   \(i+1) / \(doc.pageCount)"
                if i%4 == 0 || i == doc.pageCount-1 { job.progress(label,progress) }
                let result = try autoreleasepool { () -> Page in
                    guard let p = doc.page(at:i) else { throw IndexError("无法读取“\(name)”第 \(i+1) 页。") }
                    let original = clean(p.string ?? "")
                    let sparse = original.filter(\.isLetter).count < 8
                    var final = original, used = false
                    var thumb: Data?
                    if sparse {
                        if let tiny = raster(p,side:128), let data = tiny.dataProvider?.data { thumb = data as Data }
                        if ocr {
                            job.progress("识别扫描页 · " + label,progress)
                            if let img = raster(p,side:2180), let guess = try? recognize(img),
                               guess.filter(\.isLetter).count > original.filter(\.isLetter).count {
                                used = true
                                final = guess
                            }
                        }
                    }
                    return Page(final,ocr:used,sparse:final.filter(\.isLetter).count < 8, thumbnail:thumb)
                }
                pages.append(result)
            }
            books.append(Source(url:url,pages:pages,outline:outline))
        }
        return books
    }

    static func clean(_ text: String) -> String {
        var result = text.replacingOccurrences(of:"\r",with:"\n")
        for (symbol,replacement) in [("\u{f03d}","="),("\u{f02d}","−"),("\u{f02b}","+"),("\u{f0d7}","×"),("\u{f02f}","/"),("\u{f06d}","μ"),("\u{f044}","Δ"),("\u{f0b0}","°"),("\u{f0d5}","∏"),("\u{f061}","α")] {
            result = result.replacingOccurrences(of:symbol,with:replacement)
        }
        return result.regex(#"[\p{Co}\x{FFFC}\x{FFFD}\x00-\x09\x0B-\x1F\x{00AD}\x{200B}]"#," ").cleanedLines.joined(separator:"\n")
    }

    static func raster(_ page: PDFPage, side: CGFloat) -> CGImage? {
        var rect = page.bounds(for:.cropBox)
        guard rect.width > 0, rect.height > 0 else { return nil }
        if page.rotation % 180 != 0 { rect.size = NSSize(width:rect.height,height:rect.width) }
        let scale = side/max(rect.width,rect.height)
        let w = max(1,Int((rect.width*scale).rounded())), h = max(1,Int((rect.height*scale).rounded()))
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                                  space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray:1,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:w,height:h))
        ctx.scaleBy(x:scale,y:scale)
        page.draw(with:.cropBox,to:ctx)
        return ctx.makeImage()
    }

    static func recognize(_ image: CGImage) throws -> String {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = ["zh-Hans","en-US"]
        req.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage:image,options:[:]).perform([req])
        return clean((req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:"\n"))
    }
}
