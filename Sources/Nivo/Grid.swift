import NivoKit
import SwiftUI

/// Layout and hit testing use the same point-space geometry. The size of an
/// app page is independent of resolution so switching monitors preserves order.
struct Grid {
  let size: CGSize
  let top: CGFloat
  let bottom: CGFloat
  let folder: Bool
  let columns: Int
  let rows: Int
  let step: CGSize
  let edge: CGFloat
  let rect: CGRect
  let dotsY: CGFloat
  let headerY: CGFloat
  init(_ size: CGSize, deck: Deck, folder: Bool) {
    self.size = size
    self.folder = folder
    top = max(12, deck.safeTop)
    bottom = max(12, deck.safeBottom)
    columns = folder ? 3 : deck.prefs.density.columns
    rows = folder ? 3 : deck.prefs.density.rows
    let available = max(200, size.height - top - bottom)
    let header: CGFloat = min(88, max(56, available * 0.105))
    let footer: CGFloat = min(64, max(40, available * 0.067))
    let height = available - header - footer
    let dy = floor(min(height / CGFloat(rows), folder ? 144 : 188))
    let dx = floor(min((size.width * 0.91) / CGFloat(columns), dy * (folder ? 1.09 : 1.23)))
    step = CGSize(width: dx, height: dy)
    edge = floor(min((dy - 30) * 0.85, dx * 0.70, dy * 0.64))
    let w = dx * CGFloat(columns)
    let h = dy * CGFloat(rows)
    rect = CGRect(
      x: floor((size.width - w) / 2), y: floor(top + header + (height - h) / 2), width: w, height: h
    )
    dotsY = rect.maxY + (folder ? 12 : footer * 0.4)
    headerY = folder ? rect.minY - 60 : top + header * 0.45
  }
  func center(_ index: Int) -> CGPoint {
    CGPoint(
      x: rect.minX + step.width * (CGFloat(index % columns) + 0.5),
      y: rect.minY + step.height * (CGFloat(index / columns) + 0.5))
  }
  func slot(_ point: CGPoint) -> Int? {
    guard rect.contains(point) else { return nil }
    return Int((point.y - rect.minY) / step.height) * columns
      + Int((point.x - rect.minX) / step.width)
  }
  var enclosure: CGRect {
    rect.insetBy(dx: -16, dy: -16).union(
      CGRect(x: rect.minX, y: dotsY, width: rect.width, height: 24))
  }
  func dot(_ index: Int, count: Int) -> CGPoint {
    CGPoint(
      x: size.width / 2 + (CGFloat(index) - CGFloat(count - 1) * 0.5) * dotStep(count), y: dotsY)
  }
  func dotStep(_ count: Int) -> CGFloat { min(24, (size.width - 120) / CGFloat(max(1, count))) }
  func dotIndex(_ point: CGPoint, count: Int) -> Int? {
    guard abs(point.y - dotsY) < 18 else { return nil }
    return (0..<count).first { abs(point.x - dot($0, count: count).x) <= dotStep(count) * 0.5 }
  }
  func middle(_ point: CGPoint, index: Int) -> Bool {
    let pos = center(index)
    return abs(point.x - pos.x) < edge * 0.39 && abs(point.y - pos.y + 14) < edge * 0.39
  }
}

struct Carry: Equatable {
  let id: String
  let start: CGPoint
  var point: CGPoint
}

extension Deck {
  func drop(_ drag: Carry, grid: Grid) {
    guard !searching, !overview else { return }
    let id = drag.id
    let point = drag.point
    if let p = grid.dotIndex(point, count: count) {
      if let folder {
        if p != folderPage {
          edit { $0.reorder(id, in: folder, to: p * 9) }
          changePage(p)
        }
      } else if p != page {
        edit({ $0.move(id, to: p) }, follow: id)
      }
      return
    }
    if let folder {
      if let index = grid.slot(point) {
        let to = index + folderPage * 9
        edit { $0.reorder(id, in: folder, to: to) }
      } else if !grid.enclosure.contains(point) {
        removeFromFolder(id, folder: folder)
      }
      return
    }
    if let index = grid.slot(point) {
      let row = visible
      let p = page
      if index >= row.count {
        edit { $0.move(id, to: p) }
        return
      }
      let target = row[index]
      guard target != id else { return }
      if layout.folders[id] == nil && grid.middle(point, index: index) {
        let created = layout.folders[target] == nil
        var key: String?
        edit { key = $0.group(id, with: target) }
        if created, let key { openFolder(key, rename: true) }
      } else {
        let after = point.x > grid.center(index).x
        let anchor = after ? (index + 1 < row.count ? row[index + 1] : nil) : target
        edit { $0.move(id, to: p, before: anchor) }
      }
    } else if point.x < grid.rect.minX || point.x > grid.rect.maxX {
      let p = page + (point.x < grid.rect.minX ? -1 : 1)
      if p >= 0 { edit({ $0.move(id, to: p) }, follow: id) }
    }
  }
  func removeFromFolder(_ id: String, folder: String) {
    let p = layout.page(of: folder) ?? page
    edit({ $0.move(id, to: p, before: folder) }, follow: id)
    clearModes()
  }
}
struct AppMenu: View {
  var deck: Deck
  let id: String
  var body: some View {
    if deck.layout.folders[id] != nil {
      Button("Open Folder") { deck.openFolder(id) }
      Button("Rename…") { deck.openFolder(id, rename: true) }
      Button("Ungroup Apps") { deck.edit { $0.dissolve(id) } }
    } else {
      Button("Open") { deck.activate(id) }
      Button("Reveal in Finder") { deck.reveal(id) }
      Divider()
      if let folder = deck.layout.folders.first(where: { $0.value.apps.contains(id) })?.key {
        Button("Remove from Folder") { deck.removeFromFolder(id, folder: folder) }
      }
      let folders = deck.layout.pages.flatMap { $0 }.filter {
        deck.layout.folders[$0] != nil && deck.layout.folders[$0]?.apps.contains(id) == false
      }
      if !folders.isEmpty {
        Menu("Move to Folder") {
          ForEach(folders, id: \.self) { key in
            Button(deck.title(key)) {
              deck.edit({ _ = $0.group(id, with: key) }, follow: key)
              deck.clearModes()
            }
          }
        }
      }
    }
    Menu("Move to Page") {
      ForEach(deck.layout.pages.indices, id: \.self) { i in
        Button("Page \(i+1)") { move(i) }.disabled(deck.layout.pages[i].contains(id))
      }
      Divider()
      Button("New Page") { move(deck.layout.pages.count) }
    }
    if deck.layout.folders[id] == nil {
      Divider()
      Button("Hide in Nivo") {
        deck.edit { $0.hide(id) }
        deck.message("Hidden in Nivo  ·  ⌘Z to undo")
      }
    }
  }
  func move(_ i: Int) {
    deck.edit({ $0.move(id, to: i) }, follow: id)
    deck.clearModes()
  }
}
