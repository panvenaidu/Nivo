import Foundation

public struct Term: Sendable {
  public let id: String
  let name: String
  let initials: String
  private let boundaries: String
  let words: [String]
  public init(_ id: String, _ title: String) {
    self.id = id
    words = Self.clean(title).components(separatedBy: CharacterSet.alphanumerics.inverted).filter {
      !$0.isEmpty
    }
    name = words.joined()
    initials = String(words.compactMap(\.first))
    // Recognize the start of an internal word in names such as MainStage.
    var caps = ""
    for (left, right) in zip(title, title.dropFirst())
    where left.isLowercase && right.isUppercase {
      caps.append(right)
    }
    boundaries = initials + Self.clean(caps)
  }
  static func clean(_ s: String) -> String {
    s.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current
    ).lowercased()
  }
  public static func find(_ query: String, in terms: [Term], usage: [String: Int]) -> [String] {
    let q = Term("", query).name
    guard !q.isEmpty else { return [] }
    // For a single letter, give the leading app in the catalog a modest
    // head start. Launch history can still promote a frequently used match.
    let lead = q.count == 1 ? terms.first { $0.name.hasPrefix(q) }?.id : nil
    let matches = terms.compactMap { term -> (String, Int, String)? in
      guard let score = term.score(q) else { return nil }
      let boost = min(24, Int(6 * log2(Double(max(0, usage[term.id, default: 0])) + 1)))
      return (term.id, score + boost + (term.id == lead ? 10 : 0), term.name)
    }
    // Keep fuzzy matches as a fallback. A literal match such as Siri should
    // not share its result page with an unrelated subsequence.
    let strong = matches.filter { $0.1 >= 300 }
    return (strong.isEmpty ? matches : strong).sorted { a, b in
      if a.1 != b.1 { return a.1 > b.1 }
      return a.2 == b.2 ? a.0 < b.0 : a.2 < b.2
    }.map { $0.0 }
  }
  func score(_ q: String) -> Int? {
    if name == q { return 500 }
    if name.hasPrefix(q) { return 400 - min(40, name.count - q.count) }
    if q.count == 1 {
      if boundaries.contains(q) { return 340 - min(36, name.count) }
      return name.contains(q) ? 240 : nil
    }
    if initials == q { return 360 }
    if words.contains(where: { $0.hasPrefix(q) }) { return 340 }
    if name.contains(q) { return 300 }
    guard q.count >= 2, q.count <= 64 else { return nil }
    if q.count >= 3 {
      let threshold = q.count > 5 ? 2 : 1
      for candidate in [name] + words where abs(candidate.count - q.count) <= threshold {
        let d = Self.distance(Array(q), Array(candidate))
        if d <= threshold { return 275 - 20 * d }
      }
    }
    var chars = q[...]
    for c in name where chars.first == c { chars = chars.dropFirst() }
    return chars.isEmpty ? 180 - min(80, name.count) : nil
  }
  // Optimal string alignment distance counts a transposed pair as one typo.
  static func distance(_ a: [Character], _ b: [Character]) -> Int {
    var last = Array(0...b.count)
    var older = last
    for i in a.indices {
      var row = [i + 1]
      for j in b.indices {
        var cost = min(row[j] + 1, last[j + 1] + 1, last[j] + (a[i] == b[j] ? 0 : 1))
        if i > 0 && j > 0 && a[i] == b[j - 1] && a[i - 1] == b[j] {
          cost = min(cost, older[j - 1] + 1)
        }
        row.append(cost)
      }
      older = last
      last = row
    }
    return last[b.count]
  }
}
