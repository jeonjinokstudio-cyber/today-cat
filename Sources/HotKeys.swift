import AppKit
import Carbon.HIToolbox
import Combine

enum Shortcut: String, CaseIterable, Codable {
  case timer, next, panel, task, quick
  var title: String {
    switch self {
    case .timer: return "타이머 시작·일시정지·재개"
    case .next: return "알람 후 다음 타이머 이어가기"
    case .panel: return "오늘 패널 열기·닫기"
    case .task: return "새 할 일 입력"
    case .quick: return "수집함에 빠른 입력"
    }
  }
  var standard: Chord {
    switch self {
    case .quick: return Chord(letter: "Space")
    case .timer: return Chord(letter: "T")
    case .next: return Chord(letter: "Return", key: 36)
    case .panel: return Chord(letter: "C")
    case .task: return Chord(letter: "N")
    }
  }
}
struct Chord: Codable, Equatable {
  var letter: String
  var mods = "⌃⌥⌘"
  var enabled = true
  var key: UInt32? = nil
  static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init) + ["Space"]
  static let codes: [UInt32] = [
    0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6,
    49,
  ]
  static let order: [(String, Int)] = [
    ("⌃", controlKey), ("⌥", optionKey), ("⇧", shiftKey), ("⌘", cmdKey),
  ]
  static let names: [UInt16: String] = [
    36: "Return", 49: "Space", 48: "Tab", 51: "Delete", 117: "⌦", 123: "←", 124: "→", 125: "↓",
    126: "↑", 115: "Home", 119: "End", 116: "PageUp", 121: "PageDown",
    18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
    109: "F10", 103: "F11", 111: "F12",
  ]
  init(letter: String, mods: String = "⌃⌥⌘", enabled: Bool = true, key: UInt32? = nil) {
    self.letter = letter
    self.mods = mods
    self.enabled = enabled
    self.key = key
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    letter = try c.decode(String.self, forKey: .letter)
    mods = try c.decodeIfPresent(String.self, forKey: .mods) ?? "⌃⌥⌘"
    enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    key = try c.decodeIfPresent(UInt32.self, forKey: .key)
  }
  static func == (a: Chord, b: Chord) -> Bool {
    a.code == b.code && a.mask == b.mask && a.enabled == b.enabled
  }
  var code: UInt32? { key ?? Self.letters.firstIndex(of: letter).map { Self.codes[$0] } }
  var mask: UInt32 { UInt32(Self.order.filter { mods.contains($0.0) }.reduce(0) { $0 | $1.1 }) }
  var display: String { mods + (letter == "Return" ? "↩" : letter) }
  /// Builds a chord from a recorded key press. Needs ⌘, ⌃ or ⌥ so plain typing is never captured system-wide.
  static func recorded(_ e: NSEvent) -> Chord? {
    let f = e.modifierFlags.intersection([.control, .option, .shift, .command])
    guard !f.intersection([.control, .option, .command]).isEmpty else { return nil }
    var symbols = ""
    if f.contains(.control) { symbols += "⌃" }
    if f.contains(.option) { symbols += "⌥" }
    if f.contains(.shift) { symbols += "⇧" }
    if f.contains(.command) { symbols += "⌘" }
    let name: String
    if let n = names[e.keyCode] {
      name = n
    } else if let i = codes.firstIndex(of: UInt32(e.keyCode)) {
      name = letters[i]
    } else if let ch = e.charactersIgnoringModifiers?.uppercased(), let first = ch.first,
      !ch.isEmpty, first.isLetter || first.isNumber || first.isPunctuation || first.isSymbol
    {
      name = String(first)
    } else {
      return nil
    }
    return Chord(letter: name, mods: symbols, key: UInt32(e.keyCode))
  }
}
private let hotSignature: OSType = 0x5443_4F70
private let carbonReceiver: EventHandlerUPP = { _, event, context in
  guard let event, let context else { return OSStatus(eventNotHandledErr) }
  var id = EventHotKeyID()
  let status = GetEventParameter(
    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
    MemoryLayout<EventHotKeyID>.size, nil, &id)
  guard status == noErr, id.signature == hotSignature else { return OSStatus(eventNotHandledErr) }
  let serial = id.id
  let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
  return MainActor.assumeIsolated {
    let b = Unmanaged<GlobalBindings>.fromOpaque(context).takeUnretainedValue()
    b.receive(serial, pressed: pressed)
    return noErr
  }
}

