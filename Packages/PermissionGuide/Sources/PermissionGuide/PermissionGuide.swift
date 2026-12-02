import AppKit
import SwiftUI

/// A System Settings privacy list that takes apps dragged into it. (Microphone and Camera have
/// no add control: those are granted from the system prompt.)
public enum PrivacyPane: String, CaseIterable, Sendable {
    case accessibility = "Privacy_Accessibility"
    case inputMonitoring = "Privacy_ListenEvent"
    case screenRecording = "Privacy_ScreenCapture"

    /// Opens this pane in System Settings.
    public var url: URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?\(rawValue)")!
    }
}

/// Walks the user through granting a privacy permission: opens the pane and pins a panel under
/// the System Settings window. The whole panel is a drag source carrying the app's bundle, so
/// pressing anywhere on it and dropping on the pane's app list adds the app the same way a
/// Finder drag does (current macOS consent prompts no longer add apps themselves).
///
/// The panel follows the Settings window, shows only while System Settings is frontmost, turns
/// into a confirmation once `isGranted` says yes, and goes away then, when System Settings quits,
/// or when the user closes it. The window is found with `CGWindowListCopyWindowInfo`, whose
/// bounds and owner fields need no permission (the app may not have Accessibility access yet).
@MainActor
public final class PermissionGuide {
    private static let settingsBundleID = "com.apple.systempreferences"

    private let model = PermissionGuideModel()
    private var panel: PermissionGuidePanel?
    private var timer: Timer?
    private var ticks = 0
    private var startedAt = Date()
    private var sawSettings = false
    private var isGranted: (@MainActor () -> Bool)?
    private var onGranted: (@MainActor () -> Void)?

    /// Called each time the panel comes on screen (Demo uses it to keep the panel out of a
    /// running recording).
    public var onShow: (@MainActor (NSWindow) -> Void)?

    public init() {}

    public var isActive: Bool { timer != nil }

    /// Opens `pane` and guides the user until `isGranted` returns true (checked twice a second).
    /// `purpose` says what the permission is for; `grantedMessage` confirms it at the end.
    public func start(
        _ pane: PrivacyPane,
        purpose: String,
        grantedMessage: String,
        openPane: Bool = true,
        isGranted: @escaping @MainActor () -> Bool,
        onGranted: (@MainActor () -> Void)? = nil
    ) {
        if openPane { Self.open(pane) }
        self.isGranted = isGranted
        self.onGranted = onGranted
        model.content = .init(appName: Self.appName, purpose: purpose, grantedMessage: grantedMessage)
        model.isGranted = false
        startedAt = Date()
        sawSettings = false
        ticks = 0
        guard timer == nil else { return }
        // Common modes keep the panel tracking while a drag session runs the event-tracking loop.
        let timer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        isGranted = nil
        onGranted = nil
    }

    /// Opens a privacy pane, falling back to System Settings itself.
    public static func open(_ pane: PrivacyPane) {
        if NSWorkspace.shared.open(pane.url) { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }

    private static var appName: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String ?? ProcessInfo.processInfo.processName
    }

    private func tick() {
        ticks += 1
        if ticks.isMultiple(of: 10), !model.isGranted, isGranted?() == true {
            granted()
            return
        }
        guard !model.isGranted else { return }

        guard let settings = NSRunningApplication.runningApplications(withBundleIdentifier: Self.settingsBundleID).first else {
            // Settings quit after showing, or never came up (a declined system prompt, say).
            if sawSettings || Date().timeIntervalSince(startedAt) > 60 { stop() }
            return
        }
        sawSettings = true

        guard settings.isActive, let frame = Self.mainWindowFrame(of: settings.processIdentifier) else {
            panel?.orderOut(nil)
            return
        }
        position(below: frame)
    }

