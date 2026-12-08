import Foundation

/// Maps an image request from the preview to a file inside the document's folder.
public enum ImagePath {
    /// The file for `relativePath` (already percent-decoded), or nil when it is outside `baseDir`.
    /// Symlinks are resolved on both sides first, so neither `../` nor a symlink sitting next to
    /// the document can reach a file elsewhere.
    public static func resolve(_ relativePath: String, in baseDir: URL) -> URL? {
        guard !relativePath.utf8.contains(0) else { return nil }
        let base = baseDir.standardizedFileURL.resolvingSymlinksInPath()
        let file = base.appendingPathComponent(relativePath).standardizedFileURL
            .resolvingSymlinksInPath()
        return contains(file, in: base) ? file : nil
    }

    /// True when `file` is strictly inside `folder`. Compares whole path components, so
    /// `/docs-private` is not inside `/docs`.
    public static func contains(_ file: URL, in folder: URL) -> Bool {
        let parent = folder.pathComponents
        let child = file.pathComponents
        return child.count > parent.count && Array(child.prefix(parent.count)) == parent
            && !child.contains("..")
    }
}
