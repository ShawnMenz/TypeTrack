import AppKit

let target = URL(fileURLWithPath: CommandLine.arguments[1])
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = pt * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let f = CGFloat(size) / 1024
        NSGraphicsContext.current?.cgContext.scaleBy(x: f, y: f)
        let box = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), xRadius: 188, yRadius: 188)
        NSGradient(starting: NSColor(srgbRed: 0.055, green: 0.19, blue: 0.24, alpha: 1),
                   ending: NSColor(srgbRed: 0.05, green: 0.42, blue: 0.43, alpha: 1))?.draw(in: box, angle: 75)
        let paper = NSColor(srgbRed: 0.91, green: 1, blue: 0.95, alpha: 1)
        for (i, width) in [378, 470, 556].enumerated() {
            let offset = CGFloat(i) * 72
            let rect = CGRect(x: CGFloat(1024-width)/2, y: 222 + offset,
                              width: CGFloat(width), height: 422)
                .offsetBy(dx: 0, dy: 144 - 2 * offset)
            paper.withAlphaComponent([0.46,0.74,1][i]).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 68, yRadius: 68).fill()
        }
        let mark = NSBezierPath()
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        mark.lineWidth = 60
        mark.move(to: NSPoint(x: 384, y: 435))
        mark.line(to: NSPoint(x: 475, y: 346))
        mark.line(to: NSPoint(x: 643, y: 528))
        NSColor(srgbRed: 0.035, green: 0.30, blue: 0.31, alpha: 1).setStroke()
        mark.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(pt)x\(pt)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: target.appendingPathComponent(filename))
    }
}

// ICNS uses big-endian chunk sizes including the 8-byte chunk header.
func chunk(_ code: String, _ payload: Data) -> Data {
    var size = UInt32(8 + payload.count).bigEndian
    return Data(code.utf8) + Data(bytes: &size, count: 4) + payload
}
let kinds = ["icp4", "ic11", "icp5", "ic12", "ic07", "ic13", "ic08", "ic14", "ic09", "ic10"]
var payload = Data()
for (i, pt) in [16,32,128,256,512].enumerated() {
    for scale in [1,2] {
        let name = "icon_\(pt)x\(pt)" + (scale == 2 ? "@2x" : "") + ".png"
        let data = try Data(contentsOf: target.appendingPathComponent(name))
        payload += chunk(kinds[i*2+scale-1], data)
    }
}
try chunk("icns", payload).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
