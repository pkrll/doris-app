import KeyboardShortcuts
import SwiftUI

@main
struct DorisApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("Doris", systemImage: "rectangle.split.2x2") {
            MenuContent()
        }
        Settings {
            SettingsView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.registerDefaults()
        Accessibility.promptIfNeeded()

        for action in WindowAction.allCases {
            KeyboardShortcuts.onKeyDown(for: action.shortcutName) {
                WindowMover.shared.perform(action)
            }
        }
    }
}

private struct MenuContent: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ForEach(WindowAction.Group.allCases, id: \.self) { group in
            Section(group.rawValue) {
                ForEach(group.actions) { action in
                    Button(action.title) {
                        WindowMover.shared.perform(action)
                    }
                }
            }
        }
        Divider()
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
        Button("Quit Doris") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
