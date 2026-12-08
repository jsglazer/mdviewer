import XCTest

@testable import MarkdownRenderKit

/// `vendor-src/package.json` must name the library versions that are actually committed.
final class VendorTests: XCTestCase {
    private struct Manifest: Decodable {
        let dependencies: [String: String]
    }

    @MainActor
    func testManifestMatchesTheCommittedLibraries() throws {
        let manifest = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../vendor-src/package.json").standardizedFileURL
        let versions = try JSONDecoder().decode(
            Manifest.self, from: Data(contentsOf: manifest)
        ).dependencies
        let markers = [
            "markdown-it": ("markdown-it.min", "markdown-it %@ "),
            "@highlightjs/cdn-assets": ("highlight.min", "Highlight.js v%@ "),
            "dompurify": ("purify.min", "DOMPurify %@ "),
            "katex": ("katex.min", "version:\"%@\""),
        ]
        XCTAssertEqual(Set(versions.keys), Set(markers.keys))
        for (name, (file, marker)) in markers {
            let url = try XCTUnwrap(RenderResources.url(forResource: file, withExtension: "js"))
            let source = try String(contentsOf: url, encoding: .utf8)
            let expected = marker.replacingOccurrences(of: "%@", with: versions[name] ?? "?")
            XCTAssertTrue(source.contains(expected), "\(name): run `make vendor`")
        }
    }
}
