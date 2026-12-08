import AppKit
import ApplicationServices

@MainActor
final class WindowMover {
    static let shared = WindowMover()

    /// Frame each window had before we first moved it, used by `.restore`.
    private var restoreFrames: [WindowKey: CGRect] = [:]
    /// Frame we last put each window in, to tell whether the user has moved it since.
    private var lastSetFrames: [WindowKey: CGRect] = [:]
    /// Layout action we last applied to each window, re-applied when it moves to another display.
    private var lastActions: [WindowKey: WindowAction] = [:]
    /// The window move currently being animated, if any.
    private var animation: Animation?

    private static let animationDuration: Duration = .milliseconds(200)

    func perform(_ action: WindowAction) {
        guard Accessibility.isTrusted else {
            Accessibility.promptIfNeeded()
            return
        }
        guard let window = focusedWindow(), let actual = frame(of: window) else {
            NSSound.beep()
            return
        }
        let key = WindowKey(element: window)
        // A window still animating is treated as if it had already reached its target.
        let current = animation?.key == key ? animation?.target ?? actual : actual

        if action == .restore {
            guard let previous = restoreFrames.removeValue(forKey: key) else { return }
            lastSetFrames[key] = nil
            lastActions[key] = nil
            move(window, key: key, from: actual, to: previous)
            return
        }

        if action == .nextDisplay || action == .previousDisplay {
            moveToAdjacentDisplay(window, key: key, current: current, actual: actual, forward: action == .nextDisplay)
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
        lastSetFrames[key] = target
        lastActions[key] = action
        move(window, key: key, from: actual, to: target)
    }

    /// Moves the window to the display left or right of its current one, wrapping around.
    /// Re-applies the last layout action if the window hasn't been moved since; otherwise
    /// keeps its position and size relative to the display.
    /// `current` is the frame to lay out from; `actual` is where the window is right now.
    private func moveToAdjacentDisplay(
        _ window: AXUIElement,
        key: WindowKey,
        current: CGRect,
        actual: CGRect,
        forward: Bool
    ) {
        let screens = visibleFrames().sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        guard screens.count > 1,
              let index = screens.indices.max(by: { overlap(screens[$0], current) < overlap(screens[$1], current) })
        else {
            NSSound.beep()
            return
        }
        let source = screens[index]
        let destination = screens[(index + (forward ? 1 : screens.count - 1)) % screens.count]

        let untouched = lastSetFrames[key] == current
        let layout = untouched ? lastActions[key] : nil
        let target: CGRect
        if let layout, let frame = layout.targetFrame(
            current: current,
            screen: destination,
            gap: Preferences.windowGap,
            airyPadding: Preferences.airyPadding
        ) {
            target = frame
        } else {
            target = CGRect(
                x: destination.minX + (current.minX - source.minX) / source.width * destination.width,
                y: destination.minY + (current.minY - source.minY) / source.height * destination.height,
                width: current.width / source.width * destination.width,
                height: current.height / source.height * destination.height
            ).integral
        }

        if !untouched {
            restoreFrames[key] = current
        }
        lastSetFrames[key] = target
        lastActions[key] = layout
        move(window, key: key, from: actual, to: target)
    }

    // MARK: - Animation

    /// Moves `window` from `start` to `target`, animated if enabled in preferences.
    /// Any running animation is stopped first: the same window carries on from where it is,
    /// another window jumps straight to its target.
    private func move(_ window: AXUIElement, key: WindowKey, from start: CGRect, to target: CGRect) {
        if let running = animation {
            running.task?.cancel()
            if running.key == key {
                animation = nil
                restoreEnhancedUserInterface(running.enhancedApp)
            } else {
                finish(running)
            }
        }

        guard Preferences.animateWindows, start != target else {
            setFrame(target, of: window)
            recordActualFrame(of: window, key: key, target: target)
            return
        }

        let new = Animation(key: key, window: window, target: target, enhancedApp: disableEnhancedUserInterface(for: window))
        animation = new
        new.task = Task {
            let clock = ContinuousClock()
            let startTime = clock.now
            while true {
                let progress = min((clock.now - startTime) / Self.animationDuration, 1)
                if progress >= 1 { break }
                let eased = 1 - pow(1 - progress, 3) // Cubic ease-out.
                applyIntermediateFrame(interpolate(start, target, CGFloat(eased)), to: window)
                try? await Task.sleep(for: .milliseconds(16))
                if Task.isCancelled { return }
            }
            finish(new)
        }
    }

    /// Puts the animated window at its target and ends the animation.
    private func finish(_ finished: Animation) {
        guard animation === finished else { return }
        animation = nil
        applyFrame(finished.target, to: finished.window)
        restoreEnhancedUserInterface(finished.enhancedApp)
        recordActualFrame(of: finished.window, key: finished.key, target: finished.target)
    }

    /// Apps may adjust the frame we ask for, so remember where the window actually ended up.
    private func recordActualFrame(of window: AXUIElement, key: WindowKey, target: CGRect) {
        guard lastSetFrames[key] == target else { return }
        lastSetFrames[key] = frame(of: window)
    }

    private func interpolate(_ from: CGRect, _ to: CGRect, _ fraction: CGFloat) -> CGRect {
        CGRect(
            x: (from.minX + (to.minX - from.minX) * fraction).rounded(),
            y: (from.minY + (to.minY - from.minY) * fraction).rounded(),
            width: (from.width + (to.width - from.width) * fraction).rounded(),
            height: (from.height + (to.height - from.height) * fraction).rounded()
        )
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
        let enhancedApp = disableEnhancedUserInterface(for: window)
        defer { restoreEnhancedUserInterface(enhancedApp) }
        applyFrame(frame, to: window)
    }

    /// Enhanced user interface (enabled by e.g. VoiceOver) makes some apps animate
    /// and ignore frame changes, so it's turned off while we move a window.
    /// Returns the app element to hand back to `restoreEnhancedUserInterface` if it was on.
    private func disableEnhancedUserInterface(for window: AXUIElement) -> AXUIElement? {
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        let appElement = AXUIElementCreateApplication(pid)
        var enhanced: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, Self.enhancedUserInterfaceAttribute, &enhanced)
        guard (enhanced as? Bool) == true else { return nil }
        AXUIElementSetAttributeValue(appElement, Self.enhancedUserInterfaceAttribute, kCFBooleanFalse)
        return appElement
    }

