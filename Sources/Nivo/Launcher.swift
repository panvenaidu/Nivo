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
  var panel = false
  @State private var carry: Carry?
  @State private var neighborRadius = 0
  @State private var editingSearch = false
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @FocusState private var focused: Bool

  var body: some View {
    GeometryReader { geo in
      let grid = Grid(geo.size, deck: deck, folder: panel)
      ZStack {
        Color.clear.contentShape(Rectangle()).onTapGesture { deck.escape() }
        if deck.overview && !panel {
          PageOverview(deck: deck, geo: geo.size)
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else {
          ZStack {
            if panel {
              folderPanel(grid)
            } else {
              header(grid)
            }
            if !panel && deck.folder == nil && deck.visible.isEmpty {
              empty
            } else {
              pageStack(grid)
              dots(grid)
            }
            if let carry {
              HomeTile(
                deck: deck, id: carry.id, edge: grid.edge, width: grid.step.width, selected: false
              )
              .scaleEffect(1.1).shadow(radius: 12, y: 8)
              .position(carry.point).allowsHitTesting(false)  // grid: ok drag preview
            }
          }
          .coordinateSpace(name: "launcher")
          .simultaneousGesture(
            drag(grid), including: deck.searching || deck.renaming ? .subviews : .all
          )
        }
        if !deck.notice.isEmpty && panel == (deck.folder != nil) {
          Text(deck.notice).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.black.opacity(0.78), in: Capsule())
            .position(x: geo.size.width / 2, y: min(geo.size.height - 28, grid.dotsY + 42))  // grid: ok anchored toast
            .allowsHitTesting(false)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .animation(deck.spring, value: deck.overview)
      .animation(deck.motion ? .easeOut(duration: 0.18) : nil, value: deck.notice)
    }
    .allowsHitTesting(panel == (deck.folder != nil))
    .accessibilityHidden(panel != (deck.folder != nil))
    .foregroundStyle(.white).environment(\.colorScheme, .dark).ignoresSafeArea()
    .onChange(of: deck.shown) { if !deck.shown { focused = false } }
    .onChange(of: deck.refreshToken, initial: true) {
      focusSearch()
      carry = nil
      editingSearch = false
    }
    .onChange(of: deck.query) { _, text in
      if text.isEmpty { editingSearch = false }
    }
    .onChange(of: deck.folder) { focusSearch() }
    .onChange(of: deck.overview) { focusSearch() }
  }
  private func focusSearch() {
    focused = !panel && deck.shown && !deck.overview && deck.folder == nil
  }
  func header(_ g: Grid) -> some View {
    let active = deck.folder == nil && (deck.searching || editingSearch)
    return ZStack {
      // Keep a real field focused for immediate typing, IME and paste. The
      // caret stays out of the centered resting label until the first edit.
      ZStack {
        if deck.folder == nil {
          HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
            TextField("", text: $deck.query)
              .textFieldStyle(.plain).autocorrectionDisabled()
              .focused($focused)
              .accessibilityLabel("Search apps").onSubmit { openSelected() }
            if deck.searching {
              Button {
                deck.query = ""
                editingSearch = false
                focused = true
              } label: {
                Image(systemName: "xmark.circle.fill")
              }
              .buttonStyle(.plain).focusable(false).help("Clear search")
              .accessibilityLabel("Clear search")
            }
          }
          .opacity(active ? 1 : 0.001)
          .allowsHitTesting(active)
        }
        if !active {
          HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14))
            Text("App Library")
          }
          .fixedSize()
          .foregroundStyle(.white.opacity(0.90))
          .padding(.trailing, 4).padding(.bottom, 1)
          .accessibilityHidden(true)
        }
      }
      .font(LauncherStyle.searchFont)
      .padding(.horizontal, 12)
      .frame(
        width: min(LauncherStyle.searchWidth, g.size.width * 0.42),
        height: LauncherStyle.searchHeight
      )
      .background {
        if reduceTransparency {
          Capsule().fill(Color(rgb: 0x373739))
        } else {
          // The live background is already blurred. A translucent rim keeps the
          // search field sharp during a zoom without another backdrop filter.
          Capsule()
            .fill(
              LinearGradient(
                stops: [
                  .init(color: .white.opacity(0.21), location: 0),
                  .init(color: .white.opacity(0.145), location: 0.08),
                  .init(color: .white.opacity(0.13), location: 0.32),
                  .init(color: .white.opacity(0.13), location: 0.68),
                  .init(color: .white.opacity(0.145), location: 0.92),
                  .init(color: .white.opacity(0.21), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            )
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        }
      }
      .contentShape(Capsule()).onTapGesture {
        editingSearch = true
        focused = true
      }
      HStack {
        Spacer()
        Button(action: deck.preferences) {
          Image(systemName: "gearshape")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.white.opacity(0.76))
            .frame(width: 36, height: 36).contentShape(Circle())
        }
        .buttonStyle(.plain).focusable(false)
        .help("Settings  ⌘,").accessibilityLabel("Settings")
        .contextMenu {
          Button("Organize Pages") { deck.showPages() }
          Button("Settings…") { deck.preferences() }
          Button("Close") { deck.close() }
        }
      }.padding(.horizontal, 28)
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
            focused = true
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
  func folderPanel(_ g: Grid) -> some View {
    let box = g.enclosure
    let shape = RoundedRectangle(cornerRadius: 80 * g.scale, style: .continuous)
    return Group {
      if reduceTransparency {
        shape.fill(Color(rgb: 0x39393e))
      } else {
        shape.fill(.clear).glassEffect(.clear, in: shape)
      }
    }
    .frame(width: box.width, height: box.height)
    .contentShape(shape)
    .onTapGesture { deck.finishRename() }
    .position(x: box.midX, y: box.midY)  // grid: ok shared folder geometry
  }

  func pageStack(_ g: Grid) -> some View {
    let behind = !g.folder && deck.folder != nil
    let last = max(0, (behind ? deck.layout.pages.count : deck.count) - 1)
    let current = min(last, max(0, behind ? deck.page : deck.current))
    let first = min(max(0, current - 1), max(0, last - 2))
    // Only observe the interactive offset while preparing the first neighbor.
    // After that, PageTranslation handles it without invalidating every tile.
    let radius = neighborRadius > 0 ? neighborRadius : (deck.swipe == 0 ? 0 : 1)
    let indices = max(first, current - radius)...min(last, first + 2, current + radius)
    let stride = g.folder ? g.enclosure.width : g.size.width
    return ZStack {
      ForEach(indices, id: \.self) { p in
        tileLayer(g, index: p, home: behind)
          .modifier(
            PageCompositing(folder: g.folder, cutout: sourceBounds(g, page: p, behind: behind))
          )
          .offset(x: CGFloat(p) * stride)  // grid: ok page origin
          .allowsHitTesting(p == current)
          .accessibilityHidden(p != current)
      }
    }
    .modifier(PageTranslation(deck: deck, stride: stride, behind: behind))
    .frame(width: stride, height: g.size.height)
    .clipped()
    .transition(.opacity)
    .task(id: deck.shown) {
      guard deck.shown else { return }
      // Keep app lookups for adjacent pages out of the opening transition.
      guard neighborRadius < 2 else { return }
      if deck.motion {
        let delay = g.folder ? LauncherStyle.folderOpenTime : LauncherStyle.openTime
        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      }
      while neighborRadius < 2 {
        do { try await Task.sleep(for: .milliseconds(48)) } catch { return }
        // A folder may have prepared neighbors during the opening delay.
        guard neighborRadius < 2 else { return }
        neighborRadius += 1
      }
    }
  }
  // Cut the selected slot out of the composed page so its icon cannot
  // show through the expanding folder. The other icons keep their textures.
  private func sourceBounds(_ g: Grid, page: Int, behind: Bool) -> CGRect? {
    guard behind, page == deck.page, let id = deck.folder,
      let index = deck.slots(page, home: true).firstIndex(of: id)
    else { return nil }
    let center = g.center(index)
    return CGRect(
      x: center.x - g.step.width / 2, y: center.y - g.step.height / 2,
      width: g.step.width, height: g.step.height)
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
          selected: selected == i, highlighted: combine, backgroundOnly: home && !deck.prefs.labels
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
    let behind = !g.folder && deck.folder != nil
    let n = behind ? deck.layout.pages.count : deck.count
    let current = behind ? deck.page : deck.current
    if n > 1 {
      HStack(spacing: 0) {
        ForEach(0..<n, id: \.self) { i in
          Button {
            deck.changePage(i, animated: false)
          } label: {
            Circle().fill(current == i ? LauncherStyle.label : LauncherStyle.inactiveDot)
              .frame(width: 8, height: 8)
              .scaleEffect(carry.map { g.dotIndex($0.point, count: n) == i } == true ? 1.85 : 1)
              .frame(width: g.dotStep(n), height: 32)
              .contentShape(Rectangle())
          }.buttonStyle(.plain).focusable(false).accessibilityLabel("Page \(i+1) of \(n)")
        }
      }
      .position(x: g.folder ? g.enclosure.midX : g.size.width / 2, y: g.dotsY)  // grid: ok aligned with page drop targets
    }
  }
  func drag(_ grid: Grid) -> some Gesture {
    DragGesture(minimumDistance: 6, coordinateSpace: .named("launcher"))
      .onChanged { value in
        guard !deck.searching && !deck.renaming else { return }
        if carry == nil, let i = grid.slot(value.startLocation), deck.visible.indices.contains(i) {
          let c = grid.center(i)
          guard abs(c.y - value.startLocation.y) < grid.edge / 2 + 14,
            abs(c.x - value.startLocation.x) < min(grid.step.width - 8, grid.edge + 36) / 2
          else { return }
          carry = Carry(id: deck.visible[i], start: value.startLocation, point: value.location)
        }
        carry?.point = value.location
      }.onEnded { value in
        if var item = carry {
          item.point = value.location
          carry = nil
          let before = deck.layout
          withAnimation(deck.spring) { deck.drop(item, grid: grid) }
          if before != deck.layout && !deck.renaming { deck.feedback() }
        }
      }
  }
}

/// Isolate the interactive translation from the grid's layout dependencies.
private struct PageTranslation: ViewModifier {
  let deck: Deck
  let stride: CGFloat
  let behind: Bool
  func body(content: Content) -> some View {
    let offset = behind ? -CGFloat(deck.page) * stride : deck.swipe - CGFloat(deck.current) * stride
    content.offset(x: offset)  // grid: ok interactive swipe and page alignment
  }
}

/// The title fades in place while the panel expands from its tile.
struct FolderHeading: View {
  @Bindable var deck: Deck
  let id: String
  let scale: CGFloat
  @FocusState private var focused: Bool
  var body: some View {
    HStack(spacing: 12) {
      if deck.renaming {
        TextField("Folder name", text: $deck.draftName)
          .textFieldStyle(.plain).focused($focused)
          .onSubmit { deck.finishRename() }.padding(.horizontal, 8)
          .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 12))
        RoundControl(symbol: "checkmark", title: "Save name") { deck.finishRename() }
      } else {
        Button {
          deck.renaming = true
        } label: {
          Text(deck.title(id)).lineLimit(1).minimumScaleFactor(0.52)
            .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
        }.buttonStyle(.plain).focusable(false).help("Rename folder")
        Spacer(minLength: 0)
      }
    }
    .font(LauncherStyle.titleFont(scale))
    .foregroundStyle(.white).environment(\.colorScheme, .dark)
    .task(id: deck.renaming) {
      // Relinquish the search editor before asking for the folder editor.
      if deck.renaming { await Task.yield() }
      guard !Task.isCancelled else { return }
      focused = deck.renaming
    }
    .onChange(of: focused) { old, new in
      if old && !new { deck.finishRename() }
    }
  }
}

/// Keep each home page in one drawing group before, during and after the
/// folder zoom. This avoids a color shift on the final frame and leaves
/// the search field, glass panel and drag preview outside that group.
private struct PageCompositing: ViewModifier {
  let folder: Bool
  let cutout: CGRect?

  @ViewBuilder func body(content: Content) -> some View {
    if folder {
      content
    } else {
      content.drawingGroup().clipShape(PageOutline(cutout: cutout), style: FillStyle(eoFill: true))
    }
  }
}

private nonisolated struct PageOutline: Shape {
  let cutout: CGRect?
  func path(in rect: CGRect) -> Path {
    var path = Path(rect)
    if let cutout { path.addRect(cutout) }
    return path
  }
}
