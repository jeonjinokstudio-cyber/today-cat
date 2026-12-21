import AppKit

enum Badge: String, Codable, CaseIterable {
  case arc = "A  꼬리 원호"
  case bar = "B  발밑 막대"
  case number = "C  남은 분"
  case dots = "D  다섯 점"
}
@MainActor func badgeImage(_ cat: NSImage, _ badge: Badge, _ remaining: Int, _ duration: Int)
  -> NSImage
{
  let ratio = max(0, min(1, Double(remaining) / Double(duration)))
  let w: CGFloat = badge == .number ? 44 : badge == .arc ? 33 : 26
  let art = NSImage(size: NSSize(width: w, height: 18))
  art.lockFocus()
  NSColor.black.set()
  let x: CGFloat = badge == .arc ? 7 : 0
  let y: CGFloat = badge == .bar || badge == .dots ? 2 : 1
  cat.draw(at: NSPoint(x: x, y: y), from: .zero, operation: .sourceOver, fraction: 1)
  if badge == .number {
    let s = "\(Int(ceil(Double(remaining)/60)))" as NSString
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
      .foregroundColor: NSColor.black,
    ]
    s.draw(at: NSPoint(x: 27, y: 2), withAttributes: attrs)
  } else if badge == .bar {
    NSColor.black.withAlphaComponent(0.22).setFill()
    NSBezierPath(roundedRect: NSRect(x: 2, y: 0, width: 22, height: 2), xRadius: 1, yRadius: 1)
      .fill()
    NSColor.black.setFill()
    NSBezierPath(
      roundedRect: NSRect(x: 2, y: 0, width: 22 * ratio, height: 2), xRadius: 1, yRadius: 1
    ).fill()
  } else if badge == .dots {
    for i in 0..<Int(ceil(5 * ratio)) {
      NSBezierPath(ovalIn: NSRect(x: 2 + i * 5, y: 0, width: 2, height: 2)).fill()
    }
  } else {
    for (portion, alpha) in [(1.0, 0.20), (ratio, 1.0)] where portion > 0 {
      NSColor.black.withAlphaComponent(alpha).setStroke()
      let p = NSBezierPath()
      p.lineCapStyle = .round
      p.lineWidth = 1.65
      p.appendArc(
        withCenter: NSPoint(x: 8, y: 9), radius: 7, startAngle: 265, endAngle: 265 - 170 * portion,
        clockwise: true)
      p.stroke()
    }
  }
  art.unlockFocus()
  art.isTemplate = true
  return art
}