    private func restoreEnhancedUserInterface(_ appElement: AXUIElement?) {
        guard let appElement else { return }
        AXUIElementSetAttributeValue(appElement, Self.enhancedUserInterfaceAttribute, kCFBooleanTrue)
    }

    private static let enhancedUserInterfaceAttribute = "AXEnhancedUserInterface" as CFString

    /// One animation step: size and position only, any clamping is fixed by the final `applyFrame`.
    private func applyIntermediateFrame(_ frame: CGRect, to window: AXUIElement) {
        var size = frame.size
        var origin = frame.origin
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
        if let positionValue = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        }
    }

    private func applyFrame(_ frame: CGRect, to window: AXUIElement) {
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
        visibleFrames().max { overlap($0, windowFrame) < overlap($1, windowFrame) }
    }

    /// Visible frames of all screens, in Accessibility coordinates.
    private func visibleFrames() -> [CGRect] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        return NSScreen.screens.map { screen in
            let visible = screen.visibleFrame
            return CGRect(x: visible.minX, y: primaryHeight - visible.maxY, width: visible.width, height: visible.height)
        }
    }

    private func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }
}

@MainActor
private final class Animation {
    let key: WindowKey
    let window: AXUIElement
    let target: CGRect
    /// App whose enhanced user interface was turned off for the animation, if any.
    let enhancedApp: AXUIElement?
    var task: Task<Void, Never>?

    init(key: WindowKey, window: AXUIElement, target: CGRect, enhancedApp: AXUIElement?) {
        self.key = key
        self.window = window
        self.target = target
        self.enhancedApp = enhancedApp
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
