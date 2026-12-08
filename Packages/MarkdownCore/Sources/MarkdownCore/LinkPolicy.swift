import Foundation

/// Decides what a clicked link in an (untrusted) document may do.
public enum LinkPolicy {
    /// The only schemes handed to other apps.
    public static let externalSchemes: Set<String> = ["http", "https", "mailto"]
    public static let markdownExtensions: Set<String> = ["md", "markdown"]

    public enum LocalAction: Equatable {
        /// A Markdown file: open it in mdview.
        case open(URL)
        /// Anything else that exists: show it in Finder, never launch it.
        case reveal(URL)
        case ignore
    }

    public static func opensExternally(_ url: URL) -> Bool {
        externalSchemes.contains(url.scheme?.lowercased() ?? "")
    }

    /// Resolves a link with no scheme (`notes/other.md#part`) against the document's folder.
    public static func localAction(forHref href: String, baseDir: URL?) -> LocalAction {
        let path = String(href.prefix { $0 != "#" && $0 != "?" })
        guard let decoded = path.removingPercentEncoding, !decoded.isEmpty,
            !decoded.hasPrefix("//"), !decoded.utf8.contains(0)
        else { return .ignore }
        if decoded.hasPrefix("/") { return localAction(for: URL(fileURLWithPath: decoded)) }
        guard let baseDir else { return .ignore }
        return localAction(for: baseDir.appendingPathComponent(decoded))
    }

    public static func localAction(for file: URL) -> LocalAction {
        let target = file.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory)
        else { return .ignore }
        let isMarkdown = markdownExtensions.contains(target.pathExtension.lowercased())
        return isMarkdown && !isDirectory.boolValue ? .open(target) : .reveal(target)
    }
}
