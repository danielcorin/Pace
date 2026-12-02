import AppKit
import ApplicationServices

enum AccessibilityPermission {
    /// Whether this process can currently use the Accessibility API.
    ///
    /// `AXIsProcessTrusted()` picks up a grant live but caches it: after the
    /// user removes or switches off Pace in System Settings it keeps returning
    /// true until relaunch, while real AX calls start failing with
    /// `cannotComplete`. So a trusted answer is confirmed with an actual query.
    ///
    /// `CGPreflightPostEventAccess` is no alternative: it keeps its launch-time
    /// answer too, and it rides the current event's provenance, so a check
    /// triggered by a Karabiner-synthesized keystroke is evaluated against
    /// Karabiner.
    static var isGranted: Bool {
        guard AXIsProcessTrusted() else { return false }
        if answers(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute) { return true }
        // A hung frontmost app also fails that query; the Dock always answers.
        guard let dock = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return false }
        return answers(AXUIElementCreateApplication(dock.processIdentifier), kAXRoleAttribute)
    }

    private static func answers(_ element: AXUIElement, _ attribute: String) -> Bool {
        AXUIElementSetMessagingTimeout(element, 0.5)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, attribute as CFString, &value) {
        case .cannotComplete, .apiDisabled, .notImplemented: return false
        default: return true
        }
    }
}
