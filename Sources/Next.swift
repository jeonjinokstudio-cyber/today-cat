import SwiftUI

struct ReminderChoice: Identifiable {
  let id: String
  let label: String
  let name: String
}
struct NextTask: Identifiable {
  let id: String
  let title: String
  let reason: String
  let rank: Int
  let action: () -> Void
}
extension Model {
  var options: [NextTask] {
    var items = [NextTask]()
    func score(_ title: String, _ due: Date?) -> (Int, String) {
      let reply =
        ["전달", "회신", "제출", "보내기", "검수 요청", "답장"].contains { title.contains($0) }
        && !title.contains("대기")
      let urgent =
        due.map { Calendar.current.startOfDay(for: $0) <= Calendar.current.startOfDay(for: now) }
        ?? false
      return (
        (urgent ? 0 : 2) + (reply ? 0 : 1),
        urgent ? "오늘까지 또는 기한이 지난 일" : reply ? "제목에 회신·전달 관련 표현이 있어요" : "오늘 할 일"
      )
    }
    for t in visible where t.done == nil {
      let (rank, why) = score(t.name, t.p.due)
      items.append(
        NextTask(id: t.id.uuidString, title: t.name, reason: why + " · 이 Mac", rank: rank) {
          [weak self] in self?.toggle(t.id)
        })
    }
    for t in remote where !t.done {
      let (rank, why) = score(t.name, t.due)
      items.append(
        NextTask(id: t.id, title: t.name, reason: why + " · " + t.list, rank: rank) { [weak self] in
          self?.toggleRemote(t)
        })
    }
    return items.sorted { $0.rank < $1.rank }
  }
}
extension Panel {
  var listMenu: some View {
    let key = m.editing ? m.destination : (m.state.preferredList ?? "")
    let label = key.isEmpty ? "이 Mac" : m.lists.first { $0.id == key }?.label ?? "목록 다시 선택"
    return HStack {
      Text("새 할 일 저장").foregroundStyle(muted)
      Spacer()
      Menu {
        Button("이 Mac") { m.chooseList("") }
        ForEach(m.lists) { item in Button(item.label) { m.chooseList(item.id) } }
        if !m.state.reminders || !m.reminderAccess {
          Button("미리 알림 연결 설정") { m.screen = .preferences }
        }
      } label: {
        Text(label).lineLimit(1)
      }.frame(maxWidth: 219)
    }.font(.system(size: 13))
  }
  @ViewBuilder var nextCard: some View {
    let choices = m.options
    if let item = choices.first(where: { $0.id == m.picked }) ?? choices.first {
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text("지금 할 일").font(.system(size: 12, weight: .bold))
          Spacer()
          if choices.count > 1 {
            Button("다른 일") {
              m.picked =
                choices[
                  ((choices.firstIndex(where: { $0.id == item.id }) ?? 0) + 1) % choices.count
                ].id
            }
          }
        }.font(.system(size: 12)).foregroundStyle(accent)
        Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
        Text(item.reason).font(.system(size: 12)).foregroundStyle(muted).lineLimit(2)
        HStack {
          if m.phase == .focus && m.state.deadline == nil {
            Button("집중 시작") { m.startPause() }
          }
          Spacer()
          Button("완료", action: item.action).disabled(m.loading)
        }.foregroundStyle(accent).font(.system(size: 14, weight: .semibold))
      }.padding(10).background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
    }
  }
}
