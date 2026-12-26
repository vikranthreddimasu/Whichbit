import AppKit

// Three paper leaves share a binding. Draw each scale directly so the negative
// space between the leaves and the outer silhouette survive at Dock sizes.
func mark(_ context: CGContext, pixels: Int) {
    context.scaleBy(x:1,y:-1)
    context.translateBy(x:0,y:-1024)
    let tile = CGPath(roundedRect:CGRect(x:100,y:100,width:824,height:824),cornerWidth:188,cornerHeight:188,transform:nil)
    func gray(_ v:CGFloat,_ a:CGFloat = 1) -> CGColor {
        CGColor(srgbRed:v,green:v,blue:min(1,v + 0.008),alpha:a)
    }
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-14),blur:22,color:gray(0,0.26))
    context.addPath(tile); context.setFillColor(gray(0.097)); context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(tile); context.clip()
    context.addPath(tile); context.setLineWidth(7); context.setStrokeColor(gray(1,0.16)); context.strokePath()
    context.restoreGState()

    func leaf(_ tone:CGFloat,_ points: [(Int,Int)]) {
        let path = CGMutablePath()
        var i = 0
        func next() -> CGPoint {
            defer { i += 1 }
            return CGPoint(x:points[i].0,y:points[i].1)
        }
        path.move(to:next())
        while i < points.count {
            let a = next(), b = next(), end = next()
            path.addCurve(to:end,control1:a,control2:b)
        }
        path.closeSubpath()
        context.addPath(path); context.setFillColor(gray(tone)); context.fillPath()
    }

    // The trailing leaf, the turning page and the upright bookmark.
    leaf(pixels <= 32 ? 0.68:0.55, [
        (336,758), (465,660),(590,600),(772,589),
        (798,587),(801,595),(793,617),
        (783,647),(768,695),(755,726),
        (746,748),(737,754),(711,753),
        (606,747),(467,752),(336,758)])
    leaf(0.81,[
        (307,728), (435,526),(540,426),(720,364),
        (744,356),(752,361),(746,384),
        (736,424),(724,473),(714,515),
        (708,538),(702,542),(677,546),
        (544,568),(423,631),(307,728)])
    leaf(0.985,[
        (261,703), (261,611),(261,493),(261,390),
        (261,348),(271,332),(307,314),
        (368,283),(437,257),(514,239),
        (536,234),(543,240),(543,262),
        (543,310),(543,357),(543,399),
        (543,421),(539,430),(520,443),
        (419,514),(329,606),(261,703)])
}

// Each ICNS record begins with its four-byte type and a big-endian length
// that includes the header. The outer record contains the ten PNG records.
func record(_ type: String, _ payload: Data) -> Data {
    var data = Data(type.utf8)
    withUnsafeBytes(of: UInt32(payload.count + 8).bigEndian) { data.append(contentsOf: $0) }
    data.append(payload)
    return data
}

func png(pixels: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw CocoaError(.fileWriteUnknown)
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = graphics
    let scale = CGFloat(pixels) / 1024
    graphics.cgContext.scaleBy(x: scale, y: scale)
    mark(graphics.cgContext, pixels: pixels)
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return data
}

let sizes = [
    (16, "icp4", "ic11"), (32, "icp5", "ic12"), (128, "ic07", "ic13"),
    (256, "ic08", "ic14"), (512, "ic09", "ic10")
]
var records = Data()
for (size, standard, retina) in sizes {
    records.append(record(standard, try png(pixels: size)))
    records.append(record(retina, try png(pixels: size * 2)))
}
try record("icns", records).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
