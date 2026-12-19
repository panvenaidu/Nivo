import NivoKit
import SwiftUI

struct RoundControl: View {
  let symbol: String
  let title: String
  var action: () -> Void
  @State private var hover = false
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 15, weight: .medium))
        .frame(width: 36, height: 36)
        .background(.white.opacity(hover ? 0.22 : 0.09), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
        .contentShape(Circle())
    }.buttonStyle(.plain).focusable(false).onHover { hover = $0 }.help(title).accessibilityLabel(
      title)
  }
}
struct Launcher: View {
  @Bindable var deck: Deck
  @State private var carry: Carry?
  @State private var newName = ""
  @State private var neighborRadius = 0
  @FocusState private var focus: Field?
  enum Field { case search, name }
  var body: some View {
    GeometryReader { geo in
      let home = Grid(geo.size, deck: deck, folder: false)
      let grid = Grid(geo.size, deck: deck, folder: deck.folder != nil)
      ZStack {
        Sky(deck: deck).onTapGesture { deck.escape() }
        if deck.overview {
          PageOverview(deck: deck, geo: geo.size)
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else {
          ZStack {
            if deck.folder != nil {
              tileLayer(home, index: deck.page, home: true)
                .drawingGroup().blur(radius: 18).opacity(0.22).allowsHitTesting(false)
              Color.black.opacity(0.22).onTapGesture { deck.escape() }
            }
            if let folder = deck.folder {
              folderPanel(grid, id: folder)
            } else {
              header(home)
            }
            if deck.visible.isEmpty {
              empty
            } else {
              pageStack(grid)
              dots(grid)
            }
            if let carry {
              HomeTile(
                deck: deck, id: carry.id, edge: grid.edge, width: grid.step.width, selected: false,
                lifted: true
              )
              .scaleEffect(1.1).shadow(radius: 12, y: 8)
              .position(carry.point).allowsHitTesting(false)  // grid: ok drag preview
            }
          }
          .coordinateSpace(name: "launcher")
          .simultaneousGesture(
            drag(grid), including: deck.searching || deck.renaming ? .subviews : .all
          )
          .animation(deck.spring, value: deck.folder)
          .scaleEffect(deck.visibility || !deck.motion ? 1 : 1.075)
        }
        if !deck.notice.isEmpty {
          Text(deck.notice).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.black.opacity(0.78), in: Capsule())
            .position(x: geo.size.width / 2, y: min(geo.size.height - 28, home.dotsY + 42))  // grid: ok anchored toast
            .allowsHitTesting(false)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .animation(deck.spring, value: deck.overview)
      .animation(deck.motion ? .easeOut(duration: 0.18) : nil, value: deck.notice)
    }
    .foregroundStyle(.white).environment(\.colorScheme, .dark).ignoresSafeArea()
    .onChange(of: deck.refreshToken, initial: true) {
      focus = deck.overview || deck.folder != nil ? nil : .search
      carry = nil
    }
    .onChange(of: deck.renaming) { _, editing in
      if editing, let id = deck.folder {
        newName = deck.title(id)
        focus = .name
      } else {
        focus = deck.folder == nil && !deck.overview ? .search : nil
      }
    }
    .onChange(of: deck.folder) {
      focus = deck.renaming ? .name : deck.folder == nil ? .search : nil
    }
    .onChange(of: deck.overview) { focus = deck.overview ? nil : .search }
    .onChange(of: focus) { old, new in
      if old == .name && new != .name && deck.renaming { commitName() }
    }
  }
  func header(_ g: Grid) -> some View {
    ZStack {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.78))
        TextField(
          "", text: $deck.query, prompt: Text("Search apps").foregroundColor(.white.opacity(0.78))
        )
        .textFieldStyle(.plain).autocorrectionDisabled().focused($focus, equals: .search).font(
          .system(size: 15)
        )
        .accessibilityLabel("Search apps").onSubmit { openSelected() }
        if deck.searching {
          Button {
            deck.query = ""
            focus = .search
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
          .buttonStyle(.plain).focusable(false).help("Clear search")
        }
      }
      .padding(.horizontal, 16)
      .frame(width: min(300, g.size.width * 0.42), height: 36)
      .background(.white.opacity(0.12), in: Capsule())
      .overlay(Capsule().strokeBorder(.white.opacity(deck.searching ? 0.42 : 0.19), lineWidth: 1))
      .contentShape(Capsule()).onTapGesture { focus = .search }
      HStack(spacing: 8) {
        if g.size.width >= 760 { Wordmark() }
        Spacer()
        RoundControl(symbol: "square.grid.2x2", title: "Organize pages  ⌘P") { deck.showPages() }
        RoundControl(symbol: "gearshape", title: "Settings  ⌘,") { deck.preferences() }
        RoundControl(symbol: "xmark", title: "Close  Esc") { deck.close() }
      }.padding(.horizontal, 24)
    }.position(x: g.size.width / 2, y: g.headerY)  // grid: ok screen header
  }
  func openSelected() {
    let index = deck.selection ?? 0
    if deck.visible.indices.contains(index) { deck.activate(deck.visible[index]) }
  }
  @ViewBuilder var empty: some View {
    VStack(spacing: 12) {
      if deck.loading {
        ProgressView().controlSize(.large)
      } else {
        Image(systemName: deck.searching ? "magnifyingglass" : "square.grid.2x2").font(
          .system(size: 44))
        Text(deck.searching ? "No matching apps" : "No visible apps").font(.title2.bold())
        if deck.searching {
          Button("Clear search") {
            deck.query = ""
            focus = .search
          }
        } else {
          HStack {
            Button("Refresh") { deck.rescan() }
            Button("Settings…") { deck.preferences() }
          }
        }
      }
    }.buttonStyle(.glass)
  }
  @ViewBuilder func folderPanel(_ g: Grid, id: String) -> some View {
    let box = g.enclosure
    RoundedRectangle(cornerRadius: 44, style: .continuous)
      .fill(
        LinearGradient(
          colors: [Color(rgb: 0x556699).opacity(0.91), Color(rgb: 0x494875).opacity(0.92)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
      ).strokeBorder(.white.opacity(0.24), lineWidth: 1)
      .frame(width: box.width, height: box.height)
      .position(x: box.midX, y: box.midY)  // grid: ok aligned with 3x3 folder slots
      .transition(.opacity.combined(with: .scale(scale: 0.8)))
    HStack(spacing: 12) {
      if deck.renaming {
        TextField("Folder name", text: $newName).textFieldStyle(.plain)
          .multilineTextAlignment(.center).focused($focus, equals: .name)
          .onSubmit { commitName() }.padding(.vertical, 4)
          .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
        RoundControl(symbol: "checkmark", title: "Save name") { commitName() }
      } else {
        Button {
          deck.renaming = true
        } label: {
          HStack(spacing: 8) {
            Text(deck.title(id)).lineLimit(1)
            Image(systemName: "pencil").font(.system(size: 16)).opacity(0.65)
          }
        }.buttonStyle(.plain).focusable(false).help("Rename folder")
      }
    }.font(.system(size: 28, weight: .semibold)).frame(width: box.width)
      .position(x: g.size.width / 2, y: g.headerY)  // grid: ok folder title
  }
  func commitName() {
    guard let id = deck.folder else { return }
    deck.edit { $0.rename(id, to: newName) }
    deck.renaming = false
  }
  func pageStack(_ g: Grid) -> some View {
    let last = max(0, deck.count - 1)
    let first = min(max(0, deck.current - 1), max(0, last - 2))
    let current = min(last, max(0, deck.current))
    let indices = max(first, current - neighborRadius)...min(last, first + 2, current + neighborRadius)
    let stride = g.folder ? g.enclosure.width : g.size.width
    return ZStack {
      ForEach(indices, id: \.self) { p in
        tileLayer(g, index: p)
          .offset(x: CGFloat(p) * stride)  // grid: ok page origin
          .allowsHitTesting(p == deck.current)
          .accessibilityHidden(p != deck.current)
      }
    }
    .modifier(PageTranslation(deck: deck, stride: stride))
    .frame(width: stride, height: g.size.height)
    .clipped()
    .transition(.opacity)
    .task {
      // Commit the opening page first. Prepare neighbors in separate turns.
      guard neighborRadius < 2 else { return }
      for n in (neighborRadius + 1)...2 {
        do { try await Task.sleep(for: .milliseconds(48)) } catch { return }
        neighborRadius = n
      }
    }
  }
  func tileLayer(_ g: Grid, index: Int, home: Bool = false) -> some View {
    let row = deck.slots(index, home: home)
    let active = index == deck.current && !home
    let selected = active ? deck.selection : nil
    let target = active ? carry.flatMap { g.slot($0.point) } : nil
    let offset = g.folder ? (g.size.width - g.enclosure.width) / 2 : 0
    return ZStack(alignment: .topLeading) {
      ForEach(Array(row.enumerated()), id: \.element) { i, id in
        let pos = g.center(i)
        let over = target == i && id != carry?.id
        let combine =
          over && !g.folder
          && carry.map { g.middle($0.point, index: i) && deck.layout.folders[$0.id] == nil } == true
        HomeTile(
          deck: deck, id: id, edge: g.edge, width: g.step.width - 8,
          selected: selected == i, highlighted: combine, backgroundOnly: home
        )
        .opacity(carry?.id == id ? 0.20 : 1)
        .onTapGesture { if carry == nil { deck.activate(id) } }
        .contextMenu { AppMenu(deck: deck, id: id) }
        .position(x: pos.x - offset, y: pos.y)  // grid: ok grid centers shared with hit testing
        if over && !combine, let c = carry {
          let sign: CGFloat = c.point.x >= pos.x ? 1 : -1
          Capsule().fill(.white).frame(width: 4, height: g.edge)
            .position(x: pos.x - offset + sign * (g.step.width - 8) / 2, y: pos.y - 12)  // grid: ok insertion guide
        }
      }
    }.frame(
      width: g.folder ? g.enclosure.width : g.size.width, height: g.size.height,
      alignment: .topLeading)
  }
  @ViewBuilder func dots(_ g: Grid) -> some View {
    let n = deck.count
    if n > 1 {
      HStack(spacing: 0) {
        ForEach(0..<n, id: \.self) { i in
          Button {
            deck.changePage(i)
          } label: {
            Circle().fill(.white.opacity(deck.current == i ? 1 : 0.42))
              .frame(width: 8, height: 8)
              .scaleEffect(carry.map { g.dotIndex($0.point, count: n) == i } == true ? 1.85 : 1)
              .frame(width: g.dotStep(n), height: 32)
              .contentShape(Rectangle())
          }.buttonStyle(.plain).focusable(false).accessibilityLabel("Page \(i+1) of \(n)")
        }
      }
      .position(x: g.size.width / 2, y: g.dotsY)  // grid: ok aligned with page drop targets
    }
  }
  func drag(_ grid: Grid) -> some Gesture {
    DragGesture(minimumDistance: 6, coordinateSpace: .named("launcher"))
      .onChanged { value in
        guard !deck.searching && !deck.renaming else { return }
        if carry == nil, let i = grid.slot(value.startLocation), deck.visible.indices.contains(i) {
          let c = grid.center(i)
          guard abs(c.y - value.startLocation.y) < grid.edge / 2 + 14,
            abs(c.x - value.startLocation.x) < grid.step.width / 2 - 4
          else { return }
          carry = Carry(id: deck.visible[i], start: value.startLocation, point: value.location)
        }
        carry?.point = value.location
      }.onEnded { value in
        if var item = carry {
          item.point = value.location
          carry = nil
          withAnimation(deck.spring) { deck.drop(item, grid: grid) }
        }
      }
  }
}

/// Isolate the interactive translation from the grid's layout dependencies.
private struct PageTranslation: ViewModifier {
  let deck: Deck
  let stride: CGFloat
  func body(content: Content) -> some View {
    content.offset(x: deck.swipe - CGFloat(deck.current) * stride)  // grid: ok swipe offset
  }
}
