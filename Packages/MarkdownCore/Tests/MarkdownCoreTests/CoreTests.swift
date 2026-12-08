import Foundation
import XCTest

@testable import MarkdownCore

final class CoreTests: XCTestCase {
    private var root = URL(fileURLWithPath: "/")
    private var docs: URL { root.appendingPathComponent("docs") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mdview-core-\(UUID().uuidString)")
        let files = FileManager.default
        try files.createDirectory(
            at: docs.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try files.createDirectory(
            at: root.appendingPathComponent("docs-private"), withIntermediateDirectories: true)
        for path in [
            "docs/a.png", "docs/sub/b.png", "docs/100%25.png", "docs-private/c.png", "secret.png",
            "docs/note.md", "other.markdown", "docs/run.command",
        ] {
            try Data("x".utf8).write(to: root.appendingPathComponent(path))
        }
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func link(_ name: String, to target: String) throws {
        try FileManager.default.createSymbolicLink(
            at: docs.appendingPathComponent(name),
            withDestinationURL: root.appendingPathComponent(target))
    }

    // MARK: - Image paths

    func testImagesInsideTheFolderResolve() {
        XCTAssertEqual(ImagePath.resolve("a.png", in: docs)?.lastPathComponent, "a.png")
        XCTAssertEqual(ImagePath.resolve("sub/b.png", in: docs)?.lastPathComponent, "b.png")
        XCTAssertEqual(ImagePath.resolve("sub/../a.png", in: docs)?.lastPathComponent, "a.png")
        // The path arrives decoded; it must not be decoded a second time.
        XCTAssertEqual(ImagePath.resolve("100%25.png", in: docs)?.lastPathComponent, "100%25.png")
        XCTAssertNotNil(ImagePath.resolve("etc/hosts", in: URL(fileURLWithPath: "/")))
    }

    func testTraversalIsRefused() {
        for path in [
            "../secret.png", "\u{368}/../../secret.png", "sub/../../secret.png",
            "../docs-private/c.png", "", "..",
        ] {
            XCTAssertNil(ImagePath.resolve(path, in: docs), path)
        }
    }

    func testSymlinkOutOfTheFolderIsRefused() throws {
        try link("leak.png", to: "secret.png")
        try link("up", to: "docs-private")
        XCTAssertNil(ImagePath.resolve("leak.png", in: docs))
        XCTAssertNil(ImagePath.resolve("up/c.png", in: docs))
    }

    func testSymlinksWithinOrToTheFolderWork() throws {
        try link("alias.png", to: "docs/a.png")
        XCTAssertEqual(ImagePath.resolve("alias.png", in: docs)?.lastPathComponent, "a.png")
        let alias = root.appendingPathComponent("docs-alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: docs)
        XCTAssertNotNil(ImagePath.resolve("a.png", in: alias))
    }

    // MARK: - Links

    func testOnlyWebAndMailLinksOpenExternally() throws {
        for good in ["http://a.com", "HTTPS://a.com", "mailto:a@b.c"] {
            XCTAssertTrue(LinkPolicy.opensExternally(try XCTUnwrap(URL(string: good))), good)
        }
        for bad in ["file:///bin/ls", "ssh://host", "x-apple.systempreferences:", "javascript:1"] {
            XCTAssertFalse(LinkPolicy.opensExternally(try XCTUnwrap(URL(string: bad))), bad)
        }
    }

    func testLocalLinksOpenMarkdownAndOnlyRevealTheRest() throws {
        guard case .open(let note) = LinkPolicy.localAction(forHref: "note.md#x", baseDir: docs),
            case .open(let other) = LinkPolicy.localAction(
                forHref: "../other.markdown", baseDir: docs),
            case .reveal(let script) = LinkPolicy.localAction(
                forHref: "run.command", baseDir: docs)
        else { return XCTFail("wrong action") }
        XCTAssertEqual(note.lastPathComponent, "note.md")
        XCTAssertEqual(other.lastPathComponent, "other.markdown")
        XCTAssertEqual(script.lastPathComponent, "run.command")
        XCTAssertEqual(LinkPolicy.localAction(forHref: "missing.md", baseDir: docs), .ignore)
        XCTAssertEqual(LinkPolicy.localAction(forHref: "//host/x.md", baseDir: docs), .ignore)
        XCTAssertEqual(LinkPolicy.localAction(forHref: "note.md", baseDir: nil), .ignore)
        // A .md name that is really a link to something else is judged by its target.
        try link("trick.md", to: "docs/run.command")
        guard case .reveal = LinkPolicy.localAction(forHref: "trick.md", baseDir: docs) else {
            return XCTFail("symlinked script must not open")
        }
    }

    // MARK: - Text

    func testFirstDivergingLine() {
        // swiftlint:disable:next large_tuple - a test table
        let cases: [(String, String, Int)] = [
            ("", "", 1), ("a\nb", "a\nb", 2), ("a\nb", "a\nc", 1), ("a", "a\nb", 1),
            ("a\n", "a\nb", 1), ("ab", "a\nb", 0), ("a\nb\nc", "a", 1), ("", "\nx", 1),
            ("x\na", "y\na", 0), ("a\nb", "a\nbc", 1),
        ]
        for (old, new, line) in cases {
            XCTAssertEqual(
                LineDiff.firstDivergingLine(old: old, new: new), line, "\(old) → \(new)")
        }
    }

    func testJSLiteralEscapes() throws {
        for value in ["", "a\"b\\c\n</script>", "'; alert(1) //", "\u{2028}é🎉\0"] {
            let literal = jsLiteral(value)
            XCTAssertTrue(literal.hasPrefix("\"") && literal.hasSuffix("\""))
            XCTAssertFalse(literal.contains("\n"))
            XCTAssertEqual(try JSONDecoder().decode(String.self, from: Data(literal.utf8)), value)
        }
    }

    func testTextRoundTripsByteForByte() throws {
        for source in [
            "", "a", "a\nb\n", "a\r\nb\r\n", "a\rb", "\u{FEFF}a\r\nb", "\u{FEFF}",
            "\u{FEFF}\u{FEFF}x",
            "\r\u{34D}", "a\r\n\u{34D}b\r\n", "\u{368}",
        ] {
            let data = Data(source.utf8)
            let decoded = try XCTUnwrap(MarkdownText(data: data))
            XCTAssertFalse(decoded.text.utf8.contains(0x0D))
            XCTAssertEqual(decoded.encoded(), data, source.debugDescription)
        }
        XCTAssertNil(MarkdownText(data: Data([0xFF, 0xFE, 0x00])))
    }

    // MARK: - File events

    private func wait(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func descriptors(for file: URL) -> Int {
        // The unique temp folder name keeps other tests' descriptors out of the count.
        let target = root.lastPathComponent + "/docs/" + file.lastPathComponent
        return (0..<Int32(getdtablesize())).filter { fd in
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return false }
            return String(cString: buffer).hasSuffix(target)
        }.count
    }

    func testReleasingTheSourceClosesItsDescriptor() {
        let file = docs.appendingPathComponent("note.md")
        for _ in 0..<5 {
            var source: FileEventSource? = FileEventSource(path: file.path) {}
            XCTAssertNotNil(source)
            XCTAssertEqual(descriptors(for: file), 1)
            source = nil  // no stop(): deinit alone must close it
            wait(0.05)
            XCTAssertEqual(descriptors(for: file), 0)
        }
    }

    /// A replace followed at once by a write (one debounce window) must still be followed.
    func testFollowsAFileReplacedThenWritten() throws {
        let file = docs.appendingPathComponent("note.md")
        var changes = 0
        let source = FileEventSource(path: file.path) { changes += 1 }
        defer { source.stop() }
        try Data("new".utf8).write(to: file, options: .atomic)
        let first = try FileHandle(forWritingTo: file)
        try first.seekToEnd()
        try first.write(contentsOf: Data("more".utf8))
        try first.close()
        wait(0.5)
        XCTAssertGreaterThan(changes, 0)

        changes = 0
        let second = try FileHandle(forWritingTo: file)
        try second.seekToEnd()
        try second.write(contentsOf: Data("again".utf8))
        try second.close()
        wait(0.3)
        XCTAssertGreaterThan(changes, 0, "the source is still attached to the replaced file")
    }
}
