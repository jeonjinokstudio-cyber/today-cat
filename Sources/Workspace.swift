import SwiftUI

enum Tone {
  static let ink = Color(red: 0.149, green: 0.161, blue: 0.212)
  static let dim = Color(red: 0.38, green: 0.396, blue: 0.459)
  static let tint = Color(red: 0.282, green: 0.365, blue: 0.706)
  static let rail = Color(red: 0.953, green: 0.957, blue: 0.969)
  static let night = Color(red: 0.129, green: 0.137, blue: 0.161)
}
struct Workspace: View {
  @ObservedObject var m: Model
  @ObservedObject var d: Desk
  @Environment(\.colorScheme) private var system
  @FocusState private var searchFocused: Bool
  var light: Bool { m.state.light ?? (system == .light) }
  var paper: Color { light ? .white : Tone.night }
  var ink: Color { light ? Tone.ink : .white }
  var muted: Color { light ? Tone.dim : Color(white: 0.76) }
  var accent: Color { light ? Tone.tint : Color(red: 0.68, green: 0.75, blue: 1) }
  var current: Place? { m.place(d.place) }
  var today: Bool { d.place == nil && d.list == nil && !d.searching && d.shelf == .today }
  var listName: String? { d.list.flatMap { id in m.lists.first { $0.id == id }?.name } }
  var linked: [Remote] {
    let all: [Remote] =
      d.searching
      ? m.open.filter { d.search.isEmpty || $0.name.localizedCaseInsensitiveContains(d.search) }
      : d.list.map { id in m.open.filter { $0.listID == id } }
        ?? (d.place != nil ? [] : d.shelf == .inbox ? m.inbox : d.shelf == .upcoming ? m.later : [])
    return d.tag.isEmpty ? all : all.filter { m.tags($0.id).contains(d.tag) }
  }
  var title: String { d.searching ? "검색" : current?.title ?? listName ?? d.shelf.rawValue }
  var body: some View {
    HStack(spacing: 0) {
      if d.sidebar {
        sidebar.frame(width: 222).background(light ? Tone.rail : Color(white: 0.14))
        Divider()
      }
      VStack(spacing: 0) {
        top
        list
        if !m.message.isEmpty {
          HStack {
            Text(m.message).foregroundStyle(.red)
            Spacer()
            Button("닫기") { m.message = "" }
          }.padding(12)
        }
        bottom
      }.background(paper)
    }
    .font(.system(size: 14)).buttonStyle(.plain).foregroundStyle(ink).tint(accent)
    .frame(minWidth: 810, minHeight: 570)
    .environment(\.colorScheme, light ? .light : .dark)
    .sheet(item: $d.editPlace) { p in PlaceEditor(m: m, p: p) }
    .onChange(of: d.searching) { _, value in searchFocused = value }
    .onChange(of: d.focus) { _, _ in if d.searching && d.draft == nil { searchFocused = true } }
  }
  func tool(_ image: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: image).frame(width: 28, height: 28).contentShape(Rectangle())
    }.foregroundStyle(muted).accessibilityLabel(help).help(help)
  }
  var top: some View {
    HStack(spacing: 8) {
      tool("sidebar.left", "사이드바 전환") { d.sidebar.toggle() }
      Spacer()
      Button {
        m.newTodo(quick: true)
      } label: {
        Label("빠른 입력", systemImage: "plus.square")
      }.foregroundStyle(muted).help("수집함에 빠른 입력 (⌥⌘Space)")
      if d.searching {
        TextField("모든 할 일 검색", text: $d.search).textFieldStyle(.roundedBorder).focused(
          $searchFocused
        ).frame(maxWidth: 210)
        tool("xmark.circle", "검색 닫기") {
          d.searching = false
          d.search = ""
        }
      } else {
        tool("magnifyingglass", "검색 (⌘F)") { d.searching = true }
      }
      tool(light ? "moon" : "sun.max", "화면 모드 전환") {
        let l = !light
        m.save { $0.light = l }
      }
    }.padding(.horizontal, 17).frame(height: 46).disabled(d.draft != nil)
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 2) {
          ForEach(Shelf.allCases, id: \.self) { s in
            if s == .today || s == .log { Color.clear.frame(height: 9) }
            let selected = !d.searching && d.place == nil && d.list == nil && d.shelf == s
            Button {
              d.go(s)
            } label: {
              HStack(spacing: 9) {
                Image(systemName: s.icon).font(.system(size: 16)).foregroundStyle(s.color).frame(
                  width: 20)
                Text(s.rawValue).fontWeight(selected ? .semibold : .regular)
                Spacer()
                let n =
                  m.state.todos.filter { $0.belongs(s, m.now) }.count
                  + (s == .inbox ? m.inbox.count : s == .upcoming ? m.later.count : 0)
                if n > 0 && (s == .today || s == .inbox || s == .upcoming) {
                  Text("\(n)").font(.system(size: 12)).foregroundStyle(muted)
                }
              }.padding(.horizontal, 10).frame(height: 31).background(
                selected ? accent.opacity(0.135) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7)
              ).contentShape(Rectangle())
            }
            .dropDestination(for: String.self) { items, _ in drop(items, on: s) }
          }
          Divider().padding(.vertical, 14)
          ForEach(m.lists) { l in
            let selected = !d.searching && d.list == l.id
            Button {
              d.go()
              d.list = l.id
            } label: {
              HStack(spacing: 9) {
                Image(systemName: "list.bullet").foregroundStyle(accent).frame(width: 20)
                Text(l.name).lineLimit(1).fontWeight(selected ? .semibold : .regular)
                Spacer()
                let n = m.open.filter { $0.listID == l.id }.count
                if n > 0 { Text("\(n)").font(.system(size: 12)).foregroundStyle(muted) }
              }.padding(.horizontal, 10).frame(height: 31).background(
                selected ? accent.opacity(0.135) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7)
              ).contentShape(Rectangle())
            }.help(l.label)
          }
          if !m.lists.isEmpty { Divider().padding(.vertical, 14) }
          ForEach(m.places.filter { $0.kind == .project && $0.parent == nil }) { p in location(p) }
          ForEach(m.places.filter { $0.kind == .area }) { area in
            location(area).padding(.top, 7)
            if !d.collapsed.contains(area.id) {
              ForEach(m.places.filter { $0.parent == area.id }) { p in
                location(p).padding(.leading, 12)
              }
            }
          }
          if !m.allTags.isEmpty {
            Divider().padding(.vertical, 12)
            Button {
              d.sidebarTags.toggle()
            } label: {
              Label("태그", systemImage: d.sidebarTags ? "chevron.down" : "chevron.right").fontWeight(
                .medium
              ).foregroundStyle(muted)
            }.padding(.leading, 10)
            if d.sidebarTags {
              ForEach(m.allTags, id: \.self) { tag in
                Button {
                  d.go()
                  d.searching = true
                  d.tag = tag
                } label: {
                  Label(tag, systemImage: "tag").lineLimit(1)
                }.padding(.leading, 22).padding(.vertical, 5)
              }
            }
          }
        }.padding(.horizontal, 12).padding(.top, 42)
      }
      Menu {
        ForEach(Kind.allCases, id: \.self) { k in Button("새 " + k.rawValue) { m.organize(k) } }
      } label: {
        Label("새 목록", systemImage: "plus.circle").frame(maxWidth: .infinity, alignment: .leading)
      }
      .menuStyle(.borderlessButton).padding(.horizontal, 20).frame(height: 52)
    }.disabled(d.draft != nil)
  }
  func location(_ p: Place) -> some View {
    HStack(spacing: 5) {
      if p.kind == .area {
        Button {
          if !d.collapsed.insert(p.id).inserted { d.collapsed.remove(p.id) }
        } label: {
          Image(systemName: d.collapsed.contains(p.id) ? "chevron.right" : "chevron.down").font(
            .caption
          ).frame(width: 17, height: 24)
        }
      }
      Button {
        d.go(place: p.id)
      } label: {
        HStack(spacing: 8) {
          if p.kind == .project { progress(p, 17) }
          Text(p.title).lineLimit(1).fontWeight(p.kind == .area ? .semibold : .regular)
          Spacer()
        }.contentShape(Rectangle())
      }
    }.padding(.horizontal, 10).frame(height: 31).background(
      d.place == p.id && !d.searching ? accent.opacity(0.135) : Color.clear,
      in: RoundedRectangle(cornerRadius: 7)
    )
    .contextMenu {
      Button("이름과 위치 편집") { d.editPlace = p }
      if p.kind == .project {
        Button("새 섹션") {
          d.go(place: p.id)
          m.organize(.heading)
        }
      }
    }
    .dropDestination(for: String.self) { items, _ in
      guard let t = dragged(items) else { return false }
      m.change(t) {
        $0.place = p.id
        if $0.when == .inbox { $0.set(.anytime) }
      }
      return true
    }
  }
  func progress(_ p: Place, _ size: CGFloat) -> some View {
    let tasks = m.state.todos.filter { $0.p.removed == nil && m.contains($0, in: p.id) }
    let frac = Double(tasks.filter { $0.done != nil }.count) / Double(max(tasks.count, 1))
    return ZStack {
      Circle().stroke(accent, lineWidth: 1.5)
      Circle().trim(from: 0, to: frac).stroke(accent, lineWidth: size * 0.38).padding(size * 0.28)
        .rotationEffect(.degrees(-90))
    }.frame(width: size, height: size).padding(1).accessibilityLabel("진행률 \(Int(frac*100))퍼센트")
  }
  func dragged(_ list: [String]) -> Todo? {
    guard let v = list.first, v.hasPrefix("TodayCat:"),
      let id = UUID(uuidString: String(v.dropFirst(9)))
    else { return nil }
    return m.state.todos.first { $0.id == id }
  }
  func drop(_ list: [String], on s: Shelf) -> Bool {
    guard let t = dragged(list) else { return false }
    if s == .log {
      if t.done == nil { m.toggle(t.id) }
    } else if s == .trash {
      m.change(t) { $0.removed = Date() }
    } else {
      var v = t
      var p = t.p
      v.done = nil
      p.removed = nil
      p.set(
        s == .today
          ? .today
          : s == .upcoming ? .dated : s == .inbox ? .inbox : s == .someday ? .someday : .anytime)
      v.plan = p
      _ = m.put(v)
    }
    return true
  }
  var header: some View {
    HStack(spacing: 12) {
      if let p = current, !d.searching {
        progress(p, 24)
      } else {
        Image(
          systemName: d.searching ? "magnifyingglass" : d.list != nil ? "list.bullet" : d.shelf.icon
        ).foregroundStyle(d.searching || d.list != nil ? accent : d.shelf.color).font(
          .system(size: 25))
      }
      Text(title).font(.system(size: 26, weight: .bold)).lineLimit(2)
      if let p = current, !d.searching { tool("pencil", "편집") { d.editPlace = p } }
      Spacer()
      Menu {
        Button("태그 모두 보기") { d.tag = "" }
        ForEach(m.allTags, id: \.self) { tag in Button(tag) { d.tag = tag } }
      } label: {
        Image(systemName: "tag").foregroundStyle(d.tag.isEmpty ? muted : accent)
      }.menuStyle(.borderlessButton).fixedSize()
      Menu {
        ForEach(Ordering.allCases, id: \.self) { order in
          Button {
            m.save { $0.ordering = order }
          } label: {
            if order == (m.state.ordering ?? .manual) {
              Label(order.rawValue, systemImage: "checkmark")
            } else {
              Text(order.rawValue)
            }
          }
        }
      } label: {
        Image(systemName: "arrow.up.arrow.down").foregroundStyle(muted)
      }.menuStyle(.borderlessButton).fixedSize().help("정렬")
    }.padding(.bottom, 21).disabled(d.draft != nil)
  }
  var list: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          header.id("top")
          if !d.tag.isEmpty {
            Button("#\(d.tag)    ×") { d.tag = "" }.foregroundStyle(accent).padding(.bottom, 14)
              .disabled(d.draft != nil)
          }
          let events = today ? Appointment.today(m.todayEvents, on: m.now) : []
          if !events.isEmpty {
            VStack(spacing: 8) {
              ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                HStack {
                  Text(e.time).foregroundStyle(accent)
                  Text(e.name).lineLimit(1)
                  Spacer()
                }.padding(12).background(
                  Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
              }
            }.padding(.bottom, 16)
          }
          let rows = m.rows
          if let draft = d.draft, !rows.contains(where: { $0.id == draft.id }) { editor(draft) }
          if rows.isEmpty && linked.isEmpty && d.draft == nil && current?.kind != .project {
            VStack(spacing: 13) {
              Image(systemName: d.searching ? "magnifyingglass" : d.shelf.icon).font(
                .system(size: 38)
              ).foregroundStyle(muted.opacity(0.55))
              Text(
                d.searching
                  ? "검색 결과가 없습니다."
                  : d.shelf == .log && current == nil
                    ? "완료한 할 일이 여기에 남습니다."
                    : d.shelf == .trash && current == nil ? "휴지통이 비어 있습니다." : "아직 할 일이 없습니다."
              ).foregroundStyle(muted)
              if !d.searching && (current != nil || (d.shelf != .log && d.shelf != .trash)) {
                Button("할 일 추가") { m.newTodo() }.foregroundStyle(accent)
              }
            }.frame(maxWidth: .infinity).padding(.top, 96)
          }
          sections(rows)
          if !linked.isEmpty
            && (d.searching || d.list != nil || (d.place == nil && d.shelf == .inbox))
          {
            if d.list == nil { heading("미리 알림", icon: "list.bullet") }
            reminders(linked)
          }
        }.frame(maxWidth: 700, alignment: .leading).padding(.horizontal, 46).padding(.top, 24)
          .padding(.bottom, 40).frame(maxWidth: .infinity)
      }
      .onChange(of: d.focus) { _, _ in
        DispatchQueue.main.async { if let id = d.draft?.id { proxy.scrollTo(id) } }
      }
      .onChange(of: d.selected) { _, id in if let id, d.draft == nil { proxy.scrollTo(id) } }
      .onChange(of: title) { _, _ in proxy.scrollTo("top", anchor: .top) }
    }
  }
  @ViewBuilder func sections(_ rows: [Todo]) -> some View {
    if today {
      entries(rows.filter { !$0.isEvening })
      let evening = rows.filter { $0.isEvening }
      if !evening.isEmpty {
        heading("오늘 저녁", icon: "moon.fill")
        entries(evening)
      }
    } else if let p = current, p.kind == .project, !d.searching {
      entries(rows.filter { $0.p.place == p.id })
      ForEach(m.places.filter { $0.parent == p.id }) { h in
        HStack {
          Text(h.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(accent)
          Spacer()
          tool("pencil", "섹션 편집") { d.editPlace = h }
          tool("plus", "섹션에 추가") { m.newTodo(heading: h.id) }
        }.padding(.top, 16).disabled(d.draft != nil)
        Divider().padding(.bottom, 6)
        entries(rows.filter { $0.p.place == h.id })
      }
    } else if !d.searching && d.place == nil && d.list == nil
      && (d.shelf == .upcoming || d.shelf == .log)
    {
      let byDay = Dictionary(grouping: rows) { t in
        Calendar.current.startOfDay(
          for: (d.shelf == .log ? t.done : t.upcomingDate(m.now)) ?? m.now)
      }
      let remoteDay = Dictionary(grouping: linked) {
        Calendar.current.startOfDay(for: $0.due ?? m.now)
      }
      ForEach(
        Set(byDay.keys).union(remoteDay.keys).sorted(by: d.shelf == .log ? (>) : (<)), id: \.self
      ) { day in
        heading(
          day.formatted(.dateTime.month().day().weekday().locale(Locale(identifier: "ko_KR"))),
          icon: nil)
        entries(byDay[day] ?? [])
        reminders(remoteDay[day] ?? [])
      }
    } else {
      entries(rows)
    }
  }
  func reminders(_ list: [Remote]) -> some View {
    ForEach(list) { t in
      let tags = m.tags(t.id)
      TaskRow(
        name: t.name, done: t.done, remote: true, muted: muted, accent: accent,
        note: ([t.repeats] + tags.map { "#" + $0 }).filter { !$0.isEmpty }.joined(separator: "  ")
      ) { m.toggleRemote(t) }
      .disabled(m.loading || d.draft != nil).help(t.list)
      .contextMenu {
        ForEach(m.allTags, id: \.self) { tag in
          Button {
            m.toggleTag(tag, on: t.id)
          } label: {
            if tags.contains(tag) { Label(tag, systemImage: "checkmark") } else { Text(tag) }
          }
        }
        Button("새 태그…") { if let tag = askTag() { m.toggleTag(tag, on: t.id) } }
      }
    }
  }
  func askTag() -> String? {
    let a = NSAlert()
    a.messageText = "새 태그"
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
    a.accessoryView = field
    a.addButton(withTitle: "추가")
    a.addButton(withTitle: "취소")
    a.window.initialFirstResponder = field
    return a.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
  }
  func heading(_ title: String, icon: String?) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        if let icon { Image(systemName: icon).foregroundStyle(accent) }
        Text(title).font(.system(size: 15, weight: .semibold))
      }
      Divider()
    }.padding(.top, 23).padding(.bottom, 6)
  }
  func editor(_ t: Todo) -> some View {
    ItemEditor(m: m, d: d, t: t).id(t.id).padding(.vertical, 8)
  }
  func entries(_ rows: [Todo]) -> some View {
    ForEach(rows) { t in
      if d.draft?.id == t.id {
        editor(t)
      } else {
        ItemRow(m: m, d: d, t: t, muted: muted, accent: accent).id(t.id)
          .disabled(d.draft != nil).draggable("TodayCat:" + t.id.uuidString)
      }
    }
  }
  var bottom: some View {
    HStack(spacing: 12) {
      Button {
        m.newTodo()
      } label: {
        Label("새 할 일", systemImage: "plus")
      }.foregroundStyle(accent).help("⌘N")
      if current?.kind == .project { tool("text.badge.plus", "새 섹션") { m.organize(.heading) } }
      if m.previous != nil { tool("arrow.uturn.backward", "되돌리기") { m.undo() } }
      Spacer()
      if let chosen = m.state.todos.first(where: { $0.id == m.state.focusItem }) {
        Text(chosen.name).font(.caption).lineLimit(1).foregroundStyle(muted)
      }
      Button {
        m.startPause()
      } label: {
        Label(
          String(format: "%@  %02d:%02d", m.phase.rawValue, m.left / 60, m.left % 60),
          systemImage: m.state.deadline == nil ? "play.fill" : "pause.fill"
        ).monospacedDigit()
      }.foregroundStyle(accent).fixedSize()
      tool("forward.end", "현재 구간 건너뛰기") { m.skip() }
    }.frame(height: 52).padding(.horizontal, 24).overlay(alignment: .top) { Divider() }.disabled(
      d.draft != nil)
  }
}