@MainActor final class GlobalBindings: ObservableObject {
  let storage: URL
  @Published private(set) var choices = [String: Chord]()
  @Published private(set) var failures = [Shortcut: String]()
  @Published var warning = ""
  private var handler: EventHandlerRef?
  private var registered = [Shortcut: UInt32]()
  private var refs = [UInt32: EventHotKeyRef]()
  private var serial: UInt32 = 0
  private var held = Set<UInt32>()
  private var invalidFile = false
  var action: ((Shortcut) -> Void)?
  /// While a shortcut is being recorded in settings, presses of already-registered combos are captured instead of run.
  @Published var recording: Shortcut?
  init(folder: URL) {
    storage = folder.appendingPathComponent("hotkeys.json")
    if FileManager.default.fileExists(atPath: storage.path) {
      do {
        let data = try JSONDecoder().decode([String: Chord].self, from: Data(contentsOf: storage))
        guard data.values.allSatisfy({ $0.code != nil }) else {
          throw CocoaError(.fileReadCorruptFile)
        }
        choices = data
      } catch {
        invalidFile = true
        warning = "단축키 파일을 읽지 못했습니다. 기존 파일을 보존합니다."
      }
    }
  }
  func choice(_ key: Shortcut) -> Chord { choices[key.rawValue] ?? key.standard }
  func label(_ key: Shortcut) -> String {
    let v = choice(key)
    if !v.enabled { return "꺼짐" }
    if registered[key] == nil { return v.display + " (등록 안 됨)" }
    return v.display
  }
  func active(_ key: Shortcut) -> Bool { registered[key] != nil }
  func start() {
    guard !invalidFile else { return }
    var kinds = [
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
    ]
    guard
      InstallEventHandler(
        GetApplicationEventTarget(), carbonReceiver, 2, &kinds,
        Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    else {
      warning = "단축키를 등록하지 못했습니다."
      return
    }
    for key in Shortcut.allCases where choice(key).enabled {
      if let id = register(key, choice(key)) { registered[key] = id }
    }
  }
  func stop() {
    for id in Array(registered.values) { release(id) }
    registered.removeAll()
    if let handler {
      RemoveEventHandler(handler)
      self.handler = nil
    }
  }
  func receive(_ id: UInt32, pressed: Bool) {
    guard let key = registered.first(where: { $0.value == id })?.key else { return }
    if !pressed {
      held.remove(id)
      return
    }
    guard held.insert(id).inserted else { return }
    if let target = recording {
      recording = nil
      change(target, choice(key))
      return
    }
    action?(key)
  }
  func endPress() { held.removeAll() }
  private func reserved(_ chord: Chord) -> Bool {
    var array: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&array) == noErr,
      let a = array?.takeRetainedValue() as? [[String: Any]]
    else { return false }
    return a.contains { entry in
      (entry["kHISymbolicHotKeyEnabled"] as? NSNumber)?.boolValue == true
        && (entry["kHISymbolicHotKeyCode"] as? NSNumber)?.uint32Value == chord.code
        && (entry["kHISymbolicHotKeyModifiers"] as? NSNumber)?.uint32Value == chord.mask
    }
  }
  private func register(_ key: Shortcut, _ chord: Chord) -> UInt32? {
    let reason = "\(chord.display)은 이미 사용 중이거나 등록할 수 없습니다."
    let commandSpace = chord.code == 49 && chord.mods == "⌘"
    guard !Shortcut.allCases.contains(where: { $0 != key && active($0) && choice($0) == chord })
    else {
      failed(key, reason)
      return nil
    }
    serial &+= 1
    guard handler != nil, let code = chord.code else {
      failed(key, reason)
      return nil
    }
    guard !reserved(chord) else {
      failed(
        key,
        commandSpace
          ? reason + " 시스템 설정 > 키보드 > 키보드 단축키 > Spotlight에서 ⌘Space를 꺼 주세요. 끈 뒤 재시도를 누르세요." : reason)
      return nil
    }
    var ref: EventHotKeyRef?
    let id = EventHotKeyID(signature: hotSignature, id: serial)
    var status = RegisterEventHotKey(
      code, chord.mask, id, GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
    if status == eventHotKeyExistsErr && commandSpace {
      status = RegisterEventHotKey(code, chord.mask, id, GetApplicationEventTarget(), 0, &ref)
    }
    guard status == noErr, let ref else {
      failed(key, reason + " (\(status))")
      return nil
    }
    refs[serial] = ref
    return serial
  }
  private func failed(_ key: Shortcut, _ message: String) {
    if active(key) {
      warning = message + " 기존 조합을 유지합니다."
    } else {
      failures[key] = message
      warning = message
    }
  }
  private func release(_ id: UInt32) {
    if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
    held.remove(id)
  }
  func change(_ key: Shortcut, _ candidate: Chord) {
    guard !invalidFile, candidate.code != nil else { return }
    let previous = registered[key]
    if choice(key) == candidate && previous != nil {
      warning = ""
      return
    }
    let replacement = candidate.enabled ? register(key, candidate) : nil
    guard !candidate.enabled || replacement != nil else { return }
    var updated = choices
    updated[key.rawValue] = candidate
    do {
      try FileManager.default.createDirectory(
        at: storage.deletingLastPathComponent(), withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      try JSONEncoder().encode(updated).write(to: storage, options: .atomic)
    } catch {
      if let replacement { release(replacement) }
      warning = "단축키를 저장하지 못해 기존 설정을 유지합니다."
      return
    }
    if let previous { release(previous) }
    registered[key] = replacement
    choices = updated
    failures[key] = nil
    warning = ""
  }
}
