import Foundation

struct Remote: Identifiable {
  let id: String
  let name: String
  let done: Bool
  var due: Date? = nil
  var list: String = ""
  var listID: String = ""
  var repeats: String = ""
}
extension Remote {
  /// 오늘: done today or due before `end`. 수집함: open and undated. 예정: open and due on/after `end`, earliest first.
  static func repeatLabel(_ frequency: Int, interval: Int) -> String {
    let unit = ["일", "주", "개월", "년"][min(max(frequency, 0), 3)]
    return interval > 1
      ? "\(interval)\(unit)마다" : ["매일", "매주", "매월", "매년"][min(max(frequency, 0), 3)]
  }
  /// Toggles one app-side tag; input is cut to its first token the same way Plan.tagList splits.
  static func toggled(_ tag: String, in tags: [String]) -> [String] {
    guard let t = tag.split(whereSeparator: { ",，# \n".contains($0) }).first.map(String.init) else {
      return tags
    }
    return tags.contains(t) ? tags.filter { $0 != t } : tags + [t]
  }
  /// Whether a new app todo can become a reminder, and its due date. Anytime/someday have no Reminders equivalent;
  /// recurring reminders need a due date.
  static func syncTarget(_ w: When, start: Date?, due: Date?, repeats: Bool, now: Date) -> (
    sync: Bool, due: Date?
  ) {
    let d: Date?
    switch w {
    case .inbox: d = due
    case .today, .evening: d = due ?? now
    case .dated: d = due ?? start
    case .anytime, .someday: return (false, nil)
    }
    return (d != nil || !repeats, d)
  }
  static func split(_ rows: [Remote], before end: Date) -> (
    today: [Remote], inbox: [Remote], later: [Remote]
  ) {
    (
      rows.filter { $0.done || ($0.due.map { $0 < end } ?? false) },
      rows.filter { !$0.done && $0.due == nil },
      rows.filter { !$0.done && ($0.due.map { $0 >= end } ?? false) }.sorted { $0.due! < $1.due! }
    )
  }
}
enum When: String, Codable, CaseIterable {
  case inbox = "수집함"
  case today = "오늘"
  case evening = "오늘 저녁"
  case dated = "시작일"
  case anytime = "언제든지"
  case someday = "언젠가"
}
struct Appointment {
  let name: String
  let time: String
  let place: String
  var start = Date.distantPast
  var end = Date.distantPast
  /// True when the event overlaps the calendar day of `date` (all-day events end at the next midnight).
  func occurs(on date: Date, _ cal: Calendar = .current) -> Bool {
    let day = cal.startOfDay(for: date)
    guard let next = cal.date(byAdding: .day, value: 1, to: day) else { return false }
    return start < next && end > day
  }
  /// Events overlapping the day of `date`, earliest first (all-day before timed at the same start).
  static func today(_ items: [Appointment], on date: Date, _ cal: Calendar = .current)
    -> [Appointment]
  {
    items.filter { $0.occurs(on: date, cal) }.sorted { $0.start < $1.start }
  }
}
