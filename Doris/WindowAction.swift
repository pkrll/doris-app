import AppKit
import KeyboardShortcuts

enum WindowAction: String, CaseIterable, Identifiable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeftQuarter, topRightQuarter, bottomLeftQuarter, bottomRightQuarter
    case firstThird, centerThird, lastThird, firstTwoThirds, lastTwoThirds
    case maximize, airyMaximize, center, restore
    case nextDisplay, previousDisplay

    enum Group: String, CaseIterable {
        case halves = "Halves"
        case quarters = "Quarters"
        case thirds = "Thirds"
        case other = "Other"
        case displays = "Displays"

        var actions: [WindowAction] {
            WindowAction.allCases.filter { $0.group == self }
        }
    }

    var id: String { rawValue }

    var group: Group {
        switch self {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf: .halves
        case .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter: .quarters
        case .firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds: .thirds
        case .maximize, .airyMaximize, .center, .restore: .other
        case .nextDisplay, .previousDisplay: .displays
        }
    }

    var title: String {
        switch self {
        case .leftHalf: "Left Half"
        case .rightHalf: "Right Half"
        case .topHalf: "Top Half"
        case .bottomHalf: "Bottom Half"
        case .topLeftQuarter: "Top Left"
        case .topRightQuarter: "Top Right"
        case .bottomLeftQuarter: "Bottom Left"
        case .bottomRightQuarter: "Bottom Right"
        case .firstThird: "First Third"
        case .centerThird: "Center Third"
        case .lastThird: "Last Third"
        case .firstTwoThirds: "First Two Thirds"
        case .lastTwoThirds: "Last Two Thirds"
        case .maximize: "Maximize"
        case .airyMaximize: "Airy Maximize"
        case .center: "Center"
        case .restore: "Restore"
        case .nextDisplay: "Next Display"
        case .previousDisplay: "Previous Display"
        }
    }

    private var defaultShortcut: KeyboardShortcuts.Shortcut? {
        let key: KeyboardShortcuts.Key
        var modifiers: NSEvent.ModifierFlags = [.control, .option]
        switch self {
        case .leftHalf: key = .leftArrow
        case .rightHalf: key = .rightArrow
        case .topHalf: key = .upArrow
        case .bottomHalf: key = .downArrow
        case .topLeftQuarter: key = .u
        case .topRightQuarter: key = .i
        case .bottomLeftQuarter: key = .j
        case .bottomRightQuarter: key = .k
        case .firstThird: key = .d
        case .centerThird: key = .f
        case .lastThird: key = .g
        case .firstTwoThirds: key = .e
        case .lastTwoThirds: key = .t
        case .maximize: key = .return
        case .airyMaximize:
            key = .return
            modifiers.insert(.shift)
        case .center: key = .c
        case .restore: key = .delete
        case .nextDisplay, .previousDisplay: return nil
        }
        return KeyboardShortcuts.Shortcut(key, modifiers: modifiers)
    }

    @MainActor
    private static let shortcutNames: [WindowAction: KeyboardShortcuts.Name] = Dictionary(
        uniqueKeysWithValues: allCases.map { ($0, KeyboardShortcuts.Name($0.rawValue, default: $0.defaultShortcut)) }
    )

    @MainActor
    var shortcutName: KeyboardShortcuts.Name {
        Self.shortcutNames[self]!
    }

    /// Target frame in Accessibility coordinates (top-left origin).
    /// Returns nil for `.restore` and the display actions, which `WindowMover` handles itself.
    func targetFrame(current: CGRect, screen: CGRect, gap: CGFloat, airyPadding: CGFloat) -> CGRect? {
        // Inset the screen by half a gap, then each cell by half a gap,
        // so outer edges and the space between windows both end up one gap wide.
        let area = screen.insetBy(dx: gap / 2, dy: gap / 2)

        func cell(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(
                x: area.minX + area.width * x,
                y: area.minY + area.height * y,
                width: area.width * width,
                height: area.height * height
            )
            .insetBy(dx: gap / 2, dy: gap / 2)
            .integral
        }

        switch self {
        case .leftHalf: return cell(0, 0, 1 / 2, 1)
        case .rightHalf: return cell(1 / 2, 0, 1 / 2, 1)
        case .topHalf: return cell(0, 0, 1, 1 / 2)
        case .bottomHalf: return cell(0, 1 / 2, 1, 1 / 2)
        case .topLeftQuarter: return cell(0, 0, 1 / 2, 1 / 2)
        case .topRightQuarter: return cell(1 / 2, 0, 1 / 2, 1 / 2)
        case .bottomLeftQuarter: return cell(0, 1 / 2, 1 / 2, 1 / 2)
        case .bottomRightQuarter: return cell(1 / 2, 1 / 2, 1 / 2, 1 / 2)
        case .firstThird: return cell(0, 0, 1 / 3, 1)
        case .centerThird: return cell(1 / 3, 0, 1 / 3, 1)
        case .lastThird: return cell(2 / 3, 0, 1 / 3, 1)
        case .firstTwoThirds: return cell(0, 0, 2 / 3, 1)
        case .lastTwoThirds: return cell(1 / 3, 0, 2 / 3, 1)
        case .maximize: return cell(0, 0, 1, 1)
        case .airyMaximize:
            let fraction = airyPadding / 100
            return screen.insetBy(dx: screen.width * fraction, dy: screen.height * fraction).integral
        case .center:
            let bounds = cell(0, 0, 1, 1)
            let width = min(current.width, bounds.width)
            let height = min(current.height, bounds.height)
            return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height).integral
        case .restore, .nextDisplay, .previousDisplay:
            return nil
        }
    }
}
