import SwiftUI

@MainActor extension Delegate {
  func expandWindow() {
    hide()
    if work == nil {
      let win = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 994, height: 690),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      win.titleVisibility = .hidden
      win.titlebarAppearsTransparent = true
      win.title = "오늘 고양이 Open"
      win.isReleasedWhenClosed = false
      win.contentView = NSHostingView(rootView: Workspace(m: model, d: model.desk))
      win.contentMinSize = NSSize(width: 810, height: 570)
      win.setContentSize(NSSize(width: 994, height: 690))
      win.center()
      work = win
    }
    model.tick()
    model.refresh()
    NSApp.activate(ignoringOtherApps: true)
    work?.makeKeyAndOrderFront(nil)
    scheduleClock()
  }
  func shortcut(_ e: NSEvent) -> Bool {
    let m = model
    let d = m.desk
    let mods = e.modifierFlags.intersection([.command, .option, .shift, .control])
    let key = e.keyCode
    if e.window === panel && panel.isKeyWindow && mods == .command && key == 36 {
      expandWindow()
      return true
    }
    guard let win = work, e.window === win, win.isKeyWindow, win.attachedSheet == nil else {
      return false
    }
    let editor = win.firstResponder as? NSTextView
    if editor?.hasMarkedText() == true { return false }
    if key == 53 && mods.isEmpty {
      if d.draft != nil {
        d.cancel()
      } else if d.searching {
        d.searching = false
        d.search = ""
        d.tag = ""
      } else {
        d.selected = nil
      }
      return true
    }
    if key == 36 && mods == .command && d.draft != nil {
      m.commit()
      return true
    }
    if key == 13 && mods == .command {
      win.performClose(nil)
      return true
    }
    guard d.draft == nil else { return false }
    if mods == [.command, .option] && key == 49 {
      m.newTodo(quick: true)
      return true
    }
    if key == 45 {
      if mods == .command {
        m.newTodo()
        return true
      }
      if mods == [.command, .option] {
        m.organize(.project)
        return true
      }
      if mods == [.command, .shift] {
        m.organize(.heading)
        return true
      }
    }
    if mods == .command && key == 3 {
      d.searching = true
      d.focus = UUID()
      return true
    }
    if mods == .command, let idx = [18, 19, 20, 21, 23, 22, 26].firstIndex(of: Int(key)) {
      d.go(Shelf.allCases[idx])
      return true
    }
    if editor != nil && key != 125 && key != 126 { return false }
    if key == 6 && mods == .command {
      m.undo()
      return true
    }
    let rows = m.rows
    let index = rows.firstIndex(where: { $0.id == d.selected })
    if (key == 125 || key == 126) && mods.isEmpty && !rows.isEmpty {
      win.makeFirstResponder(nil)
      let n = index.map { $0 + (key == 125 ? 1 : -1) } ?? 0
      d.selected = rows[min(max(0, n), rows.count - 1)].id
      return true
    }
    guard let i = index else { return false }
    let t = rows[i]
    if t.p.removed != nil {
      if key == 36 {
        m.change(t) { $0.removed = nil }
        return true
      }
      return false
    }
    if key == 36 && mods.isEmpty {
      d.open(t)
      return true
    }
    guard mods == .command else { return false }
    switch key {
    case 40: m.toggle(t.id)
    case 17: m.change(t) { $0.set(.today) }
    case 14: m.change(t) { $0.set(.evening) }
    case 15: m.change(t) { $0.set(.anytime) }
    case 31: m.change(t) { $0.set(.someday) }
    case 51: m.change(t) { $0.removed = Date() }
    case 125: m.move(t, by: 1)
    case 126: m.move(t, by: -1)
    case 2:
      var v = t
      v.id = UUID()
      v.done = nil
      v.plan?.predecessor = nil
      _ = m.put(v)
      d.selected = v.id
    default: return false
    }
    return true
  }
}
