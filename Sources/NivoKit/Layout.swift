import Foundation

/// Top-level slots are app IDs or references to groups. A group contains only
/// real app IDs. This keeps drag operations unambiguous and prevents cycles.
public struct Group: Codable, Equatable, Sendable {
  public var name: String
  public var apps: [String]
  // Missing in older libraries. Treat their names as user choices.
  package var automaticName: Bool?
  public init(_ name: String, _ apps: [String]) {
    self.name = name
    self.apps = apps
  }
}

public struct Layout: Codable, Equatable, Sendable {
  public var pages: [[String]] = []
  public var folders: [String: Group] = [:]
  public var hidden: Set<String> = []
  /// Searchable helpers have no tile. Unlike hidden apps, they can be launched by name.
  public var searchOnly: Set<String> = []
  public var capacity: Int
  public init(capacity: Int = 35) { self.capacity = max(1, capacity) }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    pages = try values.decode([[String]].self, forKey: .pages)
    folders = try values.decode([String: Group].self, forKey: .folders)
    hidden = try values.decode(Set<String>.self, forKey: .hidden)
    searchOnly = try values.decodeIfPresent(Set<String>.self, forKey: .searchOnly) ?? []
    capacity = max(1, try values.decode(Int.self, forKey: .capacity))
  }
  public var allApps: [String] { pages.flatMap { $0 }.flatMap { folders[$0]?.apps ?? [$0] } }
  public func page(of id: String) -> Int? {
    pages.firstIndex { row in row.contains { $0 == id || folders[$0]?.apps.contains(id) == true } }
  }

  public mutating func reconcile(_ available: [String], capacity newSize: Int) {
    let valid = Set(available)
    let oldSize = capacity
    capacity = max(1, newSize)
    hidden.formIntersection(valid)
    searchOnly.formIntersection(valid)
    searchOnly.subtract(hidden)
    var seen = hidden.union(searchOnly)
    var cleaned: [[String]] = []
    var next: [String: Group] = [:]
    for row in pages {
      var output: [String] = []
      for id in row {
        if var folder = folders[id], next[id] == nil {
          folder.apps = folder.apps.filter { valid.contains($0) && seen.insert($0).inserted }
          if !folder.apps.isEmpty {
            next[id] = folder
            output.append(id)
          }
        } else if valid.contains(id), seen.insert(id).inserted {
          output.append(id)
        }
      }
      if !output.isEmpty { cleaned.append(output) }
    }
    folders = next
    pages = oldSize == capacity ? cleaned : [cleaned.flatMap { $0 }]
    normalize()
    for id in available where seen.insert(id).inserted { append(id) }
  }

  mutating func append(_ id: String) {
    if pages.last?.count ?? capacity >= capacity { pages.append([]) }
    pages[pages.count - 1].append(id)
  }
  mutating func normalize() {
    for (id, group) in folders where group.apps.isEmpty {
      folders[id] = nil
      for index in pages.indices { pages[index].removeAll { $0 == id } }
    }
    pages.removeAll(where: { $0.isEmpty })
    var i = 0
    while i < pages.count {
      if pages[i].count > capacity {
        let extra = Array(pages[i].dropFirst(capacity))
        pages[i] = Array(pages[i].prefix(capacity))
        if i + 1 == pages.count { pages.append([]) }
        pages[i + 1].insert(contentsOf: extra, at: 0)
      }
      i += 1
    }
  }
  mutating func detach(_ id: String) {
    searchOnly.remove(id)
    for index in pages.indices { pages[index].removeAll { $0 == id } }
    for key in Array(folders.keys) where folders[key]?.apps.contains(id) == true {
      folders[key]?.apps.removeAll { $0 == id }
    }
  }
  public mutating func move(_ id: String, to page: Int, before anchor: String? = nil) {
    guard page >= 0, page <= pages.count, self.page(of: id) != nil || searchOnly.contains(id),
      anchor != id
    else { return }
    detach(id)
    if page == pages.count { pages.append([]) }
    let pos =
      anchor.flatMap { pages[page].firstIndex(of: $0) } ?? min(capacity - 1, pages[page].count)
    pages[page].insert(id, at: pos)
    normalize()
  }
  @discardableResult public mutating func group(
    _ id: String, with target: String, name: String? = nil
  ) -> String? {
    guard id != target, folders[id] == nil, page(of: id) != nil || searchOnly.contains(id),
      let p = pages.firstIndex(where: { $0.contains(target) })
    else { return nil }
    detach(id)
    let result: String
    if folders[target] != nil {
      folders[target]?.apps.append(id)
      result = target
    } else {
      let key = "folder:" + UUID().uuidString
      var group = Group(name ?? "Folder", [target, id])
      if name == nil { group.automaticName = true }
      folders[key] = group
      pages[p][pages[p].firstIndex(of: target)!] = key
      result = key
    }
    normalize()
    return result
  }
  public mutating func rename(_ id: String, to text: String) {
    let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, folders[id]?.name != name else { return }
    folders[id]?.name = String(name.prefix(48))
    folders[id]?.automaticName = nil
  }
  public mutating func dissolve(_ id: String) {
    guard let group = folders[id], let p = page(of: id), let i = pages[p].firstIndex(of: id) else {
      return
    }
    pages[p].replaceSubrange(i...i, with: group.apps)
    folders[id] = nil
    normalize()
  }
  public mutating func reorder(_ id: String, in folder: String, to index: Int) {
    guard var items = folders[folder]?.apps, let i = items.firstIndex(of: id) else { return }
    items.remove(at: i)
    items.insert(id, at: min(items.count, max(0, index)))
    folders[folder]?.apps = items
  }
  public mutating func hide(_ id: String) {
    guard folders[id] == nil, page(of: id) != nil || searchOnly.contains(id) else { return }
    detach(id)
    hidden.insert(id)
    normalize()
  }
  public mutating func restore(_ id: String) {
    if hidden.remove(id) != nil { append(id) }
  }
  public mutating func movePage(_ from: Int, to: Int) {
    guard pages.indices.contains(from), pages.indices.contains(to) else { return }
    let row = pages.remove(at: from)
    pages.insert(row, at: to)
  }
}

