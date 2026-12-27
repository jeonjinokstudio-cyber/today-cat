import AppKit
import Darwin
import SwiftUI

struct Processor {
  private var last: [UInt32]?
  mutating func sample() -> Double? {
    var info = host_cpu_load_info()
    var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    let result = withUnsafeMutablePointer(to: &info) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
        host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n)
      }
    }
    guard result == KERN_SUCCESS else { return nil }
    let t = info.cpu_ticks
    let values = [t.0, t.1, t.2, t.3]
    defer { last = values }
    guard let last else { return nil }
    let delta = zip(values, last).map { Double($0 &- $1) }
    let total = delta.reduce(0, +)
    return total > 0 ? 1 - delta[Int(CPU_STATE_IDLE)] / total : nil
  }
}
final class MenuPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}
@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let folder: URL
  let model: Model
  let panel = MenuPanel(
    contentRect: NSRect(x: 0, y: 0, width: 388, height: 520), styleMask: [.borderless],
    backing: .buffered, defer: false)
  var item: NSStatusItem!
  var work: NSWindow?
  var sampler = Processor()
  var cpu: Double = 0
  let icon = CatStatus()
  var screensAsleep = false
  private var clock: Timer?
  private var elapsed = 0
  var monitor: Any?
  var lastIconPress = -Double.infinity
  var iconDismissed = -Double.infinity
  var initial = true
  var alarm: AlarmController!
  override init() {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
      0]
    folder = support.appendingPathComponent("TodayCatOpen", isDirectory: true)
    model = Model(file: folder.appendingPathComponent("state.json"))
    super.init()
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    model.health.sample(nil, disk: true)
    item = NSStatusBar.system.statusItem(withLength: 26)
    guard let button = item.button else {
      NSApp.terminate(nil)
      return
    }
    button.wantsLayer = true
    button.imagePosition = .imageOnly
    button.addToolTip(NSRect(x: 0, y: 0, width: 200, height: 60), owner: self, userData: nil)
    button.setAccessibilityLabel("오늘 고양이 Open")
    button.target = self
    button.action = #selector(statusPressed)
    button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.isReleasedWhenClosed = false
    panel.level = .popUpMenu
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.title = "오늘 고양이 Open"
    panel.delegate = self
    panel.contentView = NSHostingView(rootView: Panel(m: model))
    model.close = { [weak self] in self?.hide() }
    model.expand = { [weak self] in self?.expandWindow() }
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      if self?.record(e) == true { return nil }
      if self?.shortcut(e) == true { return nil }
      guard let self, self.panel.isKeyWindow, e.window === self.panel,
        e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
      else { return e }
      if e.keyCode == 53 {
        if let editor = self.panel.firstResponder as? NSTextView, editor.hasMarkedText() {
          return e
        }
        self.model.back()
        return nil
      }
      if e.keyCode == 45 && self.model.screen == .day && !self.model.editing {
        self.model.beginEntry()
        return nil
      }
      return e
    }
    let edit = NSMenu()
    let group = NSMenuItem()
    edit.addItem(group)
    let sub = NSMenu(title: "편집")
    for (title, action, key) in [
      ("잘라내기", "cut:", "x"), ("복사", "copy:", "c"), ("붙여넣기", "paste:", "v"),
      ("전체 선택", "selectAll:", "a"), ("실행 취소", "undo:", "z"),
    ] {
      sub.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
    }
    group.submenu = sub
    NSApp.mainMenu = edit
    alarm = AlarmController(model: model)
    alarm.onChange = { [weak self] in self?.updateMotion() }
    model.finished = { [weak self] ended, next, end in
      self?.alarm.ring(ended: ended, next: next, at: end)
    }
    installKeys()
    installMotion()
    model.runningChanged = { [weak self] in self?.scheduleClock() }
    scheduleClock()
    NotificationCenter.default.addObserver(
      self, selector: #selector(changed), name: .EKEventStoreChanged, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(changed), name: NSWorkspace.didWakeNotification, object: nil)
    initial = false
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !initial { expandWindow() }
    return true
  }
  @objc func changed(_ note: Notification) {
    DispatchQueue.main.async {
      self.model.tick()
      if self.panel.isVisible { self.model.refresh() }
    }
  }
  private var showingUI: Bool { panel.isVisible || work?.isVisible == true }

  // Hidden and paused, the next scheduled job is the three-second health sample.
  func scheduleClock() {
    let interval: TimeInterval = showingUI || model.state.deadline != nil ? 1 : 3
    guard clock?.timeInterval != interval else { return }
    clock?.invalidate()
    let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.pulse(seconds: Int(interval)) }
    }
    timer.tolerance = 0.24
    clock = timer
  }

  func pulse(seconds: Int) {
    let before = elapsed
    elapsed += seconds
    // Check crossed boundaries even when the cadence changes mid-minute.
    let minute = elapsed / 60 != before / 60
    let due = model.state.deadline.map { elapsed / 5 != before / 5 || $0 <= Date() } ?? false
    if showingUI || due { model.tick() }
    if alarm.visible && model.state.deadline != nil { alarm.dismiss() }
    if minute && showingUI { model.refresh() }
    if elapsed / 3 != before / 3 && !screensAsleep {
      let pct = sampler.sample()
      if let pct { cpu = pct }
      measure(pct, disk: minute)
    }
    updateMotion()
    scheduleClock()
  }
  func measure(_ pct: Double?, disk: Bool) {
    model.health.sample(pct, disk: disk)
  }
  var leaveTimer: Timer?
  var outsideSince: TimeInterval?
  var closeDelay: Int {
    get { UserDefaults.standard.object(forKey: "panelExitSeconds") as? Int ?? 3 }
    set {
      UserDefaults.standard.set(newValue, forKey: "panelExitSeconds")
      watchPointer()
    }
  }
  func watchPointer() {
    leaveTimer?.invalidate()
    leaveTimer = nil
    outsideSince = nil
    guard panel.isVisible, closeDelay > 0 else { return }
    leaveTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
      MainActor.assumeIsolated {
        guard let self, self.panel.isVisible else {
          timer.invalidate()
          return
        }
        self.checkPointer(NSEvent.mouseLocation, at: ProcessInfo.processInfo.systemUptime)
      }
    }
  }
  func checkPointer(_ p: NSPoint, at now: Double) {
    let overIcon =
      item.button.map { b in
        b.window?.convertToScreen(b.convert(b.bounds, to: nil)).contains(p) == true
      } ?? false
    guard closeDelay > 0, !panel.frame.contains(p), !overIcon, !model.editing,
      !model.choosing, !model.connecting, panel.attachedSheet == nil,
      !(panel.firstResponder is NSTextView), NSEvent.pressedMouseButtons == 0
    else {
      outsideSince = nil
      return
    }
    guard let start = outsideSince else {
      outsideSince = now
      return
    }
    if now - start >= Double(closeDelay) { hide() }
  }
  func hide() {
    leaveTimer?.invalidate()
    leaveTimer = nil
    outsideSince = nil
    panel.orderOut(nil)
  }
  func show() {
    guard let button = item.button, let screen = button.window?.screen ?? NSScreen.main else {
      return
    }
    measure(elapsed >= 3 ? cpu : nil, disk: true)
    updateMotion()
    model.tick()
    model.refresh()
    let area = screen.visibleFrame
    let center = button.window?.frame.midX ?? area.maxX
    let x = min(max(center - 194, area.minX + 6), area.maxX - 394)
    panel.setFrameOrigin(NSPoint(x: x.rounded(), y: max(area.minY, area.maxY - 528)))
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
    scheduleClock()
    watchPointer()
  }
  func dismissOnBlur() {
    guard panel.isVisible, !model.choosing, !model.connecting else { return }
    if let button = item.button, let w = button.window,
      w.convertToScreen(button.convert(button.bounds, to: nil)).contains(NSEvent.mouseLocation)
    {
      iconDismissed = ProcessInfo.processInfo.systemUptime
    }
    hide()
  }
  func windowDidResignKey(_ notification: Notification) {
    if !NSApp.isActive { dismissOnBlur() }
  }
  func applicationDidResignActive(_ notification: Notification) {
    dismissOnBlur()
  }
}
#if !TESTING
  @main struct Main {
    @MainActor static func main() {
      let app = NSApplication.shared
      let delegate = Delegate()
      app.delegate = delegate
      withExtendedLifetime(delegate) { app.run() }
    }
  }
#endif
