import SwiftUI
import XCTest

@testable import MarkdownRenderKit

@MainActor
final class CommandTests: XCTestCase {
    private static let command = Notification.Name("mdviewTestCommand")

    private func makeWindow(_ action: @escaping () -> Void) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: 0, width: 100, height: 100), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: Color.clear.onDocumentCommand(Self.command, in: window, perform: action))
        window.orderBack(nil)
        return window
    }

    /// A menu command acts on the front document only; one that names a window, on that window.
    func testCommandReachesExactlyOneDocument() async throws {
        var hits: [String] = []
        let first = makeWindow { hits.append("first") }
        let second = makeWindow { hits.append("second") }
        defer {
            first.close()
            second.close()
        }
        try await Task.sleep(for: .milliseconds(200))
        FrontDocumentTracker.shared.register(second)
        FrontDocumentTracker.shared.register(first)
        NotificationCenter.default.post(name: Self.command, object: nil)
        XCTAssertEqual(hits, ["first"])
        NotificationCenter.default.post(name: Self.command, object: second)
        XCTAssertEqual(hits, ["first", "second"])
    }
}
