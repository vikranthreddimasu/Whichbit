import AppKit
import CoreText

enum PrintExport {
    static func render(_ output: Output) throws -> Data {
        let data = NSMutableData()
        let slides = output.format == .slides
        var bounds = CGRect(x:0,y:0,width:slides ? 960 : 612,height:slides ? 540 : 792)
        guard let consumer = CGDataConsumer(data:data),
              let context = CGContext(consumer:consumer,mediaBox:&bounds,nil) else { throw Problem("Could not create PDF.") }
        var number = 0
        let margin: CGFloat = slides ? 66 : 50
        let textBox = bounds.insetBy(dx:margin,dy:margin+23)
        func styled(_ string: String, size: CGFloat, bold: Bool = false, gray: CGFloat = 0.13) -> NSAttributedString {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = size*0.28
            style.paragraphSpacing = size*0.6
            return NSAttributedString(string:string,attributes:[
                .font:NSFont.systemFont(ofSize:size,weight:bold ? .semibold:.regular),
                .foregroundColor:NSColor(white:gray,alpha:1),
                .paragraphStyle:style
            ])
        }
        func line(_ string: String, x: CGFloat, y: CGFloat) {
            let text = styled(string,size:slides ? 13:10,gray:0.37)
            context.textPosition = CGPoint(x:x,y:y)
            CTLineDraw(CTLineCreateWithAttributedString(text),context)
        }
        func write(_ text: NSAttributedString, footer: String) throws {
            let layout = CTFramesetterCreateWithAttributedString(text)
            var start = 0
            while start < text.length {
                number += 1
                context.beginPDFPage(nil)
                context.textMatrix = .identity
                context.setFillColor(CGColor(gray:1,alpha:1))
                context.fill(bounds)
                line(output.format.rawValue, x:margin, y:bounds.height-40)
                line(String(number),x:bounds.width-margin-18,y:bounds.height-40)
                line(footer.limited(78),x:margin,y:36)
                let frame = CTFramesetterCreateFrame(layout,CFRange(location:start,length:0),CGPath(rect:textBox,transform:nil),nil)
                CTFrameDraw(frame,context)
                let visible = CTFrameGetVisibleStringRange(frame)
                context.endPDFPage()
                guard visible.length > 0 else { throw Problem("PDF text could not fit on a page.") }
                start += visible.length
            }
        }
        if slides {
            for row in output.items {
                let ref = output.evidence[row.citation-1]
                let text = NSMutableAttributedString(string:"")
                text.append(styled(output.title.limited(64) + "\n\n",size:15,gray:0.36))
                text.append(styled(row.heading + "\n",size:38,bold:true))
                text.append(styled(row.detail,size:24))
                try write(text,footer:"[\(row.citation)] " + ref.title + " · " + ref.location)
            }
        } else {
            let text = NSMutableAttributedString(attributedString:styled(output.title + "\n",size:24,bold:true))
            if output.items.isEmpty { text.append(styled(output.body,size:13)) }
            for row in output.items {
                text.append(styled(row.heading + "\n",size:16,bold:true))
                if let alternatives = row.distractors {
                    text.append(styled((alternatives+[row.detail]).sorted().map { "• " + $0 }.joined(separator:"\n") + "\n",size:12))
                }
                text.append(styled(row.detail + " [\(row.citation)]\n\n",size:13))
            }
            if !output.evidence.isEmpty {
                text.append(styled("\nSources\n",size:18,bold:true))
                for (i,ref) in output.evidence.enumerated() {
                    text.append(styled("[\(i+1)] " + ref.title + " · " + ref.location + "\n",size:11,gray:0.32))
                }
            }
            try write(text,footer:output.title)
        }
        context.closePDF()
        return data as Data
    }
}
