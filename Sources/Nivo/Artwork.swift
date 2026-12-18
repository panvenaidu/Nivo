import NivoKit
import SwiftUI

struct Sky: View {
  let deck: Deck
  @Environment(\.accessibilityReduceTransparency) var reduce
  var palette: [Color] {
    switch deck.prefs.backdrop {
    case .desktop, .aurora:
      return [
        0x194255, 0x117978, 0x387b8c, 0x4533a0, 0x343da9, 0x167783, 0x191d48, 0x4d2d94, 0x195064,
      ].map(Color.init(rgb:))
    case .sunset:
      return [
        0x312864, 0x5e409c, 0x334896, 0x993466, 0xc45357, 0x943787, 0x371b45, 0x682862, 0x332459,
      ].map(Color.init(rgb:))
    case .graphite:
      return [
        0x494954, 0x4c5061, 0x262833, 0x232938, 0x363a44, 0x1d1f27, 0x14161e, 0x1d2029, 0x101217,
      ].map(Color.init(rgb:))
    }
  }
  var body: some View {
    GeometryReader { geo in
      ZStack {
        MeshGradient(
          width: 3, height: 3,  // grid: ok control point count
          points: [
            [0, 0], [0.38, 0], [1, 0], [0, 0.46], [0.32, 0.33], [1, 0.78], [0, 1], [0.60, 1],
            [1, 1],
          ], colors: palette)
        if deck.prefs.backdrop == .desktop, let image = deck.wallpaper {
          Image(nsImage: image).resizable().scaledToFill()
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        LinearGradient(
          colors: [.black.opacity(0.10), .clear, .black.opacity(0.16)], startPoint: .top,
          endPoint: .bottom)
        Color.black.opacity(deck.prefs.dim)
      }.frame(width: geo.size.width, height: geo.size.height).clipped()
    }.ignoresSafeArea()
  }
}
extension Color {
  init(rgb: Int) {
    self.init(
      red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}
struct LiveClock: View {
  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      Canvas { g, size in
        let r = size.width / 2
        g.translateBy(x: r, y: r)
        g.fill(
          Path(
            roundedRect: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), cornerRadius: r * 0.46,
            style: .continuous), with: .color(.white))
        for i in 1...12 {
          let angle = Double(i) * Double.pi / 6
          let text = Text(String(i)).font(.system(size: r * 0.34, weight: .medium)).foregroundColor(
            .black)
          g.draw(text, at: CGPoint(x: sin(angle) * r * 0.76, y: -cos(angle) * r * 0.76))
        }
        let t = Calendar.current.dateComponents([.hour, .minute, .second], from: context.date)
        let seconds = Double(t.second ?? 0)
        let minutes = Double(t.minute ?? 0) + seconds / 60
        func hand(_ units: Double, _ length: CGFloat, _ width: CGFloat, _ color: Color) {
          let a = units * 2 * .pi
          var path = Path()
          path.move(to: CGPoint(x: -sin(a) * r * 0.12, y: cos(a) * r * 0.12))
          path.addLine(to: CGPoint(x: sin(a) * r * length, y: -cos(a) * r * length))
          g.stroke(
            path, with: .color(color), style: StrokeStyle(lineWidth: r * width, lineCap: .round))
        }
        hand((Double(t.hour ?? 0) + minutes / 60) / 12, 0.46, 0.086, .black)
        hand(minutes / 60, 0.71, 0.056, .black)
        hand(seconds / 60, 0.91, 0.031, .orange)
        g.fill(
          Path(
            ellipseIn: CGRect(x: -r * 0.067, y: -r * 0.067, width: r * 0.134, height: r * 0.134)),
          with: .color(.orange))
      }
    }
  }
}
struct LiveDate: View {
  var edge: CGFloat
  var body: some View {
    TimelineView(.everyMinute) { c in
      VStack(spacing: 0) {
        Text(c.date.formatted(.dateTime.weekday(.abbreviated))).font(
          .system(size: edge * 0.20, weight: .semibold)
        )
        .foregroundStyle(Color(rgb: 0xe7343d))
        Text(c.date.formatted(.dateTime.day())).font(.system(size: edge * 0.57, weight: .light))
          .foregroundStyle(.black).frame(height: edge * 0.57)
      }.frame(width: edge, height: edge)
        .background(.white, in: RoundedRectangle(cornerRadius: edge * 0.23, style: .continuous))
    }
  }
}
struct Artwork: View {
  let deck: Deck
  let id: String
  let edge: CGFloat
  var miniature = false
  @ViewBuilder var source: some View {
    let bundle = id.lowercased()
    if deck.prefs.live && !miniature && bundle == "com.apple.ical" {
      LiveDate(edge: edge)
    } else if deck.prefs.live && !miniature
      && (bundle == "com.apple.clock" || bundle == "com.apple.mobiletimer")
    {
      LiveClock()
    } else {
      Image(nsImage: deck.icon(id)).resizable().interpolation(.high)
        .frame(width: edge * 1.235, height: edge * 1.235)
    }
  }
  var body: some View {
    ZStack {
      if let folder = deck.layout.folders[id] {
        let side = edge * 0.224
        let tile = RoundedRectangle(cornerRadius: edge * 0.245, style: .continuous)
        tile.fill(.white.opacity(0.22))
        tile.strokeBorder(.white.opacity(0.32), lineWidth: 1)
        ForEach(Array(folder.apps.prefix(9).enumerated()), id: \.element) { i, app in
          Image(nsImage: deck.icon(app)).resizable().interpolation(.high)
            .frame(width: side * 1.24, height: side * 1.24)
            .offset(x: CGFloat(i % 3 - 1) * edge * 0.276, y: CGFloat(i / 3 - 1) * edge * 0.276)  // grid: ok nine-icon preview
        }
      } else if deck.prefs.style == .normal {
        source
      } else {
        let tile = RoundedRectangle(cornerRadius: edge * 0.23, style: .continuous)
        let tint = deck.prefs.style == .tinted
        tile.fill(tint ? Color(rgb: 0x201c4c).opacity(0.9) : .white.opacity(0.10))
        source.opacity(tint ? 0.98 : 0.86)
        tile.fill(
          LinearGradient(
            colors: [.white.opacity(0.28), .clear, .white.opacity(0.10)], startPoint: .topLeading,
            endPoint: .bottomTrailing))
        tile.strokeBorder(.white.opacity(0.5), lineWidth: 1)
      }
    }
    .frame(width: edge, height: edge)
    .compositingGroup()
    .clipShape(
      RoundedRectangle(
        cornerRadius: deck.prefs.style == .normal ? 0 : edge * 0.23, style: .continuous)
    )
    .shadow(color: .black.opacity(miniature ? 0.08 : 0.2), radius: miniature ? 1 : 3, y: 2)
  }
}
struct HomeTile: View {
  let deck: Deck
  let id: String
  let edge: CGFloat
  let width: CGFloat
  let selected: Bool
  var highlighted: Bool = false
  var lifted: Bool = false
  var backgroundOnly: Bool = false
  @State private var hovering = false
  var body: some View {
    let fresh = deck.fresh.contains(id)
    let running = deck.prefs.running && deck.running.contains(id)
    VStack(spacing: max(6, edge * 0.104)) {
      Artwork(deck: deck, id: id, edge: edge)
        .overlay(alignment: .topTrailing) {
          if let badge = deck.badges[id], deck.prefs.badges {
            Text(badge).font(.system(size: edge * 0.20, weight: .semibold))
              .padding(.horizontal, 4).frame(minWidth: edge * 0.33, minHeight: edge * 0.33)
              .background(.red, in: Capsule()).offset(x: edge * 0.09, y: -edge * 0.09)  // grid: ok corner badge
          }
        }
        .background {
          if selected || highlighted {
            RoundedRectangle(cornerRadius: edge * 0.29, style: .continuous)
              .fill(.white.opacity(highlighted ? 0.34 : 0.20))
              .stroke(.white.opacity(0.74), lineWidth: 1.5).padding(-6)  // grid: ok selection halo
          }
        }
        .scaleEffect(highlighted ? 1.09 : hovering && !lifted ? 1.055 : 1)
        .animation(deck.motion ? .easeOut(duration: 0.12) : nil, value: hovering)
        .animation(deck.spring, value: highlighted)
      if !backgroundOnly && (deck.prefs.labels || deck.searching || deck.layout.folders[id] != nil) {
        HStack(spacing: 4) {
          if fresh || running {
            Circle().fill(fresh ? Color.cyan : .white.opacity(0.94)).frame(
              width: fresh ? 7 : 4, height: fresh ? 7 : 4)
          }
          Text(deck.title(id)).font(.system(size: min(14, max(11, edge * 0.167)), weight: .medium))
            .lineLimit(1).truncationMode(.middle)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.8), radius: 2, y: 1)
        .frame(maxWidth: width - 8)
      } else if !backgroundOnly && (fresh || running) {
        Circle().fill(fresh ? Color.cyan : .white).frame(width: 8, height: 8)
      }
    }
    .frame(width: width, height: edge + 28, alignment: .top)
    .contentShape(Rectangle())
    .onHover { hovering = $0 }
    .help(deck.title(id))
    .accessibilityElement(children: .ignore).accessibilityLabel(deck.title(id))
    .accessibilityAddTraits(.isButton).accessibilityAction { deck.activate(id) }
  }
}

