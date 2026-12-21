import AppKit

@main enum Icon {
  static func main() throws {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    for size in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let side = size * scale
        let bitmap = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let c = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
        let unit = CGFloat(side) / 36
        c.scaleBy(x: unit, y: unit)
        c.setFillColor(NSColor(srgbRed: 0.07, green: 0.19, blue: 0.21, alpha: 1).cgColor)
        c.addPath(
          CGPath(
            roundedRect: CGRect(x: 3, y: 3, width: 30, height: 30), cornerWidth: 7, cornerHeight: 7,
            transform: nil))
        c.fillPath()
        c.translateBy(x: 5, y: 10)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        Cat.draw(in: c, ink: NSColor(srgbRed: 1, green: 0.77, blue: 0.39, alpha: 1).cgColor)
        c.endTransparencyLayer()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(
          to: folder.appendingPathComponent(name))
      }
    }
  }
}
