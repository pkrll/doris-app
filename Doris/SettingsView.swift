import KeyboardShortcuts
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsView()
            }
            Tab("Shortcuts", systemImage: "keyboard") {
                ShortcutsSettingsView()
            }
        }
        .frame(width: 480, height: 520)
    }
}

private struct GeneralSettingsView: View {
    @AppStorage(Preferences.windowGapKey) private var windowGap = 0.0
    @AppStorage(Preferences.airyPaddingKey) private var airyPadding = 10.0
    @AppStorage(Preferences.animateWindowsKey) private var animateWindows = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var isTrusted = Accessibility.isTrusted

    var body: some View {
        Form {
            Section("Accessibility") {
                LabeledContent("Permission") {
                    Label(
                        isTrusted ? "Granted" : "Not granted",
                        systemImage: isTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(isTrusted ? .green : .orange)
                }
                if !isTrusted {
                    Button("Open System Settings…") {
                        Accessibility.openSystemSettings()
                    }
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }

            Section("Layout") {
                LabeledContent("Window gap") {
                    HStack {
                        Slider(value: $windowGap, in: 0...40, step: 1)
                        Text("\(Int(windowGap)) pt")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                LabeledContent("Airy maximize padding") {
                    HStack {
                        Slider(value: $airyPadding, in: 0...30, step: 1)
                        Text("\(Int(airyPadding)) %")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                Toggle("Animate window movement", isOn: $animateWindows)
            }
        }
        .formStyle(.grouped)
        .task {
            // There's no notification for permission changes, so poll while the view is visible.
            while !Task.isCancelled {
                isTrusted = Accessibility.isTrusted
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

private struct ShortcutsSettingsView: View {
    var body: some View {
        Form {
            ForEach(WindowAction.Group.allCases, id: \.self) { group in
                Section(group.rawValue) {
                    ForEach(group.actions) { action in
                        KeyboardShortcuts.Recorder(action.title, name: action.shortcutName)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
