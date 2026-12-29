// Draws Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

let set = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let s = CGFloat(pixels) / 1024
        let key = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                               xRadius: 185 * s, yRadius: 185 * s)
        NSGradient(starting: NSColor(white: 0.24, alpha: 1), ending: NSColor(white: 0.08, alpha: 1))!.draw(in: key, angle: -90)
        key.addClip()
        let green = NSColor(red: 0.2, green: 0.84, blue: 0.36, alpha: 1)
        let center = NSPoint(x: 512 * s, y: 512 * s)
        NSGradient(starting: green.withAlphaComponent(0.6), ending: green.withAlphaComponent(0))!
            .draw(fromCenter: center, radius: 0, toCenter: center, radius: 420 * s, options: [])
        green.blended(withFraction: 0.35, of: .white)!.setFill()
        NSBezierPath(ovalIn: NSRect(x: 412 * s, y: 412 * s, width: 200 * s, height: 200 * s)).fill()
        NSGraphicsContext.current?.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: set.appending(path: name))
    }
}
let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
