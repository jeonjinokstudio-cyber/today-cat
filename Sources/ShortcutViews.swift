import SwiftUI

struct ShortcutSettings: View {
  @ObservedObject var keys: GlobalBindings
  @ObservedObject var m: Model
  let muted: Color
  let accent: Color
  @AppStorage(AlarmController.waitKey) var wait = 10
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Button {
          m.screen = .preferences
        } label: {
          Image(systemName: "chevron.left").frame(width: 30, height: 30)
        }.accessibilityLabel("설정으로 돌아가기")
        Text("전역 단축키").font(.system(size: 20, weight: .bold))
      }
      Text("다른 앱에서도 사용할 수 있습니다. 조합 버튼을 누른 뒤 원하는 키를 직접 누르면 바뀝니다(⌘·⌃·⌥ 중 하나 포함).").foregroundStyle(
        muted
      ).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
      ScrollView {
        VStack(alignment: .leading, spacing: 13) {
          ForEach(Shortcut.allCases, id: \.self) { key in
            let current = keys.choice(key)
            Divider()
            HStack {
              Text(key.title).font(.system(size: 14, weight: .medium))
              Spacer()
              Toggle(
                "사용",
                isOn: Binding(
                  get: { keys.choice(key).enabled },
                  set: { enabled in
                    var c = current
                    c.enabled = enabled
                    keys.change(key, c)
                  })
              )
              .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            HStack(spacing: 8) {
              Button {
                keys.warning = ""
                keys.recording = keys.recording == key ? nil : key
              } label: {
                Text(keys.recording == key ? "새 조합을 누르세요…" : keys.choice(key).display)
                  .font(.system(size: 13, weight: .medium)).monospacedDigit().frame(minWidth: 120)
              }.buttonStyle(.bordered).tint(keys.recording == key ? accent : nil)
                .accessibilityLabel(key.title + " 단축키 녹화")
              if keys.recording == key { Text("Esc 취소").font(.caption).foregroundStyle(muted) }
              Spacer()
              if keys.failures[key] != nil {
                Button("재시도") { keys.change(key, current) }.foregroundStyle(accent)
              }
              Button("기본값") {
                keys.recording = nil
                keys.change(key, key.standard)
              }.foregroundStyle(accent)
            }.buttonStyle(.automatic).controlSize(.small)
            if key == .next {
              Stepper(value: $wait, in: 3...60) {
                Text("알람 후 반응 대기  \(wait)초").font(.system(size: 13))
              }.controlSize(.small)
              Text("집중·휴식이 끝나 알람이 울린 뒤 이 시간 안에 누르면 다음 구간이 바로 시작됩니다. 지나면 멈춰서 기다립니다.").font(.caption)
                .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            if let error = keys.failures[key] {
              Text(error).foregroundStyle(.orange).font(.caption)
            }
          }
        }.padding(.horizontal, 2)
      }
      if !keys.warning.isEmpty {
        Text(keys.warning).foregroundStyle(.orange).font(.system(size: 13)).fixedSize(
          horizontal: false, vertical: true)
      } else {
        Text("⌃ Control    ⌥ Option    ⇧ Shift    ⌘ Command").font(.system(size: 12))
          .foregroundStyle(muted)
      }
    }.padding(20).onDisappear { keys.recording = nil }
  }
}
@MainActor extension Delegate {
  func installKeys() {
    model.bindings.action = { [weak self] action in self?.perform(action) }
    model.bindings.start()
    if !model.bindings.warning.isEmpty { model.message = "등록되지 않은 단축키가 있습니다. 설정에서 조합을 바꿔 주세요." }
  }
  /// Settings recorder: the next key press with ⌘, ⌃ or ⌥ becomes the shortcut. Esc cancels.
  func record(_ e: NSEvent) -> Bool {
    let keys = model.bindings
    guard let target = keys.recording else { return false }
    let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
    if e.keyCode == 53 && mods.isEmpty {
      keys.recording = nil
      keys.warning = ""
      return true
    }
    guard let chord = Chord.recorded(e) else {
      keys.warning = "⌘ · ⌃ · ⌥ 중 하나 이상과 함께 눌러 주세요. 취소는 Esc입니다."
      return true
    }
    keys.recording = nil
    keys.change(target, chord)
    return true
  }
  func applicationWillTerminate(_ notification: Notification) { model.bindings.stop() }
  func perform(_ key: Shortcut) {
    switch key {
    case .timer:
      model.startPause()
      updateMotion()
    case .next:
      alarm.startNext()
      updateMotion()
    case .panel:
      guard !model.choosing && !model.connecting else { return }
      if panel.isVisible { hide() } else { show() }
    case .task, .quick:
      guard !model.choosing && !model.connecting else { return }
      if !model.editing && model.draft.isEmpty
        && (model.desk.draft != nil || model.desk.editPlace != nil)
      {
        expandWindow()
        if model.desk.draft != nil { model.desk.focus = UUID() }
        return
      }
      model.screen = .day
      model.beginEntry(inbox: key == .quick)
      show()
      DispatchQueue.main.async {
        if self.panel.isKeyWindow && self.model.editing { self.model.focusTicket &+= 1 }
      }
    }
  }
  @objc func menuAction(_ sender: NSMenuItem) {
    guard let name = sender.representedObject as? String else { return }
    if let key = Shortcut(rawValue: name) {
      perform(key)
    } else if name == "settings" {
      model.message = ""
      model.screen = .hotkeys
      show()
    } else if name.hasPrefix("delay-"), let d = Int(name.dropFirst(6)) {
      closeDelay = d
    } else if name == "expand" {
      expandWindow()
    }
  }
  func shortcutMenu() -> NSMenu {
    let menu = NSMenu()
    func add(_ title: String, _ name: String) {
      let entry = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = name
      menu.addItem(entry)
    }
    for k in Shortcut.allCases {
      let title =
        k == .timer
        ? model.phase.rawValue + " "
          + (model.state.deadline != nil ? "일시정지" : model.left == model.phase.length ? "시작" : "재개")
        : k.title
      add(title + "     " + model.bindings.label(k), k.rawValue)
    }
    menu.addItem(.separator())
    add("전체 할 일 열기", "expand")
    add("전역 단축키 설정…", "settings")
    let delayMenu = NSMenu()
    for d in [3, 5, 0] {
      let choice = NSMenuItem(
        title: d == 0 ? "끄기" : "\(d)초 후", action: #selector(menuAction(_:)), keyEquivalent: "")
      choice.target = self
      choice.representedObject = "delay-\(d)"
      choice.state = closeDelay == d ? .on : .off
      delayMenu.addItem(choice)
    }
    let root = NSMenuItem(title: "커서가 나가면 자동 닫기", action: nil, keyEquivalent: "")
    root.submenu = delayMenu
    menu.addItem(root)
    return menu
  }
  @objc func statusPressed() {
    if NSApp.currentEvent?.type == .rightMouseUp, let button = item.button {
      let menu = shortcutMenu()
      menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
    } else if let e = NSApp.currentEvent, e.type == .leftMouseDown || e.type == .leftMouseUp {
      iconClick(e.timestamp, count: e.clickCount)
    } else {
      perform(.panel)
    }
  }
  func iconClick(_ time: Double, count: Int) {
    let gap = time - lastIconPress
    guard gap > 0.09, count <= 1 || gap > NSEvent.doubleClickInterval + 0.05 else { return }
    lastIconPress = time
    if !panel.isVisible && abs(time - iconDismissed) < 0.25 { return }
    perform(.panel)
  }
}
