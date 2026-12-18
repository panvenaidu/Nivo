import SwiftUI

struct PageOverview: View {
  var deck: Deck
  let geo: CGSize
  @State private var hovered: Int?
  var body: some View {
    let count = deck.layout.pages.count
    let columns = max(1, min(4, Int(geo.width / 340), count))
    let w = min(368, (geo.width - 80) / CGFloat(columns) - 24)
    VStack(spacing: 20) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text("Pages").font(.system(size: 28, weight: .bold))
          Text("Drag a page to rearrange it, or click to open it.").foregroundStyle(
            .white.opacity(0.8))
        }
        Spacer()
        Button("Done") { deck.escape() }.buttonStyle(.glass).controlSize(.large)
      }
      ScrollView {
        LazyVGrid(
          columns: Array(repeating: GridItem(.fixed(w), spacing: 24), count: columns), spacing: 20
        ) {
          ForEach(Array(deck.layout.pages.enumerated()), id: \.element) { i, row in
            preview(i, row, width: w)
          }
        }.padding(.vertical, 8)
      }
    }
    .frame(width: max(560, (w + 24) * CGFloat(columns) - 24))
    .padding(.top, deck.safeTop + 32).padding(.bottom, deck.safeBottom + 16)
  }
  func preview(_ i: Int, _ row: [String], width: CGFloat) -> some View {
    let n = deck.prefs.density.columns
    let size = (width - 40) / CGFloat(n)
    let highlight = hovered == i || deck.page == i
    return VStack(spacing: 8) {
      ZStack(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
          .fill(.white.opacity(hovered == i ? 0.24 : 0.12))
          .strokeBorder(.white.opacity(highlight ? 0.9 : 0.18), lineWidth: highlight ? 2 : 1)
        ForEach(Array(row.enumerated()), id: \.element) { j, id in
          Artwork(deck: deck, id: id, edge: size * 0.66, miniature: true)
            .position(  // grid: ok scaled grid
              x: 20 + size * (CGFloat(j % n) + 0.5), y: 16 + size * 0.9 * (CGFloat(j / n) + 0.5))
        }
      }
      .frame(width: width, height: 32 + size * 0.9 * CGFloat(deck.prefs.density.rows))
      .contentShape(Rectangle()).onTapGesture {
        deck.page = i
        deck.escape()
      }
      .draggable("nivo-page-\(i)")
      .dropDestination(for: String.self) { items, _ in
        guard let text = items.first, text.hasPrefix("nivo-page-"),
          let from = Int(text.dropFirst("nivo-page-".count)),
          deck.layout.pages.indices.contains(from)
        else { return false }
        reorder(from, i)
        return true
      } isTargeted: { active in
        hovered = active ? i : nil
      }
      HStack(spacing: 16) {
        Button {
          reorder(i, i - 1)
        } label: {
          Image(systemName: "chevron.left")
        }.disabled(i == 0).help("Move page left")
        Button("Page \(i+1)") {
          deck.page = i
          deck.escape()
        }.font(.headline)
        Button {
          reorder(i, i + 1)
        } label: {
          Image(systemName: "chevron.right")
        }.disabled(i == deck.layout.pages.count - 1).help("Move page right")
      }.buttonStyle(.plain)
    }
  }
  func reorder(_ from: Int, _ to: Int) {
    guard from != to else { return }
    withAnimation(deck.spring) {
      deck.edit { $0.movePage(from, to: to) }
      deck.page = to
      deck.save()
    }
  }
}