    private func granted() {
        model.isGranted = true
        onGranted?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.model.isGranted else { return }
            self.stop()
        }
    }

    private func position(below settingsFrame: CGRect) {
        let panel = self.panel ?? makePanel()
        let screen = NSScreen.screens.max {
            $0.frame.intersection(settingsFrame).area < $1.frame.intersection(settingsFrame).area
        }
        let frame = GuidePlacement.frame(below: settingsFrame, visible: screen?.visibleFrame ?? settingsFrame)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
            onShow?(panel)
        }
    }

    private func makePanel() -> PermissionGuidePanel {
        let panel = PermissionGuidePanel()
        panel.contentView = GuideContainerView(model: model) { [weak self] in self?.stop() }
        self.panel = panel
        return panel
    }

    /// The largest normal-layer window of `pid`, in AppKit screen coordinates.
    private static func mainWindowFrame(of pid: pid_t) -> CGRect? {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        let bounds = info.compactMap { window -> CGRect? in
            guard (window[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let dict = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  rect.width > 200, rect.height > 200
            else { return nil }
            return rect
        }
        guard let rect = bounds.max(by: { $0.area < $1.area }), let primary = NSScreen.screens.first else { return nil }
        // CG window bounds are top-left based on the primary display.
        return CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}

/// Where the panel goes, as plain geometry (tested).
enum GuidePlacement {
    static let height: CGFloat = 88
    static let gap: CGFloat = 8
    /// Where the app list sits within the Settings window, measured on macOS 26 (the window has
    /// a fixed width and its sidebar can't be resized). The panel lines up with the list.
    static let listLeadingInset: CGFloat = 251
    static let listTrailingInset: CGFloat = 20
    /// The close button's hit area, in from the panel's top-trailing corner.
    static let closeSize: CGFloat = 30

    static func frame(below settings: CGRect, visible: CGRect) -> CGRect {
        let list = listColumn(in: settings)
        var frame = CGRect(x: list.minX, y: settings.minY - gap - height, width: list.width, height: height)
        // No room under the window: float over its bottom edge instead, still beneath the list.
        if frame.minY < visible.minY { frame.origin.y = settings.minY + 12 }
        return frame
    }

    /// The horizontal span of the pane's app list, or the whole window when it's too narrow to
    /// match the measured layout.
    static func listColumn(in settings: CGRect) -> CGRect {
        let width = settings.width - listLeadingInset - listTrailingInset
        guard width >= 360 else { return settings }
        return CGRect(x: settings.minX + listLeadingInset, y: settings.minY, width: width, height: settings.height)
    }

    /// The close button's area in a view of `bounds` (bottom-left origin).
    static func closeRect(in bounds: CGRect) -> CGRect {
        CGRect(x: bounds.maxX - closeSize, y: bounds.maxY - closeSize, width: closeSize, height: closeSize)
    }
}

@MainActor
final class PermissionGuideModel: ObservableObject {
    struct Content {
        var appName = ""
        var purpose = ""
        var grantedMessage = ""
    }
    @Published var content = Content()
    @Published var isGranted = false
}

private final class PermissionGuidePanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    // Never take focus from System Settings: the drop target lives there.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The panel's content: the SwiftUI card, with a drag catcher over all of it except the close
/// button, so a press anywhere else starts dragging the app.
private final class GuideContainerView: NSView {
    private let model: PermissionGuideModel

    init(model: PermissionGuideModel, close: @escaping () -> Void) {
        self.model = model
        super.init(frame: .zero)
        let host = FirstMouseHostingView(rootView: PermissionGuideCard(model: model, close: close))
        let catcher = AppDragCatcher(model: model)
        for view in [host, catcher] as [NSView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// The panel never activates, so every first click must reach the views.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Drags the running app bundle as a file URL, exactly what Finder offers when an app is dragged
/// from /Applications. Covers the whole card; lets the close button (and everything, once access
/// is granted) through to the SwiftUI view underneath.
private final class AppDragCatcher: NSView, NSDraggingSource {
    private let model: PermissionGuideModel
    private let appURL = Bundle.main.bundleURL
    private lazy var icon = NSWorkspace.shared.icon(forFile: appURL.path)

    init(model: PermissionGuideModel) {
        self.model = model
        super.init(frame: .zero)
        toolTip = "Drag into the list in System Settings"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local), !model.isGranted, !GuidePlacement.closeRect(in: bounds).contains(local) else { return nil }
        return self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {}

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
        addCursorRect(GuidePlacement.closeRect(in: bounds), cursor: .arrow)
    }

    override func mouseDragged(with event: NSEvent) {
        // The app's icon lifts from under the pointer, wherever on the card the drag began.
        let point = convert(event.locationInWindow, from: nil)
        let side: CGFloat = 48
        let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        item.setDraggingFrame(NSRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }
}

/// What the panel shows. Public as a static preview so apps can render it in snapshots.
public struct PermissionGuidePreview: View {
    @StateObject private var model = PermissionGuideModel()
    private let content: PermissionGuideModel.Content
    private let granted: Bool

    public init(appName: String, purpose: String, grantedMessage: String, granted: Bool = false) {
        content = .init(appName: appName, purpose: purpose, grantedMessage: grantedMessage)
        self.granted = granted
    }

    public var body: some View {
        PermissionGuideCard(model: model, close: {})
            .onAppear {
                model.content = content
                model.isGranted = granted
            }
    }
}

struct PermissionGuideCard: View {
    @ObservedObject var model: PermissionGuideModel
    let close: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            if model.isGranted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.green)
                    .frame(width: 64)
                Text(model.content.grantedMessage)
                    .font(.headline)
            } else {
                VStack(spacing: 3) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                        .resizable()
                        .frame(width: 44, height: 44)
                    Text(model.content.appName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Drag \(model.content.appName) into the list above")
                        .font(.headline)
                    Text(model.content.purpose)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("Listed but not working? Remove it and drag it in again.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 14)
        .padding(.trailing, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.tertiary)
                    .frame(width: GuidePlacement.closeSize, height: GuidePlacement.closeSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close")
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator))
        .animation(.easeOut(duration: 0.2), value: model.isGranted)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
