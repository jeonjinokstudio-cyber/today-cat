import SwiftUI

let keys = [
  "Capture One": [
    ("별점 지정", "1~5"), ("별점 해제", "0"), ("자르기", "C"), ("브러시", "B"), ("선택 도구", "V"), ("손 도구", "H"),
  ],
  "Premiere Pro": [
    ("선택 도구", "V"), ("자르기 도구", "C"), ("편집점 추가", "⌘ K"), ("내보내기", "⌘ M"), ("재생 및 정지", "Space"),
    ("마커 추가", "M"), ("실행 취소", "⌘ Z"),
  ],
  "Photoshop": [
    ("레이어 복제", "⌘ J"), ("자유 변형", "⌘ T"), ("브러시", "B"), ("이미지 크기", "⌥ ⌘ I"), ("새 레이어", "⇧ ⌘ N"),
    ("다른 이름으로 저장", "⇧ ⌘ S"),
  ],
  "Finder": [
    ("새 폴더", "⇧ ⌘ N"), ("이름 변경", "Return"), ("훑어보기", "Space"), ("정보 보기", "⌘ I"),
    ("폴더로 이동", "⇧ ⌘ G"), ("검색", "⌘ F"),
  ],
]
struct Panel: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) private var system
  @FocusState private var field: Bool
  var light: Bool { m.state.light ?? (system == .light) }
  var accent: Color {
    light ? Color(red: 0.28, green: 0.33, blue: 0.77) : Color(red: 0.68, green: 0.74, blue: 1)
  }
  var warm: Color {
    light ? Color(red: 0.61, green: 0.29, blue: 0.1) : Color(red: 1, green: 0.75, blue: 0.52)
  }
  var paper: Color {
    light ? Color(red: 0.986, green: 0.98, blue: 0.971) : Color(red: 0.13, green: 0.14, blue: 0.18)
  }
  var muted: Color {
    light ? Color(red: 0.34, green: 0.35, blue: 0.42) : Color(red: 0.76, green: 0.77, blue: 0.82)
  }
  var date: String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "ko_KR")
    f.dateFormat = "M월 d일 EEEE"
    return f.string(from: m.now)
  }
  func symbol(_ name: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: name).font(.system(size: 16, weight: .medium)).frame(width: 32, height: 32)
        .contentShape(Rectangle())
    }.help(help).accessibilityLabel(help)
  }
  func toolbar(_ title: String) -> some View {
    HStack {
      symbol("chevron.left", "돌아가기") {
        m.query = ""
        m.screen = .day
      }
      Text(title).font(.system(size: 20, weight: .bold))
      Spacer()
    }
  }
  var content: some View {
    VStack(spacing: 0) {
      switch m.screen {
      case .health: healthPage
      case .day: day
      case .sessions: SessionView(m: m, accent: accent, muted: muted)
      case .preferences: preferences
      case .hotkeys: ShortcutSettings(keys: m.bindings, m: m, muted: muted, accent: accent)
      case .projects: projects
      case .keys: shortcuts
      case .appointment: appointment
      }
    }
    .frame(width: 388, height: 520, alignment: .top)
    .overlay(alignment: .bottom) {
      if !m.message.isEmpty {
        HStack {
          Text(m.message).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
          Spacer()
          symbol("xmark", "메시지 닫기") { m.message = "" }
        }.padding(12).background(paper).overlay(alignment: .top) { Divider() }
      }
    }
    .font(.system(size: 15)).buttonStyle(.plain).tint(accent)
    .background(paper).clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(
        Color.white.opacity(light ? 0.8 : 0.14))
    )
    .environment(\.colorScheme, light ? .light : .dark)
  }
  var body: some View {
    content.onExitCommand { m.back() }
      .onChange(of: m.focusTicket) { if m.screen == .day && m.editing { field = true } }
      .onChange(of: m.editing) { if m.editing { field = true } }
      .onChange(of: m.screen) {
        let screen = m.screen
        field = screen == .projects || screen == .keys || (screen == .day && m.editing)
      }
  }
  var day: some View {
    VStack(spacing: 0) {
      VStack(spacing: 12) {
        HStack(spacing: 8) {
          Text("오늘").font(.system(size: 25, weight: .bold))
          Text(date).font(.system(size: 13)).foregroundStyle(muted)
          Spacer()
          symbol("sidebar.left", "전체 할 일 열기") { m.expand() }
          symbol(light ? "moon" : "sun.max", light ? "다크 모드" : "라이트 모드") {
            let newValue = !light
            m.save { $0.light = newValue }
          }
          symbol("gearshape", "전역 단축키, 설정 및 종료") { m.screen = .preferences }
        }
        Button {
          if m.state.calendars && m.calendarAccess {
            m.screen = .appointment
          } else {
            m.screen = .preferences
          }
        } label: {
          HStack(spacing: 12) {
            Image(systemName: "camera.aperture").font(.system(size: 29)).foregroundStyle(warm)
            VStack(alignment: .leading, spacing: 5) {
              HStack {
                Text("다음 일정").fontWeight(.semibold).foregroundStyle(warm)
                Text(m.upcoming?.time ?? "").foregroundStyle(muted).monospacedDigit()
              }.font(.system(size: 13))
              Text(
                m.upcoming?.name
                  ?? (m.state.calendars && m.calendarAccess ? "7일 안에 예정된 일정이 없어요" : "캘린더 연결하기")
              )
              .font(.system(size: 16, weight: .semibold)).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(muted)
          }.padding(.horizontal, 14).frame(height: 72).background(
            warm.opacity(0.105), in: RoundedRectangle(cornerRadius: 13))
        }
        Button {
          m.screen = .health
        } label: {
          HStack {
            Image(systemName: m.health.bag ? "backpack.fill" : "waveform.path.ecg")
            Text(m.health.title).lineLimit(1)
            Spacer()
            Text(m.health.cpu.map { "CPU \($0)%" } ?? "").monospacedDigit()
            Image(systemName: "chevron.right")
          }.font(.system(size: 13, weight: .medium)).foregroundStyle(
            m.health.urgent || m.health.bag ? warm : accent
          ).contentShape(Rectangle())
        }
        HStack {
          Text("할 일").font(.system(size: 16, weight: .bold))
          Text(
            "\(m.visible.filter{$0.done != nil}.count + m.remote.filter{$0.done}.count) / \(m.visible.count + m.remote.count)"
          ).font(.system(size: 13)).foregroundStyle(muted)
          Spacer()
          if m.previous != nil {
            Button("되돌리기") { m.undo() }.font(.system(size: 13)).foregroundStyle(muted)
          }
          symbol(m.editing ? "xmark" : "plus", m.editing ? "입력 취소" : "할 일 추가 (N)") {
            if m.editing { m.back() } else { m.beginEntry() }
          }.foregroundStyle(accent)
        }
        if m.editing {
          HStack {
            TextField(m.inboxEntry ? "수집함에 빠른 입력" : "새 할 일", text: $m.draft).focused($field)
              .textFieldStyle(.roundedBorder).onSubmit { m.add() }
            Button("추가") { m.add() }.foregroundStyle(accent)
          }
        }
        ScrollView {
          VStack(alignment: .leading, spacing: 7) {
            if m.editing {
              listMenu
            } else {
              nextCard
            }
            if m.loading { Text("미리 알림 확인 중…").foregroundStyle(muted) }
            if m.visible.isEmpty && m.remote.isEmpty && !m.editing && !m.loading
              && m.options.isEmpty
            {
              Button("첫 할 일 추가하기") { m.beginEntry() }.foregroundStyle(accent)
            }
            ForEach(m.visible) { t in
              taskRow(t.name, t.done != nil, false) { m.toggle(t.id) }
            }
            ForEach(m.remote) { t in
              taskRow(t.name, t.done, true, t.repeats) { m.toggleRemote(t) }.disabled(m.loading)
                .help(t.list)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
        Divider()
        timer
        ReturnSummary(m: m, accent: accent)
      }.padding(.horizontal, 20).padding(.vertical, 17)
      HStack {
        Button {
          m.screen = .projects
        } label: {
          Label("프로젝트 폴더", systemImage: "folder").frame(maxWidth: .infinity).contentShape(
            Rectangle())
        }
        Divider().frame(height: 18)
        Button {
          m.screen = .keys
        } label: {
          Label("앱 단축키", systemImage: "keyboard").frame(maxWidth: .infinity).contentShape(
            Rectangle())
        }
      }.font(.system(size: 14, weight: .medium)).frame(height: 54).background(
        Color.primary.opacity(0.055))
    }
  }
  func taskRow(
    _ name: String, _ done: Bool, _ remote: Bool, _ note: String = "",
    _ action: @escaping () -> Void
  ) -> some View {
    TaskRow(
      name: name, done: done, remote: remote, muted: muted, accent: accent, note: note,
      action: action)
  }
  var timer: some View {
    let running = m.state.deadline != nil
    let left = m.left
    return HStack(spacing: 7) {
      ZStack {
        Circle().stroke(accent.opacity(0.24), lineWidth: 2)
        Circle().trim(from: 0, to: Double(left) / Double(m.phase.length)).stroke(
          accent, lineWidth: 2
        ).rotationEffect(.degrees(-90))
        Path { p in
          p.move(to: CGPoint(x: 17, y: 7))
          p.addLine(to: CGPoint(x: 17, y: 17))
          p.addLine(to: CGPoint(x: 23, y: 21))
        }.stroke(accent, lineWidth: 2)
      }.frame(width: 34, height: 34)
      VStack(alignment: .leading, spacing: 2) {
        Text(m.phase.rawValue + (running ? " 중" : left == m.phase.length ? " 타이머" : " 멈춤")).font(
          .system(size: 13)
        ).foregroundStyle(muted)
        Text(String(format: "%02d:%02d", left / 60, left % 60)).font(
          .system(size: 26, weight: .medium)
        ).monospacedDigit()
      }
      Spacer()
      symbol("slider.horizontal.3", "집중과 휴식 설정") { m.screen = .sessions }
      if running || left != m.phase.length {
        symbol("arrow.counterclockwise", "타이머 초기화") { m.reset() }
      }
      Button {
        m.startPause()
      } label: {
        HStack {
          Image(systemName: running ? "pause.fill" : "play.fill").font(.system(size: 12))
          Text(running ? "일시정지" : left == 0 ? "다시 시작" : left == m.phase.length ? "시작" : "계속").font(
            .system(size: 14, weight: .semibold))
        }.fixedSize().padding(.horizontal, 12).frame(height: 36).foregroundStyle(paper).background(
          accent, in: Capsule())
      }
    }
  }
  var preferences: some View {
    VStack(alignment: .leading, spacing: 9) {
      toolbar("패널 설정")
      Divider()
      Toggle(
        "맥 부하에 따라 고양이 움직이기",
        isOn: Binding(get: { m.state.runs }, set: { v in m.save { $0.runs = v } })
      ).toggleStyle(.switch)
      Text("동작 줄이기가 켜져 있으면 고양이가 멈춥니다.").font(.system(size: 13)).foregroundStyle(muted)
      Divider()
      connection("캘린더", true, m.state.calendars, m.calendarAccess)
      Text("오늘부터 7일간의 일정을 읽습니다. 일정을 변경하지 않습니다.").font(.system(size: 13)).foregroundStyle(muted)
      connection("미리 알림", false, m.state.reminders, m.reminderAccess)
      listMenu
      Text("새 할 일에만 적용됩니다. 아이폰과 함께 쓰려면 같은 계정의 iCloud 목록을 선택하세요. 오늘까지의 할 일과 오늘 완료한 항목을 표시합니다.").font(
        .system(size: 13)
      ).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
      Divider()
      Button {
        m.message = ""
        m.screen = .hotkeys
      } label: {
        HStack {
          Label("전역 단축키", systemImage: "keyboard")
          Spacer()
          Image(systemName: "chevron.right")
        }.contentShape(Rectangle())
      }.foregroundStyle(accent)
      HStack {
        Text("오늘 화면에서 추가")
        Spacer()
        Text("N").foregroundStyle(muted)
      }
      HStack {
        Text("돌아가기 또는 닫기")
        Spacer()
        Text("Esc").foregroundStyle(muted)
      }
      Spacer()
      Button("오늘 고양이 종료") { NSApp.terminate(nil) }.foregroundStyle(muted)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(20)
  }
  func connection(_ name: String, _ calendar: Bool, _ enabled: Bool, _ access: Bool) -> some View {
    HStack {
      Text(name)
      if enabled && !access { Text("권한 없음").font(.caption).foregroundStyle(muted) }
      Spacer()
      Button(enabled ? "연결 해제" : "연결하기") { m.connect(calendar: calendar) }.disabled(m.connecting)
        .foregroundStyle(accent)
    }
  }
  var search: some View {
    TextField("검색", text: $m.query).textFieldStyle(.roundedBorder).focused($field)
  }
  var projects: some View {
    VStack(alignment: .leading, spacing: 14) {
      toolbar("즐겨찾는 프로젝트")
      search
      Button {
        m.chooseFolder()
      } label: {
        Label("폴더 추가", systemImage: "folder.badge.plus")
      }.foregroundStyle(accent)
      Divider()
      let urls = m.state.folders.filter {
        m.query.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(m.query)
      }
      if urls.isEmpty {
        Text(m.query.isEmpty ? "자주 여는 폴더를 선택하세요." : "일치하는 폴더가 없습니다.").foregroundStyle(muted)
      }
      ScrollView {
        ForEach(urls, id: \.self) { url in
          HStack {
            Button {
              m.openFolder(url)
            } label: {
              Label(url.lastPathComponent, systemImage: "folder").lineLimit(1)
            }.help(url.path)
            Spacer()
            symbol("minus.circle", "즐겨찾기에서만 제거") { m.save { $0.folders.removeAll { $0 == url } } }
          }.frame(height: 40)
        }
      }
      Text("목록에서 빼도 원본 폴더는 그대로 남습니다.").font(.system(size: 13)).foregroundStyle(muted)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(20)
  }
  var shortcuts: some View {
    VStack(alignment: .leading, spacing: 14) {
      toolbar("앱 단축키")
      Picker("앱", selection: $m.chosen) { ForEach(keys.keys.sorted(), id: \.self) { Text($0) } }
        .pickerStyle(.menu).buttonStyle(.automatic)
      search
      let matches = (keys[m.chosen] ?? []).filter {
        m.query.isEmpty || ($0.0 + " " + $0.1).localizedCaseInsensitiveContains(m.query)
      }
      if matches.isEmpty { Text("일치하는 단축키가 없습니다.").foregroundStyle(muted) }
      ScrollView {
        ForEach(matches, id: \.0) { action, k in
          HStack {
            Text(action)
            Spacer()
            Text(k).padding(.horizontal, 8).padding(.vertical, 4).background(
              Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
          }.frame(height: 38)
        }
      }
      Text("기본 키 참고용입니다. 앱 버전이나 사용자 설정에 따라 다를 수 있습니다.").font(.system(size: 13)).foregroundStyle(
        muted)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(20)
  }
  var appointment: some View {
    VStack(alignment: .leading, spacing: 16) {
      toolbar("다음 일정")
      Divider()
      if let e = m.upcoming {
        Text(e.name).font(.headline)
        Label(e.time, systemImage: "calendar")
        if !e.place.isEmpty { Label(e.place, systemImage: "mappin.and.ellipse") }
      } else {
        Text("앞으로 7일간 예정된 일정이 없습니다.")
      }
      Spacer()
      Button("새로고침") { m.refresh() }.foregroundStyle(accent)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(20)
  }
}

struct TaskRow: View {
  let name: String, done: Bool, remote: Bool, muted: Color, accent: Color
  var note = ""
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(
          done ? accent : muted
        ).font(.system(size: 19))
        Text(name).foregroundStyle(done ? muted : Color.primary).strikethrough(done).lineLimit(2)
          .multilineTextAlignment(.leading)
        if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundStyle(muted).lineLimit(1) }
        Spacer()
        if remote { Image(systemName: "list.bullet").foregroundStyle(muted).help("미리 알림") }
      }.frame(minHeight: 39).contentShape(Rectangle())
    }.help(name).accessibilityValue(done ? "완료" : "미완료")
  }
}
