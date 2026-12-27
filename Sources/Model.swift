import AppKit
import Combine
import EventKit

struct Todo: Codable, Identifiable, Equatable {
  var id = UUID()
  var name: String
  var done: Date?
  var plan: Plan?
}
struct State: Codable, Equatable {
  var todos: [Todo] = []
  var folders: [URL] = []
  var light: Bool? = nil
  var runs = true
  var calendars = false
  var reminders = false
  var preferredList: String?
  var returnPoint: ReturnPoint?
  var deadline: Date?
  var seconds = Phase.focus.length
  var phase: Phase?
  var cycle: Int?
  var log: [FocusRecord]?
  var focusItem: UUID?
  var badge: Badge?
  var places: [Place]?
  var ordering: Ordering?
  var remoteTags: [String: [String]]?
}
enum Screen { case health, day, sessions, hotkeys, preferences, projects, keys, appointment }
@MainActor final class Model: ObservableObject {
  @Published var health = Health()
  @Published private(set) var state: State
  @Published var now = Date()
  @Published var screen = Screen.day
  @Published var draft = ""
  @Published var editing = false
  @Published var query = ""
  @Published var chosen = "Capture One"
  @Published var message = ""
  @Published var remote: [Remote] = []
  @Published var inbox: [Remote] = []
  @Published var later: [Remote] = []
  @Published var upcoming: Appointment?
  @Published var todayEvents: [Appointment] = []
  @Published var connecting = false
  @Published var loading = false
  @Published var destination = ""
  @Published var lists: [ReminderChoice] = []
  @Published var picked: String?
  @Published var inboxEntry = false
  var defaultList: String {
    state.reminders && reminderAccess
      ? events.defaultCalendarForNewReminders()?.calendarIdentifier ?? "" : ""
  }
  func beginEntry(inbox: Bool = false) {
    guard !editing else { return }
    inboxEntry = inbox
    destination = state.preferredList ?? defaultList
    editing = true
  }
  func chooseList(_ id: String) {
    if save({ $0.preferredList = id.isEmpty ? nil : id }) { destination = id }
  }
  @Published var previous: [Todo]?
  let bindings: GlobalBindings
  @Published var focusTicket = 0
  var choosing = false
  var expand: () -> Void = {}
  let desk = Desk()
  var close: () -> Void = {}
  /// Called when a running segment reaches its end: (ended, next, end time).
  var finished: (Phase, Phase, Date) -> Void = { _, _, _ in }
  var runningChanged: () -> Void = {}
  let file: URL
  private var broken = false
  private let events = EKEventStore()
  private var revision = 0

