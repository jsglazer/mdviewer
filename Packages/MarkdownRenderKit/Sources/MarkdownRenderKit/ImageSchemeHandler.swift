import WebKit

/// Serves images referenced by the document via a custom scheme, streaming the file from the
/// document's directory rather than embedding base64 in the source. Files are read off the
/// main thread.
public final class ImageSchemeHandler: NSObject, WKURLSchemeHandler {
    public static let scheme = "mdview-img"
    private let baseDir: URL
    /// Requests WebKit is still waiting for. Answering one it has stopped raises an exception.
    private var active: Set<ObjectIdentifier> = []

    public init(baseDir: URL) { self.baseDir = baseDir }

    public static func mime(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "bmp": return "image/bmp"
        case "": return "application/octet-stream"
        default: return "image/\(ext.lowercased())"
        }
    }

    public func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        // URL form: mdview-img://local/<percent-encoded relative path>
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL)); return
        }
        let id = ObjectIdentifier(task)
        active.insert(id)
        let path = String(url.path(percentEncoded: false).drop { $0 == "/" })
        let baseDir = baseDir
        Task {
            let data = await Task.detached { Self.read(path, in: baseDir) }.value
            guard active.remove(id) != nil else { return }
            guard let data else {
                task.didFailWithError(URLError(.fileDoesNotExist)); return
            }
            let mime = Self.mime(forExtension: (path as NSString).pathExtension)
            task.didReceive(
                URLResponse(
                    url: url, mimeType: mime, expectedContentLength: data.count,
                    textEncodingName: nil))
            task.didReceive(data)
            task.didFinish()
        }
    }

    public func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        active.remove(ObjectIdentifier(task))
    }

    /// Only regular files inside the document's folder (a pipe or device could block forever).
    private nonisolated static func read(_ path: String, in baseDir: URL) -> Data? {
        guard let file = ImagePath.resolve(path, in: baseDir),
            (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
        else { return nil }
        return try? Data(contentsOf: file)
    }
}
