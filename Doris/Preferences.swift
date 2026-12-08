import AppKit
import ApplicationServices

enum Preferences {
    static let windowGapKey = "windowGap"
    static let airyPaddingKey = "airyPadding"
    static let animateWindowsKey = "animateWindows"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            windowGapKey: 0.0,
            airyPaddingKey: 10.0,
            animateWindowsKey: true,
        ])
    }

    static var windowGap: CGFloat {
        UserDefaults.standard.double(forKey: windowGapKey)
    }

    /// Padding on each side, as a percentage of the screen size.
    static var airyPadding: CGFloat {
        UserDefaults.standard.double(forKey: airyPaddingKey)
    }

    static var animateWindows: Bool {
        UserDefaults.standard.bool(forKey: animateWindowsKey)
    }
}

enum Accessibility {
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func promptIfNeeded() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    static func openSystemSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}
