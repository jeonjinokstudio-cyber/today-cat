import AppKit
import SwiftUI

struct Health {
  var age: Int?
  var free: Double?
  var cpu: Int?
  var thermal = ProcessInfo.ThermalState.nominal
  var level: Int32 = 0
  var start: Date?, last: Date?, base: UInt64?, swap: UInt64?
  var longRun: Bool { (age ?? 0) >= 604800 }
  var bag: Bool { (free ?? 100) < 30 }
  var strain: Bool {
    level == 4 || (level == 2 && seconds >= 30 && (swap ?? 0) > (base ?? UInt64.max))
  }
  var seconds: Int {
    guard let a = start, let b = last else { return 0 }
    return max(0, Int(b.timeIntervalSince(a)))
  }
  var urgent: Bool { strain || thermal == .serious || thermal == .critical }
  var restart: Bool { longRun && strain && seconds >= 300 }
  var ageText: String {
    guard let n = age else { return "확인 불가" }
    return "\(n/86400)일 \(n/3600%24)시간 \(n/60%60)분"
  }
  var title: String {
    if thermal == .serious || thermal == .critical { return "발열 높음 · 작업량 확인" }
    if restart { return "메모리 압력 지속 · 재시동 고려" }
    if strain { return "메모리 압력 높음" }
    if bag { return "저장 공간 확보 필요" }
    if longRun { return "재시동 후 \((age ?? 0)/86400)일 · 상태 확인" }
    if level == 2 { return "메모리 압력 주의" }
    return "Mac 상태"
  }
  var advice: String {
    if restart { return "메모리 압력이 5분 이상 높습니다. 렌더와 복사를 마치고 작업을 저장한 뒤에도 느리면 재시동을 권합니다." }
    if longRun { return "부팅 후 7일이 지났습니다. 사용 기간만으로 재시동할 필요는 없습니다. 앱을 정리해도 느리면 저장 후 재시동을 고려하세요." }
    return "7일이 지나면 재시동 점검 안내를 표시합니다. 자동으로 재시동하지 않습니다."
  }
  mutating func update(_ now: Date, _ pressure: Int32, _ bytes: UInt64?) {
    if pressure != 2 && pressure != 4 {
      start = nil
      base = nil
    } else if start == nil || now.timeIntervalSince(last ?? now) > 10 || now < (last ?? now) {
      start = now
      base = bytes
    }
    last = now
    level = pressure
    swap = bytes
  }
  mutating func sample(_ usage: Double?, disk: Bool) {
    cpu = usage.map { Int(($0 * 100).rounded()) }
    thermal = ProcessInfo.processInfo.thermalState
    var p: Int32 = 0
    var n = MemoryLayout<Int32>.size
    if sysctlbyname("kern.memorystatus_vm_pressure_level", &p, &n, nil, 0) != 0 { p = 0 }
    var v = xsw_usage()
    n = MemoryLayout<xsw_usage>.size
    let valid = sysctlbyname("vm.swapusage", &v, &n, nil, 0) == 0
    update(Date(), p, valid ? v.xsu_used : nil)
    var boot = timeval()
    n = MemoryLayout<timeval>.size
    age =
      sysctlbyname("kern.boottime", &boot, &n, nil, 0) == 0
      ? max(0, Int(Date().timeIntervalSince1970) - Int(boot.tv_sec)) : nil
    if disk {
      let u = FileManager.default.homeDirectoryForCurrentUser
      free = (try? u.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity)
        .map { Double($0) / 1_073_741_824 }
    }
  }
}
extension Panel {
  var healthPage: some View {
    let h = m.health
    return VStack(alignment: .leading, spacing: 12) {
      toolbar("Mac 상태")
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          Text(h.title == "Mac 상태" ? "실시간 부하" : h.title).font(.headline).foregroundStyle(
            h.urgent || h.bag ? warm : accent)
          Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
            GridRow {
              Text("CPU")
              Text(h.cpu.map { "\($0)%" } ?? "측정 중")
            }
            GridRow {
              Text("메모리 압력")
              Text([1: "정상", 2: "주의", 4: "위험"][Int(h.level)] ?? "확인 불가")
            }
            GridRow {
              Text("스왑 사용")
              Text(
                h.swap.map {
                  ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .memory)
                } ?? "확인 불가")
            }
            GridRow {
              Text("발열")
              Text(["정상", "약간 높음", "높음", "위험"][min(3, h.thermal.rawValue)])
            }
            GridRow {
              Label("남은 공간", systemImage: "backpack")
              Text(h.free.map { String(format: "%.1f GiB", $0) } ?? "확인 불가").foregroundStyle(
                h.bag ? warm : muted)
            }
          }.monospacedDigit()
          Text("여유 공간이 30 GiB 미만이면 고양이 옆에 점이 표시됩니다.").font(.caption).foregroundStyle(muted)
          Divider()
          Text("마지막 부팅 후  " + h.ageText).bold()
          Text(h.advice).font(.system(size: 14)).lineSpacing(3).fixedSize(
            horizontal: false, vertical: true)
          if h.urgent {
            Text("활성 상태 보기에서 CPU와 메모리를 많이 쓰는 앱을 확인하세요.").foregroundStyle(warm).font(.callout)
          }
          HStack {
            Button("활성 상태 보기 ↗") {
              NSWorkspace.shared.open(
                URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
            Spacer()
            Button("저장 공간 ↗") {
              if let u = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") {
                NSWorkspace.shared.open(u)
              }
            }
          }.foregroundStyle(accent)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
      }
    }.padding(20)
  }
}