/// Use a small, cached luminance map to shade third-party icons consistently
/// without changing the system appearance or replacing any app's artwork.
enum Frost {
  static func make(_ source: NSImage, style: Style) -> NSImage {
    let side = 224
    guard
      let ctx = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let data = ctx.data?.assumingMemoryBound(to: UInt8.self)
    else { return source }
    var rect = CGRect(x: 0, y: 0, width: side, height: side)
    guard let raw = source.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
      return source
    }
    ctx.interpolationQuality = .high
    ctx.draw(raw, in: CGRect(x: 0, y: 0, width: side, height: side))
    let tinted = style == .tinted
    for p in stride(from: 0, to: side * side * 4, by: 4) {
      let a = Double(data[p + 3])
      if a < 1 { continue }
      let r = Double(data[p])
      let g = Double(data[p + 1])
      let b = Double(data[p + 2])
      let saturation = (max(r, g, b) - min(r, g, b)) / a
      let luma = (r * 0.29 + g * 0.58 + b * 0.13) / a
      let v = min(1, max(0, (luma - 0.45) * 1.33 + 0.47 - saturation * 0.28))
      let alpha = tinted ? a : a * (0.24 + 0.67 * v)
      data[p] = UInt8(clamping: Int(alpha * (tinted ? 0.12 + 0.67 * v : 0.51 + 0.49 * v)))
      data[p + 1] = UInt8(clamping: Int(alpha * (tinted ? 0.09 + 0.69 * v : 0.59 + 0.41 * v)))
      data[p + 2] = UInt8(clamping: Int(alpha * (tinted ? 0.36 + 0.64 * v : 0.74 + 0.26 * v)))
      data[p + 3] = UInt8(clamping: Int(alpha))
    }
    guard let cg = ctx.makeImage() else { return source }
    return NSImage(cgImage: cg, size: NSSize(width: side, height: side))
  }
}
