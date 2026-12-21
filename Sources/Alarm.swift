import AppKit
import SwiftUI

/// End-of-segment alarm: chime + floating banner, then a short window where the global "next" shortcut starts the following segment.
@MainActor final class AlarmState: ObservableObject {
  @Published var ended = Phase.focus
  @Published var next = Phase.short
  @Published var remaining = 0
  @Published var total = 10
  @Published var expired = false
  @Published var keyLabel = ""
}
final class AlarmPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}
@MainActor final class AlarmController {
  static let waitKey = "alarmWaitSeconds"
  static var waitSeconds: Int {
    let v = UserDefaults.standard.integer(forKey: waitKey)
    return v > 0 ? min(max(v, 3), 120) : 10
  }
  let model: Model
  let state = AlarmState()
  private var panel: AlarmPanel?
  private var countdown: Timer?
  private var chime: Timer?
  private var until: Date?
  var onChange: () -> Void = {}
  init(model: Model) { self.model = model }
  /// Inside the response window (alarm ringing, not yet expired).
  var waiting: Bool { until != nil }
  var visible: Bool { panel?.isVisible == true }

  func ring(ended: Phase, next: Phase, at end: Date) {
    // Woke from sleep long after the end: no alarm, the timer simply waits.
    guard Date().timeIntervalSince(end) < 120 else { return }
    state.ended = ended
    state.next = next
    state.expired = false
    state.keyLabel = model.bindings.active(.next) ? model.bindings.choice(.next).display : ""
    let wait = Self.waitSeconds
    state.total = wait
    state.remaining = wait
    until = Date().addingTimeInterval(TimeInterval(wait))
    show()
    play()
    chime?.invalidate()
    chime = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.play() }
    }
    countdown?.invalidate()
    countdown = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.update() }
    }
    onChange()
  }
  private func play() {
    #if !TESTING
      (NSSound(named: "Glass")?.copy() as? NSSound)?.play()
    #endif
  }
  private func update() {
    guard let until else { return }
    let left = Int(ceil(until.timeIntervalSinceNow))
    if left <= 0 { expire() } else if left != state.remaining { state.remaining = left }
  }
  private func silence() {
    chime?.invalidate()
    chime = nil
    countdown?.invalidate()
    countdown = nil
    until = nil
  }
  /// No response in time: stop the alarm and leave the next segment waiting (not started).
  func expire() {
    silence()
    state.remaining = 0
    state.expired = true
    onChange()
  }
  func dismiss() {
    silence()
    panel?.orderOut(nil)
    onChange()
  }
  /// Global shortcut / banner button. Starts the prepared segment only if it has not begun yet.
  @discardableResult func startNext() -> Bool {
    let m = model
    m.tick()
    let fresh = m.state.deadline == nil && m.left == m.phase.length
    guard fresh else {
      if visible { dismiss() }
      return false
    }
    m.startPause()
    dismiss()
    return true
  }
  private func show() {
    if panel == nil {
      let p = AlarmPanel(
        contentRect: NSRect(x: 0, y: 0, width: 380, height: 150),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      p.backgroundColor = .clear
      p.isOpaque = false
      p.hasShadow = true
      p.level = .statusBar
      p.isReleasedWhenClosed = false
      p.hidesOnDeactivate = false
      p.becomesKeyOnlyIfNeeded = true
      p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
      p.title = "오늘 고양이 Open 알람"
      let host = NSHostingView(
        rootView: AlarmBanner(
          state: state, start: { [weak self] in self?.startNext() },
          close: { [weak self] in self?.dismiss() }))
      p.contentView = host
      panel = p
    }
    guard let p = panel else { return }
    let mouse = NSEvent.mouseLocation
    let screen =
      NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
    let size = p.contentView?.fittingSize ?? NSSize(width: 380, height: 150)
    let area = screen.visibleFrame
    p.setFrame(
      NSRect(
        x: area.maxX - size.width - 14, y: area.maxY - size.height - 10, width: size.width,
        height: size.height), display: true)
    p.orderFrontRegardless()
  }
}
private func span(_ p: Phase) -> String {
  let s = p.length
  return s >= 60 ? "\(s / 60)분" : "\(s)초"
}
struct AlarmBanner: View {
  @ObservedObject var state: AlarmState
  let start: () -> Void
  let close: () -> Void
  var body: some View {
    let accent = Color(red: 0.93, green: 0.45, blue: 0.2)
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: state.ended == .focus ? "cup.and.saucer.fill" : "flame.fill")
          .font(.system(size: 26)).foregroundStyle(accent).frame(width: 34)
        VStack(alignment: .leading, spacing: 4) {
          Text(state.ended == .focus ? "집중 끝! 쉬어 갈 시간이에요" : "\(state.ended.rawValue) 끝! 다시 집중할까요?")
            .font(.system(size: 16, weight: .bold))
          if state.expired {
            Text("반응이 없어 멈췄어요. 준비되면 \(state.next.rawValue)을 시작하세요.")
              .font(.system(size: 13)).foregroundStyle(.secondary)
          } else if state.keyLabel.isEmpty {
            Text("\(state.remaining)초 안에 아래 버튼으로 \(state.next.rawValue) \(span(state.next)) 바로 시작")
              .font(.system(size: 13)).foregroundStyle(.secondary)
          } else {
            Text(
              "\(state.remaining)초 안에 \(state.keyLabel) 누르면 \(state.next.rawValue) \(span(state.next)) 바로 시작"
            )
            .font(.system(size: 13)).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 0)
      }
      if !state.expired {
        ProgressView(value: Double(state.remaining), total: Double(max(state.total, 1))).tint(
          accent)
      }
      HStack {
        Spacer()
        Button("닫기", action: close).keyboardShortcut(.cancelAction)
        Button("\(state.next.rawValue) 시작", action: start).buttonStyle(.borderedProminent).tint(
          accent)
      }.controlSize(.regular)
    }
    .padding(16)
    .frame(width: 380)
    .background(RoundedRectangle(cornerRadius: 14).fill(.regularMaterial))
    .overlay(
      RoundedRectangle(cornerRadius: 14).strokeBorder(
        accent.opacity(state.expired ? 0.3 : 0.9), lineWidth: 2)
    )
    .accessibilityElement(children: .contain)
    .accessibilityLabel("오늘 고양이 Open 알람")
  }
}
