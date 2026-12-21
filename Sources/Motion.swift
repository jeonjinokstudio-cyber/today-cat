import AppKit

@MainActor final class CatStatus {
  private struct Display: Equatable {
    let badge: Badge?
    let ticks: Int
    let scale: Int
    let lowSpace: Bool
  }

  private var previous: Display?
  private var period: TimeInterval = 0

  func update(_ item: NSStatusItem, model: Model, cpu: Double, asleep: Bool) {
    guard let button = item.button else { return }
    let length = model.phase.length
    let left = model.left
    let badge: Badge? =
      model.state.deadline == nil && left == length ? nil : (model.state.badge ?? .bar)
    let scale: Int
    switch badge {
    case .number: scale = max(60, length)
    case .dots: scale = 5
    case .arc: scale = 60
    case .bar: scale = 44
    case nil: scale = 1
    }
    let ticks = badge == .number ? ((left + 59) / 60) * 60 : (left * scale + length - 1) / length
    let current = Display(badge: badge, ticks: ticks, scale: scale, lowSpace: model.health.bag)
    if previous != current {
      let face = Cat.image(lowSpace: current.lowSpace)
      let icon = badge.map { badgeImage(face, $0, ticks, scale) } ?? face
      item.length = icon.size.width + 4
      button.image = icon
      previous = current
    }
    // Use one repeating layer transform. No per-frame timer or status image updates.
    let still =
      asleep || !model.state.runs || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let duration: TimeInterval =
      still ? 0 : model.health.urgent ? 0.25 : cpu < 0.15 ? 1.1 : cpu < 0.5 ? 0.7 : 0.45
    guard let layer = button.layer,
      period != duration || (duration > 0 && layer.animation(forKey: "nod") == nil)
    else { return }
    period = duration
    layer.removeAnimation(forKey: "nod")
    if duration > 0 {
      let nod = CABasicAnimation(keyPath: "transform.translation.y")
      nod.fromValue = -0.85
      nod.toValue = 0.85
      nod.duration = duration
      nod.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      nod.autoreverses = true
      nod.repeatCount = .infinity
      layer.add(nod, forKey: "nod")
    }
  }
}

extension Delegate: NSViewToolTipOwner {
  func installMotion() {
    let center = NSWorkspace.shared.notificationCenter
    for event in [
      NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
      NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification,
      NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
    ] {
      center.addObserver(self, selector: #selector(powerChanged(_:)), name: event, object: nil)
    }
    _ = sampler.sample()
    updateMotion()
  }

  @objc private func powerChanged(_ event: Notification) {
    if event.name != NSWorkspace.accessibilityDisplayOptionsDidChangeNotification {
      screensAsleep = [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification]
        .contains(event.name)
      model.bindings.endPress()
      sampler = Processor()
      if !screensAsleep { _ = sampler.sample() }
    }
    updateMotion()
  }

  func updateMotion() { icon.update(item, model: model, cpu: cpu, asleep: screensAsleep) }

  nonisolated func view(
    _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
    userData: UnsafeMutableRawPointer?
  ) -> String {
    MainActor.assumeIsolated {
      String(format: "%@ %02d:%02d", model.phase.rawValue, model.left / 60, model.left % 60)
    }
  }
}
