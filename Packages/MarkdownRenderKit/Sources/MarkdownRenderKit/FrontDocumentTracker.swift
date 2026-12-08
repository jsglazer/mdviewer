import AppKit
import SwiftUI

/// Tracks which document window most recently held focus.
///
/// Menu commands are broadcast to every open document, so each one has to work out
/// whether it is the one the user meant. `NSApp.keyWindow` cannot answer that on
/// its own: a utility panel (Print Preview, Settings) is perfectly able to be the
/// key window, and while the app is inactive both `keyWindow` and `mainWindow` are
/// nil — so a command would be silently dropped rather than routed anywhere.
///
/// Panels never displace a document here, so "the front document" stays meaningful
/// no matter what else has focus.
public final class FrontDocumentTracker {
    public static let shared = FrontDocumentTracker()

    private struct WeakWindow {
        weak var window: NSWindow?
    }

    /// Registered document windows, most recently focused last.
    private var windows: [WeakWindow] = []
    private var observer: Any?

    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let window = note.object as? NSWindow else { return }
            self?.promote(window)
        }
    }

    /// Called as soon as a document view learns its window, so a command that
    /// arrives before the window has ever been key still has somewhere to go.
    public func register(_ window: NSWindow?) {
        guard let window, Self.isDocumentWindow(window) else { return }
        promote(window)
    }

    /// Whether a command notification is meant for the document in `window`: the window it
    /// names, or the front document when it names none (menu commands).
    public func isAddressed(_ command: Notification, to window: NSWindow?) -> Bool {
        if let target = command.object as? NSWindow { return target === window }
        return isFront(window)
    }

    public func isFront(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        prune()
        return windows.last?.window === window
    }

    private func promote(_ window: NSWindow) {
        guard Self.isDocumentWindow(window) else { return }
        prune()
        windows.removeAll { $0.window === window }
        windows.append(WeakWindow(window: window))
    }

    private func prune() {
        windows.removeAll { $0.window == nil }
    }

    private static func isDocumentWindow(_ window: NSWindow) -> Bool {
        !(window is NSPanel) && window.styleMask.contains(.titled) && window.level == .normal
    }
}

extension View {
    /// Runs `action` for a command notification meant for the document in `window` (see
    /// `FrontDocumentTracker.isAddressed`). Document windows receive every command this way, so
    /// one menu click never acts on several documents.
    public func onDocumentCommand(
        _ name: Notification.Name, in window: NSWindow?, perform action: @escaping () -> Void
    ) -> some View {
        onReceive(NotificationCenter.default.publisher(for: name)) { command in
            if FrontDocumentTracker.shared.isAddressed(command, to: window) { action() }
        }
    }
}
