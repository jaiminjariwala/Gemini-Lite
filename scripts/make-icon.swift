import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("GeminiLite-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for (size, filename) in [(16,"icon_16x16"),(32,"icon_16x16@2x"),(32,"icon_32x32"),(64,"icon_32x32@2x"),(128,"icon_128x128"),(256,"icon_128x128@2x"),(256,"icon_256x256"),(512,"icon_256x256@2x"),(512,"icon_512x512"),(1024,"icon_512x512@2x")] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(size) / 1024
    let transform = NSAffineTransform(); transform.scale(by: scale); transform.concat()
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: 944, height: 944), xRadius: 210, yRadius: 210).fill()
    let logoURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Sources/GeminiLite/Resources/ProviderIcons/google.png")
    guard let logo = NSImage(contentsOf: logoURL) else { fatalError("Cannot render Gemini logo") }
    logo.draw(in: NSRect(x: 140, y: 140, width: 744, height: 744), from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    let rep = bitmap
    try rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(filename + ".png"))
    if size == 1024 { try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/gemini-lite-icon-preview.png")) }
}
let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try task.run(); task.waitUntilExit()
guard task.terminationStatus == 0 else { exit(1) }
