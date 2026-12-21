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
        if deck.prefs.backdrop == .desktop {
          if reduce {
            Color(rgb: 0x24252a)
          } else {
            Color.black.opacity(0.16)
          }
        } else {
          MeshGradient(
            width: 3, height: 3,  // grid: ok control point count
            points: [
              [0, 0], [0.38, 0], [1, 0], [0, 0.46], [0.32, 0.33], [1, 0.78], [0, 1], [0.60, 1],
              [1, 1],
            ], colors: palette)
          LinearGradient(
            colors: [.black.opacity(0.10), .clear, .black.opacity(0.16)], startPoint: .top,
            endPoint: .bottom)
        }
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
    TimelineView(.everyMinute) { context in
      Canvas { g, size in
        let r = size.width / 2
        g.translateBy(x: r, y: r)
        g.fill(
          Path(
            roundedRect: CGRect(x: -r, y: -r, width: r * 2, height: r * 2),
            cornerRadius: r * 0.46, style: .continuous), with: .color(.white))
        func line(_ angle: Double, _ from: Double, _ to: Double, _ width: Double, _ color: Color) {
          var path = Path()
          path.move(to: CGPoint(x: sin(angle) * r * from, y: -cos(angle) * r * from))
          path.addLine(to: CGPoint(x: sin(angle) * r * to, y: -cos(angle) * r * to))
          g.stroke(
            path, with: .color(color), style: StrokeStyle(lineWidth: r * width, lineCap: .round))
        }
        for i in 0..<60 {
          let angle = Double(i) * Double.pi / 30
          let end = 0.88 / pow(pow(abs(sin(angle)), 8) + pow(abs(cos(angle)), 8), 0.125)
          let hour = i.isMultiple(of: 5)
          line(
            angle, hour ? 0.71 : end - 0.11, end, hour ? 0.030 : 0.021,
            .black.opacity(hour ? 0.68 : 0.22))
          if i.isMultiple(of: 15) {
            let text = Text(String(i == 0 ? 12 : i / 5))
              .font(.system(size: r * 0.27, weight: .semibold))
              .foregroundColor(.black.opacity(0.70))
            g.draw(text, at: CGPoint(x: sin(angle) * r * 0.56, y: -cos(angle) * r * 0.55))
          }
        }
        let t = Calendar.current.dateComponents([.hour, .minute], from: context.date)
        let minutes = Double(t.minute ?? 0)
        for (position, length) in [
          ((Double(t.hour ?? 0) + minutes / 60) / 12, 0.47),
          (minutes / 60, 0.74),
        ] {
          let angle = position * 2 * Double.pi
          line(angle, 0, length, 0.035, .black)
          line(angle, 0.16, length, 0.084, .black)
        }
        for (radius, color) in [(0.067, Color.black), (0.022, Color.white)] {
          let d = r * radius
          g.fill(
            Path(ellipseIn: CGRect(x: -d, y: -d, width: 2 * d, height: 2 * d)), with: .color(color))
        }
      }
    }
  }
}
struct LiveDate: View {
  var edge: CGFloat
  var body: some View {
    TimelineView(.everyMinute) { c in
      ZStack {
        RoundedRectangle(cornerRadius: edge * 0.23, style: .continuous)
          .fill(
            LinearGradient(
              colors: [.white, Color(rgb: 0xf6f6f6)], startPoint: .top, endPoint: .bottom))
        Text(c.date.formatted(.dateTime.weekday(.abbreviated)))
          .font(.system(size: edge * 0.20, weight: .semibold))
          .foregroundStyle(Color(rgb: 0xff393f))
          .offset(y: -edge * 0.28)  // grid: ok calendar header
        Text(c.date.formatted(.dateTime.day())).font(.system(size: edge * 0.60, weight: .regular))
          .foregroundStyle(.black)
          .shadow(color: .black.opacity(0.14), radius: edge * 0.025, y: edge * 0.036)
          .offset(y: edge * 0.098)  // grid: ok calendar numeral
      }.frame(width: edge, height: edge)
    }
  }
}
struct Artwork: View {
  let deck: Deck
  let id: String
  let edge: CGFloat
  var miniature = false
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @ViewBuilder var source: some View {
    let bundle = id.lowercased()
    if deck.prefs.live && !miniature && bundle == "com.apple.ical" {
      LiveDate(edge: edge)
    } else if deck.prefs.live && !miniature
      && (bundle == "com.apple.clock" || bundle == "com.apple.mobiletimer")
    {
      LiveClock()
    } else {
      let side = (edge * 1.225).rounded()
      Image(nsImage: deck.icon(id, points: side)).resizable().interpolation(.high)
        .frame(width: side, height: side)
    }
  }
  var body: some View {
    ZStack {
      if let folder = deck.layout.folders[id] {
        let side = edge * 0.25
        let tile = RoundedRectangle(cornerRadius: edge * 0.26, style: .continuous)
        if reduceTransparency {
          tile.fill(Color(rgb: 0x444447))
        } else {
          tile.fill(.white.opacity(0.135))
          tile.strokeBorder(
            LinearGradient(
              colors: [
                .white.opacity(0.32), .white.opacity(0.05),
                .white.opacity(0.23),
              ], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        ForEach(Array(folder.apps.prefix(9).enumerated()), id: \.element) { i, app in
          Image(nsImage: deck.icon(app, points: side)).resizable().interpolation(.high)
            .frame(width: side, height: side)
            .offset(x: CGFloat(i % 3 - 1) * side, y: CGFloat(i / 3 - 1) * side)  // grid: ok nine-icon preview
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
    .clipShape(
      RoundedRectangle(
        cornerRadius: deck.prefs.style == .normal ? 0 : edge * 0.23, style: .continuous)
    )
  }
}
struct HomeTile: View {
  let deck: Deck
  let id: String
  let edge: CGFloat
  let width: CGFloat
  let selected: Bool
  var highlighted: Bool = false
  var backgroundOnly: Bool = false
  var body: some View {
    let fresh = deck.fresh.contains(id)
    let running = deck.prefs.running && deck.running.contains(id)
    VStack(spacing: min(12.5, max(4, (edge - 30) * 0.19))) {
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
            RoundedRectangle(cornerRadius: edge * 0.21, style: .continuous)
              .fill(highlighted ? .white.opacity(0.40) : LauncherStyle.highlight)
              .padding(-edge * 0.106)
          }
        }
        .scaleEffect(highlighted ? 1.07 : 1)
        .animation(deck.spring, value: highlighted)
      if deck.prefs.labels || deck.searching || deck.layout.folders[id] != nil {
        HStack(spacing: 4) {
          if fresh || running {
            Circle().fill(fresh ? Color.cyan : .white.opacity(0.94)).frame(
              width: fresh ? 7 : 4, height: fresh ? 7 : 4)
          }
          Text(deck.title(id)).font(LauncherStyle.labelFont(edge))
            .lineLimit(1).truncationMode(.middle)
            .shadow(color: .black.opacity(0.40), radius: 1.5, y: 1)
            .padding(.horizontal, 4)
            .background {
              if selected {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.accentColor)
              }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: width - 8)
      } else if !backgroundOnly && (fresh || running) {
        Circle().fill(fresh ? Color.cyan : .white).frame(width: 8, height: 8)
      }
    }
    .frame(width: min(width, edge + 36), height: edge + 28, alignment: .top)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore).accessibilityLabel(deck.title(id))
    .accessibilityAddTraits(.isButton).accessibilityAction { deck.activate(id) }
  }
}

/// Use a small, cached luminance map to shade third-party icons consistently
/// without changing the system appearance or replacing any app's artwork.
enum Frost {
  static func make(_ source: NSImage, style: Style) -> NSImage {
    // Preserve two pixels per point when applying the alternate icon styles.
    let side = Int(source.size.width.rounded(.up)) * 2
    guard
      let ctx = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let data = ctx.data?.assumingMemoryBound(to: UInt8.self)
    else { return source }
    var rect = CGRect(origin: .zero, size: source.size)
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
    return NSImage(cgImage: cg, size: source.size)
  }
}