  init(file: URL) {
    self.file = file
    bindings = GlobalBindings(folder: file.deletingLastPathComponent())
    do {
      if FileManager.default.fileExists(atPath: file.path) {
        state = try JSONDecoder().decode(State.self, from: Data(contentsOf: file))
      } else {
        state = State()
      }
    } catch {
      state = State()
      broken = true
      message = "저장 파일을 읽을 수 없어 변경을 중단했습니다."
    }
  }
  @discardableResult func save(_ change: (inout State) -> Void) -> Bool {
    guard !broken else {
      message = "기존 파일을 보호하기 위해 저장을 중단했습니다."
      return false
    }
    var copy = state
    change(&copy)
    do {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      try JSONEncoder().encode(copy).write(to: file, options: .atomic)
      let changed = (state.deadline == nil) != (copy.deadline == nil)
      state = copy
      if changed { runningChanged() }
      return true
    } catch {
      message = "저장하지 못했습니다. 폴더 권한과 여유 공간을 확인하세요."
      return false
    }
  }
  var visible: [Todo] {
    state.todos.filter { t in
      t.isToday(now) && (t.done.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? true)
    }
  }
  func add() {
    let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else {
      message = "할 일 내용을 입력하세요."
      return
    }
    if !destination.isEmpty {
      guard saveReminder(name, due: inboxEntry ? nil : Date(), list: destination) != nil else {
        return
      }
    } else {
      let old = state.todos
      var plan: Plan?
      if inboxEntry {
        var p = Plan()
        p.set(.inbox)
        plan = p
      }
      guard
        save({ st in
          st.todos.insert(Todo(name: name, plan: plan), at: 0)
        })
      else { return }
      previous = old
    }
    draft = ""
    editing = false
    message = ""
    inboxEntry = false
  }
  /// Saves a new reminder (nil list = the Reminders default list, which syncs via iCloud). Returns its identifier.
  func saveReminder(
    _ name: String, notes: String = "", due: Date?, period: Period = .none, list id: String?
  ) -> String? {
    guard state.reminders, reminderAccess,
      let list = id.map({ events.calendar(withIdentifier: $0) })
        ?? events.defaultCalendarForNewReminders(),
      list.allowsContentModifications
    else {
      message = "저장 목록을 다시 선택하세요."
      return nil
    }
    let r = EKReminder(eventStore: events)
    r.title = name
    r.calendar = list
    if !notes.isEmpty { r.notes = notes }
    r.dueDateComponents = due.map {
      Calendar.current.dateComponents([.year, .month, .day], from: $0)
    }
    if let f = period.frequency {
      r.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: f, interval: 1, end: nil))
    }
    do {
      try events.save(r, commit: true)
      previous = nil
      refresh()
      return r.calendarItemIdentifier
    } catch {
      message = "미리 알림에 저장하지 못했습니다."
      return nil
    }
  }
  var open: [Remote] { remote.filter { !$0.done } + inbox + later }
  func tags(_ id: String) -> [String] { state.remoteTags?[id] ?? [] }
  // shortcut: tags are keyed by calendarItemIdentifier, which iCloud can reissue after a full resync; tags then drop off.
  func toggleTag(_ tag: String, on id: String) {
    save { s in
      var all = s.remoteTags ?? [:]
      let v = Remote.toggled(tag, in: all[id] ?? [])
      all[id] = v.isEmpty ? nil : v
      s.remoteTags = all
    }
  }
  func undo() {
    if let old = previous, save({ $0.todos = old }) { previous = nil }
  }
  var left: Int {
    state.deadline.map { max(0, Int(ceil($0.timeIntervalSince(now)))) } ?? state.seconds
  }
  func tick(_ date: Date = Date()) {
    let old = now
    now = date
    if let until = state.deadline, date >= until {
      advance(at: until, completed: true)
    }
    if !Calendar.current.isDate(old, inSameDayAs: date) {
      previous = nil
      refresh()
    }
  }
  func startPause() {
    let wasRunning = state.deadline != nil
    tick()
    if wasRunning && state.deadline == nil { return }
    if wasRunning {
      let paused = left
      save {
        $0.deadline = nil
        $0.seconds = paused
      }
    } else {
      let end = now.addingTimeInterval(TimeInterval(left > 0 ? left : phase.length))
      save { $0.deadline = end }
    }
  }
  func reset() {
    let n = phase.length
    save {
      $0.deadline = nil
      $0.seconds = n
    }
  }
  func back() {
    if screen == .hotkeys {
      screen = .preferences
      return
    }
    if !query.isEmpty {
      query = ""
      return
    }
    if screen != .day {
      screen = .day
      return
    }
    if editing {
      editing = false
      draft = ""
      inboxEntry = false
      return
    }
    close()
  }
  func chooseFolder() {
    choosing = true
    defer { choosing = false }
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.canChooseFiles = false
    p.allowsMultipleSelection = true
    p.prompt = "즐겨찾기에 추가"
    guard p.runModal() == .OK else { return }
    save { copy in
      for url in p.urls where !copy.folders.contains(url) { copy.folders.append(url) }
    }
  }
  func openFolder(_ url: URL) {
    guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
      NSWorkspace.shared.open(url)
    else {
      message = "폴더를 찾을 수 없습니다. 위치를 다시 지정하세요."
      return
    }
    close()
  }
  var calendarAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
  var reminderAccess: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
  func connect(calendar: Bool) {
    guard !connecting else { return }
    if calendar ? state.calendars : state.reminders {
      save { if calendar { $0.calendars = false } else { $0.reminders = false } }
      refresh()
      return
    }
    connecting = true
    Task {
      defer { connecting = false }
      do {
        let ok: Bool
        if calendar {
          ok = try await events.requestFullAccessToEvents()
        } else {
          ok = try await events.requestFullAccessToReminders()
        }
        if ok {
          save { if calendar { $0.calendars = true } else { $0.reminders = true } }
          message = ""
          refresh()
        } else {
          message = "접근이 꺼져 있습니다. 시스템 설정의 개인정보 보호 및 보안에서 확인하세요."
        }
      } catch { message = "연결하지 못했습니다. 이 Mac의 할 일은 계속 쓸 수 있습니다." }
    }
  }
  func refresh() {
    revision += 1
    let version = revision
    let base = Date()
    let cal = Calendar.current
    let start = cal.startOfDay(for: base)
    let end = cal.date(byAdding: .day, value: 1, to: start)!
    upcoming = nil
    todayEvents = []
    if state.calendars && calendarAccess {
      let cap = cal.date(byAdding: .day, value: 7, to: base)!
      let p = events.predicateForEvents(withStart: start, end: cap, calendars: nil)
      let fetched = events.events(matching: p).filter { $0.status != .canceled }
      let fmt = DateFormatter()
      fmt.locale = Locale(identifier: "ko_KR")
      func appointment(_ e: EKEvent) -> Appointment {
        fmt.dateFormat = "M/d "
        let prefix = cal.isDate(e.startDate, inSameDayAs: base) ? "" : fmt.string(from: e.startDate)
        fmt.dateFormat = "HH:mm"
        let when =
          e.isAllDay ? "종일" : fmt.string(from: e.startDate) + " ~ " + fmt.string(from: e.endDate)
        return Appointment(
          name: e.title ?? "제목 없음", time: prefix + when, place: e.location ?? "",
          start: e.startDate, end: e.endDate)
      }
      // Panel card: next event, skipping all-day events that have already started.
      if let e = fetched.filter({ $0.endDate > base && !($0.isAllDay && $0.startDate < end) }).min(
        by: { $0.startDate < $1.startDate })
      {
        upcoming = appointment(e)
      }
      todayEvents = Appointment.today(fetched.map(appointment), on: base, cal)
    }
    guard state.reminders && reminderAccess else {
      lists = []
      remote = []
      inbox = []
      later = []
      loading = false
      return
    }
    lists = events.calendars(for: .reminder).filter { $0.allowsContentModifications }.map {
      ReminderChoice(
        id: $0.calendarIdentifier, label: $0.source.title + " · " + $0.title, name: $0.title)
    }
    loading = true
    // nil...nil also returns undated reminders; Remote.split keeps the 오늘 list unchanged.
    let due = events.predicateForIncompleteReminders(
      withDueDateStarting: nil, ending: nil, calendars: nil)
    let done = events.predicateForCompletedReminders(
      withCompletionDateStarting: start, ending: base, calendars: nil)
    Task {
      var rows = [Remote]()
      for p in [due, done] {
        let batch: [Remote]? = await withCheckedContinuation { continuation in
          events.fetchReminders(matching: p) { items in
            continuation.resume(
              returning: items?.map {
                Remote(
                  id: $0.calendarItemIdentifier, name: $0.title ?? "제목 없음", done: $0.isCompleted,
                  due: $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                  list: $0.calendar.title, listID: $0.calendar.calendarIdentifier,
                  repeats: $0.recurrenceRules?.first.map {
                    Remote.repeatLabel($0.frequency.rawValue, interval: $0.interval)
                  } ?? "")
              })
          }
        }
        if version != revision { return }
        guard let batch else {
          loading = false
          remote = []
          inbox = []
          later = []
          message = "미리 알림을 읽지 못했습니다."
          return
        }
        rows += batch
      }
      var seen = Set<String>()
      (remote, inbox, later) = Remote.split(
        rows.filter { seen.insert($0.id).inserted }, before: end)
      loading = false
    }
  }
  func toggleRemote(_ item: Remote) {
    guard state.reminders && reminderAccess,
      let r = events.calendarItem(withIdentifier: item.id) as? EKReminder,
      r.calendar.allowsContentModifications, r.isCompleted == item.done, r.title == item.name
    else {
      message = "목록이 바뀌었거나 쓰기 권한이 없습니다."
      refresh()
      return
    }
    r.isCompleted.toggle()
    do {
      try events.save(r, commit: true)
      previous = nil
    } catch {
      r.reset()
      message = "미리 알림 변경을 저장하지 못했습니다."
    }
    refresh()
  }
}

extension Period {
  var frequency: EKRecurrenceFrequency? {
    switch self {
    case .daily: .daily
    case .weekly: .weekly
    case .monthly: .monthly
    case .yearly: .yearly
    case .none: nil
    }
  }
}
