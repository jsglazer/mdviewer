import Foundation

/// Locates the bundled render template and its sibling assets (scripts, stylesheets,
/// KaTeX fonts) inside this package's resource bundle.
public enum RenderResources {
    /// `render-template.html`, the page every preview and print WebView loads.
    public static var templateURL: URL? {
        Bundle.module.url(
            forResource: "render-template", withExtension: "html", subdirectory: "Resources")
    }

    /// The folder holding the template and everything it references; WebViews are
    /// granted read access to exactly this directory.
    public static var directoryURL: URL? { templateURL?.deletingLastPathComponent() }

    /// True when `url` is exactly the bundled `page` (ignoring any #fragment). A query never
    /// matches, and neither does a same-named file elsewhere.
    static func isPage(_ url: URL, _ page: URL?) -> Bool {
        guard let page, url.isFileURL, url.query == nil else { return false }
        return url.resolvingSymlinksInPath().path == page.resolvingSymlinksInPath().path
    }

    /// URL of any other bundled asset (e.g. the editor page and its script).
    public static func url(forResource name: String, withExtension ext: String) -> URL? {
        Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Resources")
    }
}

extension Notification.Name {
    // `object` is the preview's window; see `FrontDocumentTracker.isAddressed`.
    /// Posted when the user asks for in-document Find (⌘F inside a preview).
    public static let mdviewOpenFind = Notification.Name("mdviewOpenFind")
    /// Posted when Escape is pressed inside a preview, to dismiss the find bar.
    public static let mdviewCloseFind = Notification.Name("mdviewCloseFind")
}
