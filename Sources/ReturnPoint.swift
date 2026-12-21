import AppKit
import SwiftUI

struct ReturnPoint: Codable, Equatable {
  let file: URL
  let action: String

  init?(file: URL?, action: String) {
    let line = action.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let file, file.isFileURL, !line.isEmpty, line.count <= 120 else { return nil }
    self.file = file
    self.action = line
  }

  var available: Bool {
    guard file.isFileURL, FileManager.default.isReadableFile(atPath: file.path),
      let values = try? file.resourceValues(forKeys: [
        .isRegularFileKey, .isPackageKey, .isApplicationKey,
      ])
    else { return false }
    return values.isApplication != true
      && (values.isRegularFile == true || values.isPackage == true)
  }
}

@MainActor extension Model {
  @discardableResult
  func setReturnPoint(_ point: ReturnPoint?) -> Bool {
    guard save({ $0.returnPoint = point }) else { return false }
    message = ""
    return true
  }

  func reopenFile(open: (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
    guard let point = state.returnPoint else { return }
    guard point.available else {
      message = "파일을 찾거나 읽을 수 없어요. 복귀 메모에서 파일을 다시 선택해 주세요."
      return
    }
    guard open(point.file) else {
      message = "파일을 열지 못했어요. 연결된 앱과 파일 권한을 확인해 주세요."
      return
    }
    message = ""
    close()
  }
}

struct ReturnSummary: View {
  @ObservedObject var m: Model
  let accent: Color

  var body: some View {
    HStack {
      if let point = m.state.returnPoint {
        Button {
          m.reopenFile()
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(point.action).fontWeight(.semibold).lineLimit(1)
            Label(point.file.lastPathComponent, systemImage: "doc").lineLimit(1).truncationMode(
              .middle)
          }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.help(point.action + "\n" + point.file.path)
        Button("수정") { m.screen = .sessions }.accessibilityLabel("복귀 메모 수정")
      } else {
        Button {
          m.screen = .sessions
        } label: {
          Label("다음 파일과 첫 행동 남기기", systemImage: "bookmark")
        }
        Spacer()
      }
    }.font(.system(size: 13)).foregroundStyle(accent)
  }
}

struct ReturnEditor: View {
  @ObservedObject var m: Model
  let accent: Color
  @State private var file: URL?
  @State private var action = ""

  private var point: ReturnPoint? { ReturnPoint(file: file, action: action) }

  private func choose() {
    m.choosing = true
    defer { m.choosing = false }
    let panel = NSOpenPanel()
    panel.prompt = "파일 선택"
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK { file = panel.url }
  }

  private func commit() {
    guard let point else { return }
    guard point.available else {
      m.message = "열 수 있는 문서를 다시 선택해 주세요."
      return
    }
    if m.setReturnPoint(point) { m.screen = .day }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label("복귀 메모", systemImage: "bookmark.fill").bold()
        Spacer()
        Button(file == nil ? "파일 선택" : "파일 변경", action: choose)
          .foregroundStyle(accent)
      }
      if let file {
        Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle).help(file.path)
      }
      TextField("첫 행동 한 줄 · 예: 첫 컷 노출 맞추기", text: $action)
        .textFieldStyle(.roundedBorder).onSubmit(commit)
      HStack {
        Text("\(action.count)/120").foregroundStyle(action.count > 120 ? Color.red : .secondary)
        Spacer()
        if m.state.returnPoint != nil {
          Button("메모 지우기") {
            if m.setReturnPoint(nil) {
              file = nil
              action = ""
            }
          }
        }
        Button("저장", action: commit).buttonStyle(.borderedProminent).disabled(point == nil)
      }
    }
    .font(.system(size: 13))
    .padding(12).background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
    .onAppear {
      file = m.state.returnPoint?.file
      action = m.state.returnPoint?.action ?? ""
    }
  }
}
