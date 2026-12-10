import AppKit
import SwiftUI

@main
enum HaloApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// Borderless panel that sits over the notch, above the menu bar.
final class NotchPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
    }
    /// Only take the keyboard when a tab needs typing (Tools); never activates Halo.
    var allowsKey: () -> Bool = { false }
    override var canBecomeKey: Bool { allowsKey() }
    override var canBecomeMain: Bool { false }
    // Allow sitting over the menu bar / notch.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class FirstMouseHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = NotchModel()
    private var panel: NotchPanel!
    private var screen: NSScreen?
    private var monitors: [Any] = []
    private var pendingOpen: DispatchWorkItem?
    private var pendingClose: DispatchWorkItem?
    private let panelSize = NSSize(width: 760, height: 300)

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NotchPanel(size: panelSize)
        let host = FirstMouseHostingView(rootView: NotchView().environmentObject(model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: panelSize)
        panel.contentView = host
        layout()
        panel.orderFrontRegardless()

        panel.allowsKey = { [weak self] in self?.model.isOpen == true && self?.model.tab == .tools }
        model.onClose = { [weak self] in self?.giveBackKeyboard() }

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.track() }) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.track(); return e }) {
            monitors.append(l)
        }
        // Click outside closes a notch that's holding the keyboard; Esc closes it too.
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            guard let self, self.model.isOpen, self.panel.isKeyWindow else { return }
            self.model.close()
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            if e.keyCode == 53, let self, self.model.isOpen { self.model.close(); return nil }
            return e
        }) { monitors.append(l) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.layout() }
        model.start()
        _ = SpinnerFrames.shared   // load the spinner frames up front
    }

    /// Hand the keyboard back to whatever app you were in.
    private func giveBackKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    /// Pick the screen with a notch (or the primary one) and pin the panel to its top centre.
    private func layout() {
        let s = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
        guard let s else { return }
        screen = s
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            model.notch = CGSize(width: s.frame.width - l.width - r.width, height: s.safeAreaInsets.top)
        } else {
            model.notch = CGSize(width: 190, height: max(NSStatusBar.system.thickness, 24))
        }
        let f = s.frame
        panel.setFrame(NSRect(x: f.midX - panelSize.width / 2, y: f.maxY - panelSize.height,
                              width: panelSize.width, height: panelSize.height), display: true)
    }

    /// Hover / drag tracking: decides when the notch opens and whether the panel takes clicks.
    private func track() {
        guard let screen else { return }
        let p = NSEvent.mouseLocation
        let size = model.shapeSize
        let w = size.width + 2 * model.flare
        let dragging = NSEvent.pressedMouseButtons & 1 != 0
        var r = NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - size.height,
                       width: w, height: size.height + 2)
        if !model.isOpen {
            let extra: CGFloat = dragging ? 28 : 4
            r = r.insetBy(dx: dragging ? -30 : -6, dy: 0)
            r.origin.y -= extra
            r.size.height += extra
        }
        let inside = r.contains(p)
        panel.ignoresMouseEvents = !inside

        if inside {
            pendingClose?.cancel(); pendingClose = nil
            guard !model.isOpen, pendingOpen == nil else { return }
            var toShelf = false
            if dragging {
                // Only open mid-drag when files are being dragged in.
                let types = NSPasteboard(name: .drag).types ?? []
                guard types.contains(.fileURL) else { return }
                toShelf = true
            }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingOpen = nil
                if toShelf { self.model.tab = .shelf }
                self.model.open()
            }
            pendingOpen = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (toShelf ? 0 : 0.1), execute: work)
        } else {
            pendingOpen?.cancel(); pendingOpen = nil
            // Stay open while you're typing in it; a click outside or Esc closes it.
            guard model.isOpen, !dragging, !panel.isKeyWindow, pendingClose == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.pendingClose = nil
                self?.model.close()
            }
            pendingClose = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
        }
    }
}
