import AppKit
import ApplicationServices

@MainActor
final class WindowMover {
    static let shared = WindowMover()

    /// Frame each window had before we first moved it, used by `.restore`.
    private var restoreFrames: [WindowKey: CGRect] = [:]
    /// Frame we last put each window in, to tell whether the user has moved it since.
    private var lastSetFrames: [WindowKey: CGRect] = [:]

    func perform(_ action: WindowAction) {
        guard Accessibility.isTrusted else {
            Accessibility.promptIfNeeded()
            return
        }
        guard let window = focusedWindow(), let current = frame(of: window) else {
            NSSound.beep()
            return
        }
        let key = WindowKey(element: window)

        if action == .restore {
            guard let previous = restoreFrames.removeValue(forKey: key) else { return }
            lastSetFrames[key] = nil
            setFrame(previous, of: window)
            return
        }

        guard let screen = visibleFrame(for: current),
              let target = action.targetFrame(
                  current: current,
                  screen: screen,
                  gap: Preferences.windowGap,
                  airyPadding: Preferences.airyPadding
              )
        else { return }

        if lastSetFrames[key] != current {
            restoreFrames[key] = current
        }
        setFrame(target, of: window)
        lastSetFrames[key] = frame(of: window)
    }

    // MARK: - Accessibility

    private func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        guard let positionValue = axValue(of: window, kAXPositionAttribute),
              let sizeValue = axValue(of: window, kAXSizeAttribute)
        else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue, .cgPoint, &position),
              AXValueGetValue(sizeValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    private func setFrame(_ frame: CGRect, of window: AXUIElement) {
        // Enhanced user interface (enabled by e.g. VoiceOver) makes some apps animate
        // and ignore frame changes, so turn it off while we move the window.
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        let appElement = AXUIElementCreateApplication(pid)
        let enhancedAttribute = "AXEnhancedUserInterface" as CFString
        var enhanced: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, enhancedAttribute, &enhanced)
        let wasEnhanced = (enhanced as? Bool) == true
        if wasEnhanced {
            AXUIElementSetAttributeValue(appElement, enhancedAttribute, kCFBooleanFalse)
        }
        defer {
            if wasEnhanced {
                AXUIElementSetAttributeValue(appElement, enhancedAttribute, kCFBooleanTrue)
            }
        }

        // Size, position, size: the first resize may be clamped when moving between screens.
        var size = frame.size
        var origin = frame.origin
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
        if let positionValue = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
    }

    private func axValue(of element: AXUIElement, _ attribute: String) -> AXValue? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success,
              let raw, CFGetTypeID(raw) == AXValueGetTypeID()
        else { return nil }
        return unsafeDowncast(raw, to: AXValue.self)
    }

    // MARK: - Screens

    /// Visible frame, in Accessibility coordinates, of the screen holding most of `windowFrame`.
    private func visibleFrame(for windowFrame: CGRect) -> CGRect? {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        let frames = NSScreen.screens.map { screen in
            let visible = screen.visibleFrame
            return CGRect(x: visible.minX, y: primaryHeight - visible.maxY, width: visible.width, height: visible.height)
        }
        return frames.max { overlap($0, windowFrame) < overlap($1, windowFrame) }
    }

    private func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }
}

private struct WindowKey: Hashable {
    let element: AXUIElement

    static func == (lhs: WindowKey, rhs: WindowKey) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(element))
    }
}
