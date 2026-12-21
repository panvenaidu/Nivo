import ApplicationServices
import NivoKit
import ServiceManagement
import SwiftUI

enum Pane: String, CaseIterable {
  case general = "General"
  case appearance = "Appearance"
  case library = "Library"
  case help = "Controls"
  var symbol: String {
    switch self {
    case .general: "gearshape"
    case .appearance: "paintpalette"
    case .library: "square.grid.3x3"
    case .help: "keyboard"
    }
  }
}
struct SettingsView: View {
  @Bindable var deck: Deck
  @State var pane: Pane = .general
  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var alert = ""
  @State private var confirmed = false
  @State private var trusted = AXIsProcessTrusted()
  var body: some View {
    VStack(spacing: 0) {
      Picker("Settings", selection: $pane) {
        ForEach(Pane.allCases, id: \.self) { tab in
          Label(tab.rawValue, systemImage: tab.symbol).tag(tab)
        }
      }.pickerStyle(.segmented).controlSize(.large).labelsHidden().padding(.horizontal, 20).padding(
        .top, 12)
      Form {
        switch pane {
        case .general: general
        case .appearance: appearance
        case .library: library
        case .help: controls
        }
      }.formStyle(.grouped)
    }
    .frame(
      width: 548,
      height: pane == .appearance
        ? 548 : (pane == .general && (deck.prefs.pinch || deck.prefs.badges) ? 576 : 492)
    )
    .alert(
      "Nivo", isPresented: Binding(get: { !alert.isEmpty }, set: { if !$0 { alert = "" } })
    ) {
      Button("OK") { alert = "" }
    } message: {
      Text(alert)
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      trusted = AXIsProcessTrusted()
      login = SMAppService.mainApp.status == .enabled
    }
  }
  @ViewBuilder var general: some View {
    Section {
      Picker("Show launcher", selection: $deck.prefs.shortcut) {
        ForEach(Shortcut.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
      if deck.shortcutError {
        Text("That shortcut is unavailable. Choose another combination.").foregroundStyle(.orange)
      }
      Picker("Hot corner", selection: $deck.prefs.corner) {
        ForEach(Corner.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
      Toggle("Four-finger pinch (experimental)", isOn: $deck.prefs.pinch)
      if deck.prefs.pinch {
        Text(
          deck.pinchError
            ? "Waiting for the trackpad. Nivo will retry automatically."
            : "Pinch to open or spread to close. Move slowly to preview, then lift to finish. Turn off the competing Apps gesture in Trackpad settings. Four-finger motion is measured locally using a private macOS interface."
        )
        .font(.callout).foregroundStyle(.secondary)
      }
      Toggle(
        "Open at login",
        isOn: Binding(
          get: { login },
          set: { enabled in
            do {
              if enabled {
                try SMAppService.mainApp.register()
              } else {
                try SMAppService.mainApp.unregister()
              }
              login = SMAppService.mainApp.status == .enabled
              if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
              }
            } catch { alert = error.localizedDescription }
          }))
      Toggle("Remember the last page", isOn: $deck.prefs.rememberPage)
    } footer: {
      Text("Click the grid in the menu bar to open Nivo. Right-click for settings or Quit.")
    }
    Section {
      Toggle("Live Clock and Calendar", isOn: $deck.prefs.live)
      Toggle("Mark running apps", isOn: $deck.prefs.running)
      Toggle("Show badges from the Dock", isOn: $deck.prefs.badges)
      if deck.prefs.badges && !trusted {
        Button("Open Accessibility Settings…") {
          if let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
          {
            NSWorkspace.shared.open(url)
          }
        }
      }
    } footer: {
      Text(
        "Optional badges need Accessibility access to read status labels from the Dock. All other features work without it."
      )
    }
  }
  @ViewBuilder var appearance: some View {
    Section {
      Picker("Grid size", selection: $deck.prefs.density) {
        ForEach(Density.allCases, id: \.self) { d in
          Text("\(d.rawValue)  ·  \(d.columns) × \(d.rows)").tag(d)
        }
      }
      Picker("Icon style", selection: $deck.prefs.style) {
        ForEach(Style.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      Toggle("Show app names", isOn: $deck.prefs.labels)
    } footer: {
      Text("Changing the grid size repaginates apps in their current order.")
    }
    Section {
      Picker("Background", selection: $deck.prefs.backdrop) {
        ForEach(Backdrop.allCases, id: \.self) {
          Text($0 == .desktop ? "Live blur" : $0.rawValue).tag($0)
        }
      }
      LabeledContent("Dim background") {
        Slider(value: $deck.prefs.dim, in: 0...0.75, step: 0.01).frame(width: 180)
        Text(deck.prefs.dim, format: .percent.precision(.fractionLength(0))).monospacedDigit()
          .frame(width: 40, alignment: .trailing)
      }
      Toggle("Keep the Dock visible", isOn: $deck.prefs.dock)
      Toggle("Animate transitions", isOn: $deck.prefs.motion)
      Toggle("Fly-in animation", isOn: $deck.prefs.flyIn).disabled(!deck.motion)
      Toggle("Haptic feedback", isOn: $deck.prefs.haptics)
    } footer: {
      Text(
        "Live blur follows the windows and desktop behind Nivo. Reduce Motion and Reduce Transparency in macOS take priority."
      )
    }
  }
  @ViewBuilder var library: some View {
    Section {
      LabeledContent("Installed apps", value: String(deck.catalog.count))
      LabeledContent("Folders", value: String(deck.layout.folders.count))
      LabeledContent("Search only", value: String(deck.layout.searchOnly.count))
      HStack {
        Button("Refresh Apps") { deck.rescan() }
        Spacer()
        Button("Undo") { deck.undo() }.disabled(!deck.history.canUndo)
        Button("Redo") { deck.undo(true) }.disabled(!deck.history.canRedo)
        Button("Reset Layout…") { confirmed = true }
          .confirmationDialog("Restore the original app groups?", isPresented: $confirmed) {
            Button("Reset Layout") { deck.reset() }
            Button("Cancel", role: .cancel) {}
          } message: {
            Text(
              "This replaces custom folders with Other and Games. Hidden apps stay hidden. You can undo the change."
            )
          }
      }
    }
    if !deck.layout.searchOnly.isEmpty {
      Section {
        DisclosureGroup("Apps available through search") {
          ForEach(deck.catalog.filter { deck.layout.searchOnly.contains($0.id) }, id: \.id) {
            item in
            HStack {
              Image(nsImage: deck.icon(item.id)).resizable().frame(width: 24, height: 24)
              Text(item.name)
              Spacer()
              Button("Add to Grid") {
                deck.edit({ $0.move(item.id, to: deck.page) }, follow: item.id)
              }
            }
          }
        }
      } footer: {
        Text("Type the name of a helper to open it, or add it to the grid here.")
      }
    }
    Section {
      if deck.layout.hidden.isEmpty {
        Text("No hidden apps").foregroundStyle(.secondary)
      } else {
        ForEach(deck.catalog.filter { deck.layout.hidden.contains($0.id) }, id: \.id) { item in
          HStack {
            Image(nsImage: deck.icon(item.id)).resizable().frame(width: 24, height: 24)
            Text(item.name)
            Spacer()
            Button("Show") { deck.edit { $0.restore(item.id) } }
          }
        }
      }
    } header: {
      Text("Hidden apps")
    } footer: {
      Text(
        "Nivo hides installers and uninstallers by default. Right-click any other app to hide it. Hidden apps stay on your Mac and won’t appear in Nivo’s grid or search."
      )
    }
  }
  @ViewBuilder var controls: some View {
    Section {
      LabeledContent("Search", value: "Start typing")
      LabeledContent("Select and open", value: "Arrow keys, then Return")
      LabeledContent("Change pages", value: "Swipe or press ⌥ ← / →")
      LabeledContent("Organize pages", value: "⌘ P")
      LabeledContent("Undo / redo layout changes", value: "⌘ Z  /  ⇧ ⌘ Z")
      LabeledContent("Close or go back", value: "Esc")
      LabeledContent("Settings", value: "⌘ ,")
    }
    Section {
      Text(
        "Drop an app on another to group them. Drop between icons to reorder. Drag an app onto a page dot to send it there."
      )
      Text(
        "Click a folder name to rename it. Drag an icon out to remove it. Right-click for more options."
      )
    } footer: {
      Text("Blue dots mark new apps. White dots show running apps.")
    }
  }
}
