// Finder supplies the two draggable icons and their localized labels.
import SwiftUI

private struct Installer: View {
  var body: some View {
    ZStack {
      Color(red: 0.96, green: 0.97, blue: 1)
      RadialGradient(colors: [.pink.opacity(0.20), .clear], center: .topLeading,
                     startRadius: 0, endRadius: 240)
      RadialGradient(colors: [.cyan.opacity(0.26), .clear], center: .topTrailing,
                     startRadius: 0, endRadius: 280)
      RadialGradient(colors: [.indigo.opacity(0.20), .clear], center: .bottom,
                     startRadius: 0, endRadius: 280)

      VStack(spacing: 8) {
        Text("Install Nivo")
          .font(.system(size: 32, weight: .bold, design: .rounded))
          .foregroundStyle(Color(red: 0.10, green: 0.13, blue: 0.24))
        Text("Drag Nivo to the Applications folder.")
          .font(.system(size: 16, weight: .medium))
          .foregroundStyle(Color(red: 0.24, green: 0.28, blue: 0.40))
      }
      .position(x: 300, y: 68)

      Path { p in
        p.move(to: CGPoint(x: 259, y: 192))
        p.addLine(to: CGPoint(x: 341, y: 192))
        p.move(to: CGPoint(x: 323, y: 174))
        p.addLine(to: CGPoint(x: 341, y: 192))
        p.addLine(to: CGPoint(x: 323, y: 210))
      }
      .stroke(.linearGradient(colors: [.indigo, .blue], startPoint: .leading,
                              endPoint: .trailing), style: StrokeStyle(
                                lineWidth: 6, lineCap: .round, lineJoin: .round))
    }
    .frame(width: 600, height: 396)
    .environment(\.colorScheme, .light)
  }
}

for scale in [1, 2] {
  let renderer = ImageRenderer(content: Installer())
  renderer.scale = CGFloat(scale)
  guard let image = renderer.cgImage,
        let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
  else { fatalError("Failed to render installer background") }
  let filename = scale == 1 ? "background.png" : "background@2x.png"
  try data.write(to: URL(fileURLWithPath: ".build/dmg/" + filename))
}
