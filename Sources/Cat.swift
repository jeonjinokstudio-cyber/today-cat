import AppKit

// A front-facing cat drawn on a 26 x 16 grid. The holes let the background show through.
enum Cat {
  static func draw(in c: CGContext, ink: CGColor, lowSpace: Bool = false) {
    c.saveGState()
    defer { c.restoreGState() }
    c.setFillColor(ink)
    c.setStrokeColor(ink)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.setLineWidth(1.25)
    c.move(to: CGPoint(x: 4, y: 7))
    c.addLine(to: CGPoint(x: 5, y: 15.5))
    c.addLine(to: CGPoint(x: 10, y: 12))
    c.addQuadCurve(to: CGPoint(x: 16, y: 12), control: CGPoint(x: 13, y: 12.7))
    c.addLine(to: CGPoint(x: 21, y: 15.5))
    c.addLine(to: CGPoint(x: 22, y: 7))
    c.addCurve(
      to: CGPoint(x: 4, y: 7), control1: CGPoint(x: 22, y: -1.4), control2: CGPoint(x: 4, y: -1.4))
    c.fillPath()
    for x in [CGFloat(1), 25] {
      let dx: CGFloat = x < 13 ? 5 : -5
      for y in [CGFloat(4), 8] {
        c.move(to: CGPoint(x: x, y: y))
        c.addLine(to: CGPoint(x: x + dx, y: 6))
        c.strokePath()
      }
    }
    if lowSpace { c.fillEllipse(in: CGRect(x: 22.5, y: 12, width: 3.5, height: 3.5)) }
    c.setBlendMode(.clear)
    for x in [CGFloat(8), 16] {
      c.fillEllipse(in: CGRect(x: x, y: 6, width: 2, height: 3.5))
    }
    c.move(to: CGPoint(x: 11.5, y: 5.5))
    c.addLine(to: CGPoint(x: 13, y: 4.1))
    c.addLine(to: CGPoint(x: 14.5, y: 5.5))
    c.strokePath()
  }

  static func image(lowSpace: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: 26, height: 16), flipped: false) { _ in
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      draw(in: context, ink: NSColor.black.cgColor, lowSpace: lowSpace)
      return true
    }
    image.isTemplate = true
    return image
  }
}
