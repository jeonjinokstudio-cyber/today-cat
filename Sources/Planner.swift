import SwiftUI

enum Shelf: String, CaseIterable, Codable {
  case inbox = "수집함"
  case today = "오늘"
  case upcoming = "예정"
  case anytime = "언제든지"
  case someday = "언젠가"
  case log = "완료 기록"
  case trash = "휴지통"
  var icon: String {
    switch self {
    case .inbox: "tray.fill"
    case .today: "star.fill"
    case .upcoming: "calendar"
    case .anytime: "square.stack.3d.up.fill"
    case .someday: "archivebox.fill"
    case .log: "checkmark.square.fill"
    case .trash: "trash"
    }
  }
  var color: Color {
    switch self {
    case .inbox: .blue
    case .today: .yellow
    case .upcoming: .pink
    case .anytime: .teal
    case .someday: .orange
    case .log: .green
    case .trash: .secondary
    }
  }
}
enum Period: String, Codable, CaseIterable {
  case none = "반복 안 함"
  case daily = "매일"
  case weekly = "매주"
  case monthly = "매월"
  case yearly = "매년"
  var unit: Calendar.Component {
    switch self {
    case .weekly: .weekOfYear
    case .monthly: .month
    case .yearly: .year
    default: .day
    }
  }
}
enum Ordering: String, Codable, CaseIterable {
  case manual = "직접 정렬"
  case title = "제목순"
  case due = "마감순"
  case start = "시작일순"
}
enum Kind: String, Codable, CaseIterable {
  case area = "영역"
  case project = "프로젝트"
  case heading = "섹션"
}
struct Place: Identifiable, Equatable, Codable {
  var id = UUID()
  var title: String
  var kind: Kind
  var parent: UUID?
}
struct Check: Identifiable, Equatable, Codable {
  var id = UUID()
  var name: String
  var checked = false
}
struct Plan: Equatable, Codable {
  var when = When.today
  var start: Date?
  var due: Date?
  var tags = ""
  var notes = ""
  var checks: [Check] = []
  var period = Period.none
  var place: UUID?
  var removed: Date?
  var predecessor: UUID?
  var tagList: [String] { tags.split(whereSeparator: { ",，# \n".contains($0) }).map(String.init) }
  mutating func set(_ w: When, at date: Date = Date()) {
    when = w
    if w == .dated {
      start = start ?? Calendar.current.date(byAdding: .day, value: 1, to: date)
    } else if w == .today || w == .evening {
      start = Calendar.current.startOfDay(for: date)
    } else {
      start = nil
    }
    if w == .inbox { place = nil }
  }
}
extension Todo {
  var p: Plan { plan ?? Plan() }
  var isEvening: Bool {
    p.when == .evening && (p.start == nil || Calendar.current.isDateInToday(p.start!))
  }
  func isToday(_ date: Date) -> Bool {
    if p.removed != nil { return false }
    let day = Calendar.current.startOfDay(for: date)
    if let due = p.due, Calendar.current.startOfDay(for: due) <= day { return true }
    if p.when == .today || p.when == .evening { return true }
    return p.when == .dated
      && (p.start.map { Calendar.current.startOfDay(for: $0) <= day } ?? false)
  }
  func upcomingDate(_ date: Date) -> Date? {
    let day = Calendar.current.startOfDay(for: date)
    return [p.start, p.due].compactMap { $0 }.filter { Calendar.current.startOfDay(for: $0) > day }
      .min()
  }
  func belongs(_ list: Shelf, _ date: Date) -> Bool {
    if list == .trash { return p.removed != nil }
    guard p.removed == nil else { return false }
    if list == .log { return done != nil }
    guard done == nil else { return false }
    switch list {
    case .inbox: return p.when == .inbox
    case .today: return isToday(date)
    case .anytime: return p.when == .anytime || isToday(date)
    case .someday: return p.when == .someday
    case .upcoming: return upcomingDate(date) != nil
    default: return false
    }
  }
}
@MainActor final class Desk: ObservableObject {
  @Published var shelf = Shelf.today
  @Published var place: UUID?
  @Published var list: String?
  @Published var selected: UUID?
  @Published var draft: Todo?
  @Published var editPlace: Place?
  @Published var search = ""
  @Published var searching = false
  @Published var tag = ""
  @Published var collapsed = Set<UUID>()
  @Published var newCheck = ""
  @Published var sidebar = true
  @Published var sidebarTags = false
  @Published var quick = false
  @Published var focus = UUID()
  func go(_ s: Shelf = .today, place: UUID? = nil) {
    shelf = s
    self.place = place
    list = nil
    selected = nil
    searching = false
    search = ""
    tag = ""
  }
  func open(_ t: Todo, quick: Bool = false) {
    newCheck = ""
    draft = t
    selected = t.id
    self.quick = quick
    focus = UUID()
  }
  func cancel() {
    draft = nil
    newCheck = ""
    quick = false
  }
}
@MainActor extension Model {
  var places: [Place] { state.places ?? [] }
  func place(_ id: UUID?) -> Place? { places.first { $0.id == id } }
  func path(_ id: UUID?) -> String {
    var names = [String]()
    var cursor = id
    for _ in 0..<3 {
      guard let p = place(cursor) else { break }
      names.insert(p.title, at: 0)
      cursor = p.parent
    }
    return names.joined(separator: "  ›  ")
  }
  func contains(_ t: Todo, in id: UUID) -> Bool {
    var cursor = t.p.place
    for _ in 0..<3 {
      if cursor == id { return true }
      cursor = place(cursor)?.parent
    }
    return false
  }
  var allTags: [String] {
    Array(
      Set(
        state.todos.filter { $0.p.removed == nil }.flatMap { $0.p.tagList }
          + (state.remoteTags ?? [:]).values.flatMap { $0 })
    ).sorted()
  }
  var rows: [Todo] {
    let d = desk
    var list = state.todos.filter { t in
      if d.list != nil && !d.searching { return false }
      if !d.tag.isEmpty && !t.p.tagList.contains(d.tag) { return false }
      if d.searching {
        if t.p.removed != nil && d.shelf != .trash { return false }
        return d.search.isEmpty
          || ([t.name, t.p.notes, t.p.tags, path(t.p.place)] + t.p.checks.map(\.name)).joined(
            separator: " "
          ).localizedCaseInsensitiveContains(d.search)
      }
      if let id = d.place { return t.done == nil && t.p.removed == nil && contains(t, in: id) }
      return t.belongs(d.shelf, now)
    }
    if !d.searching && d.place == nil {
      switch d.shelf {
      case .log: list.sort { ($0.done ?? .distantPast) > ($1.done ?? .distantPast) }
      case .trash: list.sort { ($0.p.removed ?? .distantPast) > ($1.p.removed ?? .distantPast) }
      case .upcoming:
        list.sort {
          ($0.upcomingDate(now) ?? .distantFuture) < ($1.upcomingDate(now) ?? .distantFuture)
        }
      default: break
      }
    }
    switch state.ordering ?? .manual {
    case .title: list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    case .due: list.sort { ($0.p.due ?? .distantFuture) < ($1.p.due ?? .distantFuture) }
    case .start: list.sort { ($0.p.start ?? .distantFuture) < ($1.p.start ?? .distantFuture) }
    case .manual: break
    }
    return list
  }
  func newTodo(quick: Bool = false, heading: UUID? = nil) {
    guard desk.draft == nil else {
      desk.focus = UUID()
      return
    }
    var p = Plan()
    let s = desk.shelf
    if quick || desk.searching {
      p.set(.inbox)
    } else if let id = heading ?? desk.place {
      p.place = id
      p.set(.anytime)
    } else if desk.list != nil {
      p.set(.inbox)
    } else {
      p.set(
        s == .inbox
          ? .inbox
          : s == .upcoming ? .dated : s == .someday ? .someday : s == .anytime ? .anytime : .today)
    }
    p.tags = desk.tag
    desk.open(Todo(name: "", plan: p), quick: quick)
  }
  func put(_ todo: Todo, duplicate: Bool = false) -> Bool {
    let old = state.todos
    let ok = save { s in
      if !duplicate, let i = s.todos.firstIndex(where: { $0.id == todo.id }) {
        s.todos[i] = todo
      } else {
        s.todos.insert(todo, at: 0)
      }
    }
    if ok { previous = old }
    return ok
  }
  func commit() {
    guard var t = desk.draft else { return }
    t.name = t.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.name.isEmpty else {
      message = "제목을 입력해 주세요."
      return
    }
    var p = t.p
    let extra = desk.newCheck.trimmingCharacters(in: .whitespacesAndNewlines)
    if !extra.isEmpty { p.checks.append(Check(name: extra)) }
    p.checks.removeAll { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    if let start = p.start, let due = p.due,
      Calendar.current.compare(start, to: due, toGranularity: .day) == .orderedDescending
    {
      message = "마감일이 시작일보다 빠릅니다."
      return
    }
    t.plan = p
    // New todos become Apple Reminders (iCloud → iPhone) when they map cleanly; places and checklists stay local.
    let target = Remote.syncTarget(
      p.when, start: p.start, due: p.due, repeats: p.period != .none, now: Date())
    if state.reminders && reminderAccess && target.sync && p.place == nil && p.checks.isEmpty
      && !state.todos.contains(where: { $0.id == t.id })
    {
      guard
        let id = saveReminder(
          t.name, notes: p.notes, due: target.due, period: p.period,
          list: desk.list ?? state.preferredList)
      else { return }
      for tag in p.tagList { toggleTag(tag, on: id) }
      desk.cancel()
      message = ""
      return
    }
    guard put(t) else { return }
    let q = desk.quick
    desk.cancel()
    message = ""
    if q && p.when == .inbox { desk.go(.inbox) }
    desk.selected = t.id
  }
  func change(_ t: Todo, _ f: (inout Plan) -> Void) {
    guard var v = state.todos.first(where: { $0.id == t.id }) else { return }
    var p = v.p
    f(&p)
    v.plan = p
    _ = put(v)
  }
  func toggle(_ id: UUID) {
    guard let i = state.todos.firstIndex(where: { $0.id == id }) else { return }
    let old = state.todos
    let t = old[i]
    let date = Date()
    if save({ s in
      s.todos[i].done = t.done == nil ? date : nil
      if t.done == nil, t.p.period != .none, !old.contains(where: { $0.p.predecessor == id }) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        let base = max(today, t.p.start ?? today)
        guard let next = cal.date(byAdding: t.p.period.unit, value: 1, to: base) else { return }
        var p = t.p
        if let due = p.due {
          let gap = max(0, cal.dateComponents([.day], from: t.p.start ?? today, to: due).day ?? 0)
          p.due = cal.date(byAdding: .day, value: gap, to: next)
        }
        p.when = .dated
        p.start = next
        p.predecessor = id
        p.checks = p.checks.map { Check(name: $0.name) }
        s.todos.insert(Todo(name: t.name, plan: p), at: 0)
      }
    }) {
      previous = old
    }
  }
  func move(_ t: Todo, by delta: Int) {
    let list = rows
    guard let i = list.firstIndex(where: { $0.id == t.id }), list.indices.contains(i + delta),
      let a = state.todos.firstIndex(where: { $0.id == t.id }),
      let b = state.todos.firstIndex(where: { $0.id == list[i + delta].id })
    else { return }
    let old = state.todos
    if save({
      $0.ordering = .manual
      $0.todos.swapAt(a, b)
    }) {
      previous = old
    }
  }
  func organize(_ kind: Kind) {
    let current = place(desk.place)
    var parent: UUID?
    if kind == .project {
      parent =
        current?.kind == .area ? current?.id : current?.kind == .project ? current?.parent : nil
    }
    if kind == .heading {
      parent =
        current?.kind == .project
        ? current?.id
        : current?.kind == .heading ? current?.parent : places.first { $0.kind == .project }?.id
    }
    if kind == .heading && parent == nil {
      message = "먼저 프로젝트를 추가하세요."
      return
    }
    desk.editPlace = Place(title: "", kind: kind, parent: parent)
  }
  func commitPlace(_ place: Place) {
    var p = place
    p.title = p.title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !p.title.isEmpty && (p.kind != .heading || p.parent != nil) else { return }
    var all = places
    if let i = all.firstIndex(where: { $0.id == p.id }) { all[i] = p } else { all.append(p) }
    if save({ $0.places = all }) {
      desk.editPlace = nil
      desk.go(place: p.kind == .heading ? p.parent : p.id)
      if let parent = p.parent { desk.collapsed.remove(parent) }
    }
  }
}