public struct History: Sendable {
  public private(set) var layout: Layout
  private var previous: [Layout] = []
  private var future: [Layout] = []
  public init(_ value: Layout = Layout()) { layout = value }
  public var canUndo: Bool { !previous.isEmpty }
  public var canRedo: Bool { !future.isEmpty }
  public mutating func edit(_ action: (inout Layout) -> Void) {
    var next = layout
    action(&next)
    guard next != layout else { return }
    previous.append(layout)
    if previous.count > 50 { previous.removeFirst() }
    future.removeAll()
    layout = next
  }
  public mutating func undo() {
    guard let snapshot = previous.popLast() else { return }
    future.append(layout)
    layout = snapshot
  }
  public mutating func redo() {
    guard let snapshot = future.popLast() else { return }
    previous.append(layout)
    layout = snapshot
  }
  public mutating func reconcile(_ ids: [String], capacity: Int) {
    layout.reconcile(ids, capacity: capacity)
    for i in previous.indices { previous[i].reconcile(ids, capacity: capacity) }
    for i in future.indices { future[i].reconcile(ids, capacity: capacity) }
  }

  package mutating func reconcileCatalog(
    _ catalog: [InstalledApp], capacity: Int, hiding: Set<String> = []
  ) {
    layout.reconcileCatalog(catalog, capacity: capacity, hiding: hiding)
    for i in previous.indices {
      previous[i].reconcileCatalog(catalog, capacity: capacity, hiding: hiding)
    }
    for i in future.indices {
      future[i].reconcileCatalog(catalog, capacity: capacity, hiding: hiding)
    }
  }

  // A catalog update is not a user edit. Keep undo and redo snapshots in
  // sync without adding an extra undo step or erasing a custom name.
  package mutating func refreshSuggestedNames(using catalog: [String: InstalledApp]) {
    layout.refreshSuggestedNames(using: catalog)
    for i in previous.indices { previous[i].refreshSuggestedNames(using: catalog) }
    for i in future.indices { future[i].refreshSuggestedNames(using: catalog) }
  }
}
