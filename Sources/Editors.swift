import SwiftUI

struct ItemRow: View {
  @ObservedObject var m: Model
  @ObservedObject var d: Desk
  let t: Todo
  let muted: Color
  let accent: Color
  var body: some View {
    HStack(alignment: .center, spacing: 10) {
      Button {
        if t.p.removed != nil { m.change(t) { $0.removed = nil } } else { m.toggle(t.id) }
      } label: {
        Image(
          systemName: t.p.removed != nil
            ? "arrow.uturn.backward.circle" : t.done != nil ? "checkmark.square.fill" : "square"
        )
        .font(.system(size: 16)).foregroundStyle(t.done == nil ? muted.opacity(0.8) : accent)
        .frame(width: 21, height: 27)
      }.help(t.p.removed != nil ? "복구" : t.done == nil ? "완료" : "완료 취소")
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 7) {
          Text(t.name).strikethrough(t.done != nil).lineLimit(2).font(.system(size: 15))
          if !t.p.notes.isEmpty {
            Image(systemName: "doc.text").font(.caption).foregroundStyle(muted)
          }
          if t.p.period != .none {
            Image(systemName: "repeat").font(.caption).foregroundStyle(muted)
          }
          if !t.p.checks.isEmpty {
            Text("\(t.p.checks.filter{$0.checked}.count)/\(t.p.checks.count)").font(.caption)
              .foregroundStyle(muted)
          }
        }
        let detail = [m.path(t.p.place), t.p.tagList.map { "#" + $0 }.joined(separator: " ")].filter
        { !$0.isEmpty }.joined(separator: "   ")
        if !detail.isEmpty {
          Text(detail).lineLimit(1).font(.system(size: 12)).foregroundStyle(muted)
        }
      }
      Spacer(minLength: 2)
      if t.id == m.state.focusItem { Image(systemName: "timer").foregroundStyle(accent) }
      if let date = t.p.due {
        Label(
          date.formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "ko_KR"))),
          systemImage: "flag.fill"
        )
        .font(.system(size: 12)).foregroundStyle(
          Calendar.current.startOfDay(for: date) <= Calendar.current.startOfDay(for: m.now)
            ? Color.red : muted)
      }
      Menu {
        if t.p.removed == nil {
          Button("편집") { d.open(t) }
          Button("집중 타이머에 연결") { m.save { $0.focusItem = t.id } }
          Menu("시작 시점") {
            ForEach(When.allCases, id: \.self) { w in
              Button(w.rawValue) {
                if w == .dated {
                  var v = t
                  var p = t.p
                  p.set(w)
                  v.plan = p
                  d.open(v)
                } else {
                  m.change(t) { $0.set(w) }
                }
              }
            }
          }
          Menu("이동") {
            Button("수집함") { m.change(t) { $0.set(.inbox) } }
            ForEach(m.places) { p in
              Button(m.path(p.id)) {
                m.change(t) {
                  $0.place = p.id
                  if $0.when == .inbox { $0.set(.anytime) }
                }
              }
            }
          }
          Button("복제") {
            var v = t
            v.id = UUID()
            v.done = nil
            v.plan?.predecessor = nil
            _ = m.put(v)
          }
          Divider()
          Button("위로") { m.move(t, by: -1) }
          Button("아래로") { m.move(t, by: 1) }
          Button("휴지통으로 이동", role: .destructive) { m.change(t) { $0.removed = Date() } }
        } else {
          Button("복구") { m.change(t) { $0.removed = nil } }
        }
      } label: {
        Image(systemName: "ellipsis").frame(width: 19, height: 22).foregroundStyle(muted)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("할 일 메뉴")
    }
    .padding(.vertical, 6).padding(.horizontal, 6)
    .background(
      t.id == d.selected ? accent.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 6)
    )
    .contentShape(Rectangle())
    .onTapGesture(count: 2) { if t.p.removed == nil { d.open(t) } }
    .onTapGesture { d.selected = t.id }
  }
}
struct ItemEditor: View {
  @ObservedObject var m: Model
  @ObservedObject var d: Desk
  let t: Todo
  @FocusState private var focus: Bool
  func bind<T>(_ path: WritableKeyPath<Plan, T>) -> Binding<T> {
    Binding(
      get: { (d.draft ?? t).p[keyPath: path] },
      set: { v in
        var p = (d.draft ?? t).p
        p[keyPath: path] = v
        d.draft?.plan = p
      })
  }
  var p: Plan { (d.draft ?? t).p }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if d.quick { Label("빠른 입력", systemImage: "tray").font(.caption).foregroundStyle(.secondary) }
      TextField("할 일 제목", text: Binding(get: { d.draft?.name ?? "" }, set: { d.draft?.name = $0 }))
        .font(.system(size: 17, weight: .semibold)).focused($focus).onSubmit { m.commit() }
      TextField("노트", text: bind(\.notes), axis: .vertical).lineLimit(2...6)
      ForEach(bind(\.checks)) { $c in
        HStack {
          Button {
            c.checked.toggle()
          } label: {
            Image(systemName: c.checked ? "checkmark.circle.fill" : "circle").foregroundStyle(
              Color.accentColor)
          }
          TextField("체크 항목", text: $c.name).strikethrough(c.checked)
          Button {
            d.draft?.plan?.checks.removeAll { $0.id == c.id }
          } label: {
            Image(systemName: "minus.circle").foregroundStyle(.secondary)
          }
        }
      }
      HStack {
        Image(systemName: "plus.circle").foregroundStyle(.secondary)
        TextField("체크 항목 추가", text: $d.newCheck).onSubmit { appendCheck() }
        if !d.newCheck.isEmpty { Button("추가") { appendCheck() }.foregroundStyle(Color.accentColor) }
      }
      Divider()
      HStack {
        Image(systemName: "tag").foregroundStyle(.secondary)
        TextField("태그를 쉼표로 구분", text: bind(\.tags))
        Picker(
          "위치",
          selection: Binding<UUID?>(
            get: { p.place },
            set: { v in
              var a = p
              a.place = v
              if v != nil && a.when == .inbox { a.set(.anytime) }
              d.draft?.plan = a
            })
        ) {
          Text("분류 없음").tag(nil as UUID?)
          ForEach(m.places) { place in Text(m.path(place.id)).tag(Optional(place.id)) }
        }.frame(maxWidth: 235)
      }
      HStack {
        Picker(
          "시작",
          selection: Binding(
            get: { p.when },
            set: { v in
              var a = p
              a.set(v)
              d.draft?.plan = a
            })
        ) {
          ForEach(When.allCases, id: \.self) { w in Text(w.rawValue).tag(w) }
        }.frame(width: 146)
        if p.when == .dated {
          DatePicker(
            "시작일",
            selection: Binding(
              get: { p.start ?? Date() }, set: { v in bind(\.start).wrappedValue = v }),
            displayedComponents: .date
          ).labelsHidden()
        }
        Spacer()
        Picker("반복", selection: bind(\.period)) {
          ForEach(Period.allCases, id: \.self) { v in Text(v.rawValue).tag(v) }
        }.labelsHidden().frame(width: 115)
      }
      HStack {
        if p.due == nil {
          Button {
            bind(\.due).wrappedValue = p.start ?? Date()
          } label: {
            Label("마감일", systemImage: "flag")
          }
        } else {
          DatePicker(
            "마감",
            selection: Binding(
              get: { p.due ?? Date() }, set: { v in bind(\.due).wrappedValue = v }),
            displayedComponents: .date
          ).fixedSize()
          Button {
            bind(\.due).wrappedValue = nil
          } label: {
            Image(systemName: "xmark.circle")
          }
        }
        Spacer()
        Button("취소") { d.cancel() }
        Button("저장") { m.commit() }.buttonStyle(.borderedProminent).disabled(
          (d.draft?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.textFieldStyle(.plain).pickerStyle(.menu).buttonStyle(.automatic)
      .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 12)).shadow(
        color: .black.opacity(0.14), radius: 10, y: 2
      )
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.19)))
      .onAppear { focus = true }.onChange(of: d.focus) { _, _ in focus = true }
  }
  func appendCheck() {
    let item = d.newCheck.trimmingCharacters(in: .whitespacesAndNewlines)
    if !item.isEmpty {
      bind(\.checks).wrappedValue = p.checks + [Check(name: item)]
      d.newCheck = ""
    }
  }
}
struct PlaceEditor: View {
  @ObservedObject var m: Model
  @State var p: Place
  @FocusState var focused: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(p.kind.rawValue).font(.title2.bold())
      TextField("이름", text: $p.title).textFieldStyle(.roundedBorder).focused($focused)
      if p.kind != .area {
        Picker("위치", selection: $p.parent) {
          if p.kind == .project { Text("상위 영역 없음").tag(nil as UUID?) }
          ForEach(m.places.filter { $0.kind == (p.kind == .project ? .area : .project) }) { area in
            Text(m.path(area.id)).tag(Optional(area.id))
          }
        }
      }
      HStack {
        Spacer()
        Button("취소") { m.desk.editPlace = nil }.keyboardShortcut(.cancelAction)
        Button("저장") { m.commitPlace(p) }.keyboardShortcut(.defaultAction).disabled(
          p.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.buttonStyle(.automatic).padding(24).frame(width: 380).onAppear { focused = true }
  }
}
