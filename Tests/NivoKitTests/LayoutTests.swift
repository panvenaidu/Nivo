import Foundation
import Testing

@testable import NivoKit

private let ids = (0..<120).map { "app\($0)" }
@Test func transitions() throws {
  var l = Layout()
  l.reconcile(ids, capacity: 35)
  #expect(l.pages.map(\.count) == [35, 35, 35, 15])
  let made = l.group("app1", with: "app2")
  let f = try #require(made)
  for i in 3...13 { l.group(ids[i], with: f) }
  #expect(l.folders[f]?.apps.count == 13)
  l.rename(f, to: "   Study  ")
  #expect(l.folders[f]?.name == "Study")
  l.reorder("app3", in: f, to: 10)
  #expect(l.folders[f]?.apps[10] == "app3")
  l.move("app2", to: 1, before: ids[35])
  #expect(l.pages[1][0] == "app2")
  l.movePage(1, to: 0)
  #expect(l.pages[0][0] == "app2")
  l.dissolve(f)
  #expect(l.folders.isEmpty)
  #expect(Set(l.allApps) == Set(ids))
  l.hide(ids[60])
  let restored = try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(l))
  #expect(restored == l)
  l.reconcile(ids, capacity: 24)
  #expect(l.pages.map(\.count) == [24, 24, 24, 24, 23])
  l.restore(ids[60])
  #expect(l.allApps.count == ids.count)
}
@Test func historyLimit() {
  var h = History()
  h.reconcile(ids, capacity: 35)
  for id in ids.prefix(70) { h.edit { $0.hide(id) } }
  for _ in 0..<51 { h.undo() }
  #expect(!h.canUndo && h.layout.hidden.count == 20)
  h.redo()
  #expect(h.layout.hidden.count == 21)
  h.edit { $0.restore(ids[2]) }
  #expect(!h.canRedo)
  h.reconcile(Array(ids.dropFirst()) + ["new"], capacity: 24)
  h.undo()
  #expect(!h.layout.hidden.contains(ids[0]))
  #expect(h.layout.allApps.contains("new"))
}
@Test func dragStress() {
  var l = Layout()
  l.reconcile(ids, capacity: 35)
  for i in 0..<1200 {
    let visible = l.allApps
    let a = visible[(i * 13) % visible.count]
    let b = visible[(i * 17 + 1) % visible.count]
    let folder = l.folders.keys.sorted().first
    switch i % 10 {
    case 0, 1, 2: l.group(a, with: folder != nil && i % 10 == 2 ? folder! : b)
    case 3: l.move(a, to: i % l.pages.count)
    case 4: l.hide(b)
    case 5: if let first = l.hidden.sorted().first { l.restore(first) }
    case 6: if let f = folder { l.dissolve(f) }
    case 7: l.movePage(0, to: l.pages.count - 1)
    case 8: l.move(a, to: l.pages.count)
    default: l.reconcile(ids, capacity: [24, 35, 48][i % 3])
    }
    #expect(l.pages.allSatisfy { !$0.isEmpty && $0.count <= l.capacity })
    #expect(Set(l.allApps).union(l.hidden) == Set(ids))
    #expect(l.allApps.count + l.hidden.count == ids.count)
    #expect(l.folders.values.allSatisfy { !$0.apps.isEmpty })
  }
}
@Test func search() {
  let terms = ["Safari", "Mail", "Maps", "Visual Studio Code", "Calendar", "Café", "FaceTime"].map {
    Term($0, $0)
  }
  for (q, result) in [
    ("safrai", "Safari"), ("calendr", "Calendar"), ("vsc", "Visual Studio Code"), ("cafe", "Café"),
    ("studio", "Visual Studio Code"), ("FCT", "FaceTime"),
  ] {
    #expect(Term.find(q, in: terms, usage: [:]).first == result)
  }
  #expect(Term.find("ma", in: terms, usage: ["Maps": 19]).first == "Maps")
  #expect(Term.find("xyz", in: terms, usage: [:]).isEmpty)
}
@Test func trackpadMotion() {
  var model = Pinch()
  let center = SIMD2<Double>(0.4, 0.5)
  func sample(_ radius: Double, _ t: Double, offset: Double = 0) -> Pinch.Result? {
    model.feed(center: center + SIMD2<Double>(offset, 0), radius: radius, at: t)
  }
  #expect(sample(0.3, 1) == nil)
  #expect(sample(0.18, 1.10) == .inward)
  #expect(sample(0.14, 1.15) == nil)
  model.clear()
  #expect(sample(0.10, 2.0) == nil)
  #expect(sample(0.22, 2.1) == .outward)
  model.clear()
  #expect(sample(0.2, 3.0) == nil)
  #expect(sample(0.16, 3.1, offset: 0.19) == nil)
  #expect(sample(0.11, 3.2, offset: 0.2) == nil)
  model.clear()
  #expect(sample(0.27, 4) == nil)
  #expect(sample(0.26, 4.1) == nil)
  #expect(sample(0.12, 5) == nil)
}
