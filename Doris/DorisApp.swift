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
            openSettings()
            focusSettingsWindow(retryIfMissing: true)
        }
        .keyboardShortcut(",")
        Button("Quit Doris") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    /// Brings the Settings window to the active Space and focuses it.
    /// Deferred to the default run loop mode so it runs after the menu
    /// bar menu has finished tracking and closed.
    private func focusSettingsWindow(retryIfMissing: Bool) {
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated {
                guard let window = NSApp.windows.first(where: {
                    $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window"
                }) else {
                    if retryIfMissing {
                        focusSettingsWindow(retryIfMissing: false)
                    }
                    return
                }
                window.collectionBehavior.insert(.moveToActiveSpace)
                NSApp.activate()
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            }
        }
    }
}
