import SwiftUI

/// The background and launch grid always use light labels, independently of
/// the system appearance. Settings and native menus follow the Mac.
enum LauncherStyle {
  static let label = Color.white
  static let highlight = Color.white.opacity(0.30)
  static let inactiveDot = Color.white.opacity(0.22)
  static let searchFont = Font.system(size: 15, weight: .regular)
  static let searchWidth: CGFloat = 280
  static let searchHeight: CGFloat = 36
  static let openTime: Double = 0.18
  static let closeTime: Double = 0.25
  static let folderOpenTime: Double = 0.31
  static let folderCloseTime: Double = 0.255
  static let expansion: CGFloat = 1.05
  static func labelFont(_ edge: CGFloat) -> Font {
    .system(size: min(14, max(11, (edge * 0.133).rounded())), weight: .semibold)
  }
  static func titleFont(_ scale: CGFloat) -> Font {
    .system(size: max(24, 52 * scale), weight: .bold)
  }
}
