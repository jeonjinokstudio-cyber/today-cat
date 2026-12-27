import AppKit

@main enum Checks {
  @MainActor static func main() throws {
    let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let state = root.appendingPathComponent("state.json")
    let model = Model(file: state)
    // A sample stays readable without waking hidden SwiftUI subscribers.
    var changes = 0
    let observation = model.objectWillChange.sink { changes += 1 }
    model.health.cpu = 37
    precondition(changes == 0 && model.health.cpu == 37)
    model.tick()
    precondition(changes > 0)
    observation.cancel()

    if Phase.trial != nil {
      model.reset()
      model.startPause()
      Thread.sleep(forTimeInterval: Double(Phase.focus.length) + 0.2)
      model.tick()
      precondition(model.phase == .short && model.state.deadline == nil && model.records.count == 1)
      print("PASS real elapsed focus -> waiting short break")
      return
    }

    #if TESTING
      let document = root.appendingPathComponent("첫 작업.rtf")
      if CommandLine.arguments.contains("--reload") {
        guard let point = model.state.returnPoint else { fatalError("Missing note after restart") }
        precondition(point.action == "두 번째 컷 확인" && point.file == document)
        var opened = false
        model.reopenFile {
          opened = $0 == document
          return opened
        }
        precondition(opened)
        model.reopenFile { _ in false }
        precondition(!model.message.isEmpty)
        let missing = ReturnPoint(file: root.appendingPathComponent("missing.rtf"), action: "확인")!
        precondition(model.setReturnPoint(missing))
        model.reopenFile { _ in fatalError("Should not open a missing file") }
        precondition(!model.message.isEmpty && model.state.returnPoint == missing)
        precondition(model.setReturnPoint(nil))
        precondition(Model(file: state).state.returnPoint == nil)
        print("PASS restart, URL, open failure, missing file, clear")
        return
      }
      try Data("sample".utf8).write(to: document)
      precondition(ReturnPoint(file: document, action: "   ") == nil)
      precondition(ReturnPoint(file: document, action: String(repeating: "a", count: 121)) == nil)
      precondition(ReturnPoint(file: nil, action: "a") == nil)
      let point = ReturnPoint(file: document, action: " 두 번째 컷\n확인 ")!
      precondition(point.available && point.action == "두 번째 컷 확인")
    #endif

    precondition(model.left == 1500 && Phase.short.length == 300 && Phase.long.length == 900)
    model.startPause()
    let end = model.state.deadline!
    #if TESTING
      precondition(model.setReturnPoint(point) && model.state.deadline == end)
    #endif
    precondition(Model(file: state).state.deadline == end)
    model.startPause()
    precondition(model.state.deadline == nil && model.left > 0)
    model.startPause()
    precondition(model.state.deadline != nil)
    model.reset()
    precondition(model.state.deadline == nil && model.left == 1500)
    model.skip()
    precondition(model.phase == .short && model.records.isEmpty)
    model.skip()
    precondition(model.phase == .focus)
    var events = 0
    model.finished = { _, _, _ in events += 1 }
    for n in 1...4 {
      model.startPause()
      // Synthetic deadline. Keep records within the same local day, even near midnight.
      let now = Date()
      model.save { $0.deadline = now }
      model.tick(now)
      model.tick(now)
      precondition(model.state.deadline == nil && model.records.count == n)
      precondition(model.phase == (n == 4 ? .long : .short))
      precondition(model.cycle == n % 4)
      model.startPause()
      model.tick(model.state.deadline!)
      precondition(model.phase == .focus && model.left == 1500)
    }
    precondition(events == 8)
    print(
      "PASS pause, resume, reset, skip, 4 focus periods, 3 short breaks, 1 long break, 8 callbacks")
  }
}
