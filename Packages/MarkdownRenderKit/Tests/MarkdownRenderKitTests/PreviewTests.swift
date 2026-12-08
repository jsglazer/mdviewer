import SwiftUI
import WebKit
import XCTest

@testable import MarkdownRenderKit

/// Renders documents through the real page in a WebView.
@MainActor
final class PreviewTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var window: NSWindow?

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("mdview-kit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let png = try XCTUnwrap(
            Data(
                base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk"
                    + "+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        for name in ["a.png", "my image.png", "100%25.png"] {
            try png.write(to: folder.appendingPathComponent(name))
        }
        let outside = folder.appendingPathExtension("outside.png")
        try png.write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("leak.png"), withDestinationURL: outside)
    }

    override func tearDown() async throws {
        window?.close()
        window = nil
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.removeItem(at: folder.appendingPathExtension("outside.png"))
    }

    private func waitUntil(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<200 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("timed out")
    }

    /// Shows `markdown` in a MarkdownView and returns its WebView once rendered.
    private func render(_ markdown: String) async throws -> WKWebView {
        let controller = MarkdownController()
        let view = MarkdownView(
            markdown: markdown, controller: controller, autoScrollMode: .none, customCSS: "",
            showLineNumbers: false, baseDir: folder)
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: 0, width: 600, height: 400), styleMask: [.borderless],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        self.window = window
        var webView: WKWebView?
        try await waitUntil {
            webView = controller.coordinator?.webView
            guard let webView, !webView.isLoading else { return false }
            return try await self.bool(
                "!!window.setMarkdown && document.getElementById('content').children.length > 0",
                in: webView)
        }
        return try XCTUnwrap(webView)
    }

    private func bool(_ script: String, in webView: WKWebView) async throws -> Bool {
        try await webView.evaluateJavaScript("!!(\(script))") as? Bool ?? false
    }

    private func string(_ script: String, in webView: WKWebView) async throws -> String {
        try await webView.evaluateJavaScript("String(\(script))") as? String ?? ""
    }

    func testDocumentScriptsNeverRun() async throws {
        let webView = try await render(
            """
            <img src="x" onerror="window.pwned = 1"> <b onclick="window.pwned = 1">bold</b>

            <script>window.pwned = 1</script><iframe srcdoc="x"></iframe>
            <style>body { display: none }</style><form action="https://a.com"><input></form>
            <a href="javascript:window.pwned=1">js</a> <a href="file:///bin/ls">file</a>
            <a href="mdview-img://local/x.svg">img</a> <a href="https://a.com">web</a>

            <details><summary>More</summary>kept</details>
            """)
        try await Task.sleep(for: .milliseconds(300))
        let pwned = try await bool("window.pwned", in: webView)
        XCTAssertFalse(pwned)
        let bad = try await string(
            "document.querySelectorAll('#content :is(script, iframe, style, form, [onerror], "
                + "[onclick])').length", in: webView)
        XCTAssertEqual(bad, "0")
        let links = try await string(
            "Array.from(document.querySelectorAll('#content a[href]'), a => a.href)", in: webView)
        XCTAssertEqual(links, "https://a.com/")
        let kept = try await bool("document.querySelector('#content details summary')", in: webView)
        XCTAssertTrue(kept)
    }

    /// The policy must hold even if something got past the sanitizer.
    func testContentSecurityPolicyBlocksInlineScriptAndTheNetwork() async throws {
        let webView = try await render("text")
        _ = try await webView.evaluateJavaScript(
            """
            window.blocked = [];
            document.addEventListener('securitypolicyviolation',
                e => window.blocked.push(e.effectiveDirective));
            document.getElementById('content').innerHTML =
                '<img src="data:," onerror="window.pwned = 1"><img src="https://example.invalid/a.png">';
            const remote = document.createElement('script');
            remote.src = 'https://example.invalid/a.js';
            document.head.append(remote);
            0
            """)
        try await waitUntil {
            try await self.bool(
                "['script-src-attr', 'script-src-elem', 'img-src']"
                    + ".every(d => window.blocked.includes(d))", in: webView)
        }
        let pwned = try await bool("window.pwned", in: webView)
        XCTAssertFalse(pwned)
    }

    func testImagesLoadFromTheDocumentFolderOnly() async throws {
        let webView = try await render(
            """
            ![ok](a.png) ![ok](<my image.png>) ![ok](my%20image.png) ![ok](100%2525.png)
            <img alt="ok" src="a.png"> <img alt="ok" srcset="a.png 1x">
            ![no](leak.png)

            `![code](a.png)`
            """)
        try await waitUntil {
            try await self.bool("Array.from(document.images).every(i => i.complete)", in: webView)
        }
        let loaded = try await string(
            "Array.from(document.images, i => i.alt + (i.naturalWidth > 0))", in: webView)
        XCTAssertEqual(loaded, "oktrue,oktrue,oktrue,oktrue,oktrue,oktrue,nofalse")
        let code = try await string(
            "document.querySelector('#content code').textContent", in: webView)
        XCTAssertEqual(code, "![code](a.png)")
    }

    func testRenderingFeaturesSurviveSanitizing() async throws {
        let long = String(repeating: "let value = 1;\n", count: 2000)
        let webView = try await render(
            """
            ---
            title: T
            ---
            # Head

            - [x] done

            > [!note]- Title
            > body

            ==mark== $x^2$ and $$\\frac{a}{b}$$ and `<div>`

            ```
            \(long)```

            ```swift
            let value = 1
            ```
            """)
        for selector in [
            "pre.md-frontmatter strong", "h1#h-head[data-md-line]",
            "li input[type=checkbox][checked][disabled]",
            ".callout.callout-collapsed[data-callout=note] .callout-content", "mark",
            ".katex math semantics annotation", ".katex-display",
            "code.language-swift .hljs-keyword",
        ] {
            let found = try await bool(
                "document.querySelector('#content ' + \(jsLiteral(selector)))", in: webView)
            XCTAssertTrue(found, selector)
        }
        // Too long for language guessing: shown as plain text, complete.
        let plain = try await string(
            "Array.from(document.querySelectorAll('pre:not(.md-frontmatter) code'))"
                + ".filter(c => c.textContent.length > 20000 && !c.children.length).length",
            in: webView)
        XCTAssertEqual(plain, "1")
    }

    func testEditorLoadsUnderItsPolicyAndKeepsText() async throws {
        let editor = EditorController(
            options: EditorOptions(
                lineNumbers: true, lineWrapping: true, fontFamily: "Menlo", fontSize: 14))
        let text = "# Hi\n<img src=x onerror=\"window.pwned = 1\">\n</script>'\"\\"
        editor.load(text: text)
        try await waitUntil {
            try await self.bool(
                "document.querySelector('.cm-content')?.textContent.includes('onerror')",
                in: editor.webView)
        }
        let pwned = try await bool("window.pwned", in: editor.webView)
        XCTAssertFalse(pwned)
        // CodeMirror's own styles must not be blocked.
        let display = try await string(
            "getComputedStyle(document.querySelector('.cm-editor')).display", in: editor.webView)
        XCTAssertEqual(display, "flex")
        let inline = try await bool(
            "(() => { const s = document.createElement('script'); s.textContent = 'window.pwned = 1';"
                + " document.body.append(s); return window.pwned; })()", in: editor.webView)
        XCTAssertFalse(inline)
    }

    func testOnlyTheBundledPageMayBeNavigatedTo() throws {
        let page = try XCTUnwrap(RenderResources.templateURL)
        let anchor = try XCTUnwrap(URL(string: page.absoluteString + "#part"))
        let query = try XCTUnwrap(URL(string: page.absoluteString + "?x"))
        XCTAssertTrue(RenderResources.isPage(page, page))
        XCTAssertTrue(RenderResources.isPage(anchor, page))
        XCTAssertFalse(RenderResources.isPage(query, page))
        XCTAssertFalse(
            RenderResources.isPage(URL(fileURLWithPath: "/tmp/render-template.html"), page))
    }
}
