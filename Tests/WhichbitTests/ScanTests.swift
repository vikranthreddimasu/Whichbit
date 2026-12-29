import AppKit
import CoreText
import PDFKit
import Testing
@testable import Whichbit

@Test @MainActor func headerOverScanAndNativeText() throws {
    var box = CGRect(x:0,y:0,width:612,height:792)
    let data = NSMutableData()
    let consumer = try #require(CGDataConsumer(data:data))
    let pdf = try #require(CGContext(consumer:consumer,mediaBox:&box,nil))
    func draw(_ text: String, in context: CGContext, y: CGFloat) {
        context.textPosition = CGPoint(x:45,y:y)
        let attributes: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:24)]
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:attributes)),context)
    }
    let raster = try #require(CGContext(data:nil,width:612,height:792,bitsPerComponent:8,bytesPerRow:0,
                                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue))
    raster.setFillColor(gray:1,alpha:1)
    raster.fill(box)
    raster.setFillColor(gray:0,alpha:1)
    draw("Orchid Observatory counted 37 meteors.",in:raster,y:400)
    pdf.beginPDFPage(nil)
    pdf.draw(try #require(raster.makeImage()),in:box)
    draw("Field survey report for August",in:pdf,y:747)
    pdf.endPDFPage()
    pdf.beginPDFPage(nil)
    draw("Ordinary digital text in the body.",in:pdf,y:400)
    pdf.endPDFPage()
    pdf.beginPDFPage(nil)
    pdf.endPDFPage()
    pdf.closePDF()
    let document = try #require(PDFDocument(data:data as Data))
    let header = try #require(document.page(at:0))
    let native = try #require(document.page(at:1))
    #expect((header.string ?? "").count > 15)
    #expect(Importer.needsScan(header,text:header.string ?? ""))
    #expect(!Importer.needsScan(native,text:native.string ?? ""))
    let pages = try Importer.pdf(data as Data)
    #expect(pages.count == 3)
    #expect(pages.first?.text.contains("37") == true)
    #expect(pages.last?.text.isEmpty == true)
}
