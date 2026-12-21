import SwiftUI

enum Phase: String, Codable {
  case focus = "집중"
  case short = "짧은 휴식"
  case long = "긴 휴식"
  var length: Int {
    if let t = Phase.trial { return self == .focus ? t : max(3, t / 2) }
    return self == .focus ? 1500 : self == .short ? 300 : 900
  }
  /// Short segments for hands-on testing only: set TODAYCAT_TRIAL_SECONDS when launching. Never set in normal use.
  #if TESTING
    static let trial: Int? = ProcessInfo.processInfo.environment["TODAYCAT_TRIAL_SECONDS"].flatMap(
      Int.init
    ).map { max(3, $0) }
  #else
    static let trial: Int? = nil
  #endif
}
struct FocusRecord: Codable, Equatable {
  var end: Date
  var todo: UUID?
}
@MainActor extension Model {
  var phase: Phase { state.phase ?? .focus }
  var records: [FocusRecord] {
    (state.log ?? []).filter { Calendar.current.isDate($0.end, inSameDayAs: now) }
  }
  var cycle: Int { state.cycle ?? 0 }
  func advance(at date: Date, completed: Bool) {
    let current = phase
    let count = cycle + (completed && current == .focus ? 1 : 0)
    let next: Phase = current == .focus ? (count >= 4 ? .long : .short) : .focus
    let ok = save { s in
      if current == .focus && completed {
        var list = s.log ?? []
        list.append(FocusRecord(end: date, todo: s.focusItem))
        s.log = list
      }
      s.phase = next
      s.seconds = next.length
      s.deadline = nil
      s.cycle = next == .long ? 0 : count
    }
    if ok && completed { finished(current, next, date) }
  }
  func skip() {
    let running = state.deadline
    tick()
    if running != nil && state.deadline == nil { return }
    advance(at: now, completed: false)
  }
}
struct SessionView: View {
  @ObservedObject var m: Model
  let accent: Color
  let muted: Color
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Button {
            m.screen = .day
          } label: {
            Image(systemName: "chevron.left").frame(width: 30, height: 30)
          }
          Text("집중과 휴식").font(.system(size: 20, weight: .bold))
        }
        Divider()
        HStack {
          Text(m.phase.rawValue).font(.headline)
          Spacer()
          Text(String(format: "%02d:%02d", m.left / 60, m.left % 60)).font(
            .system(size: 28, weight: .medium)
          ).monospacedDigit()
        }
        ProgressView(value: Double(m.left), total: Double(m.phase.length))
        HStack(spacing: 16) {
          Button(m.state.deadline == nil ? (m.left == m.phase.length ? "시작" : "계속") : "일시정지") {
            m.startPause()
          }.foregroundStyle(accent)
          Button("초기화") { m.reset() }
          Spacer()
          Button("건너뛰기") { m.skip() }
        }
        ReturnEditor(m: m, accent: accent)
        Picker(
          "할 일",
          selection: Binding<UUID?>(
            get: { m.state.focusItem }, set: { x in m.save { $0.focusItem = x } })
        ) {
          Text("연결 안 함").tag(nil as UUID?)
          ForEach(
            m.state.todos.filter {
              ($0.done == nil && $0.p.removed == nil) || $0.id == m.state.focusItem
            }
          ) { t in Text(t.name).lineLimit(1).tag(Optional(t.id)) }
        }.pickerStyle(.menu).buttonStyle(.automatic)
        Divider()
        Text("오늘 집중  \(m.records.count)회   \(m.records.count*25)분").font(.headline)
        HStack {
          ForEach(0..<4, id: \.self) { i in
            Image(systemName: i < m.cycle ? "checkmark.circle.fill" : "circle").foregroundStyle(
              i < m.cycle ? accent : muted)
          }
          Text("긴 휴식까지 \(m.phase == .long ? 0 : 4-m.cycle)회").font(.system(size: 13))
            .foregroundStyle(muted)
        }
        Text(
          "25분을 채우면 5분 휴식, 4회마다 15분 휴식으로 바뀝니다. 구간이 끝나면 알람이 울리고, 버튼이나 설정한 단축키로 이어갈 수 있습니다. 반응이 없으면 멈춰서 기다립니다. 건너뛴 구간은 기록하지 않습니다."
        ).font(.system(size: 13)).foregroundStyle(muted).fixedSize(
          horizontal: false, vertical: true)
        Spacer()
        Picker(
          "시간 표시",
          selection: Binding(get: { m.state.badge ?? .bar }, set: { x in m.save { $0.badge = x } })
        ) {
          ForEach(Badge.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu).buttonStyle(.automatic)
      }.padding(20)
    }
  }
}
