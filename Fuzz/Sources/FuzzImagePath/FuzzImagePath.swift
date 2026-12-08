import Foundation

// build.sh compiles MarkdownCore's sources into the same module, where there is nothing to import.
#if canImport(MarkdownCore)
    import MarkdownCore
#endif

/// Exercises ImagePath.resolve, which ImageSchemeHandler uses for every image request.
///
/// Security invariant: a resolved path MUST be inside baseDir. A crash here means a document can
/// read files outside its own folder. Checked on the path text, independently of the
/// component-wise comparison `resolve` itself makes.
public func fuzzImagePath(_ start: UnsafePointer<UInt8>, _ count: Int) -> CInt {
    guard
        let input = String(
            bytes: UnsafeBufferPointer(start: start, count: count),
            encoding: .utf8)
    else { return 0 }

    let baseDir = URL(fileURLWithPath: "/tmp/fuzz-base")
    let prefix = baseDir.standardizedFileURL.resolvingSymlinksInPath().path + "/"
    for path in [input, input.removingPercentEncoding ?? input] {
        guard let resolved = ImagePath.resolve(path, in: baseDir) else { continue }
        precondition(
            resolved.path.utf8.starts(with: prefix.utf8), "escaped baseDir: \(resolved.path)")
        precondition(!resolved.path.components(separatedBy: "/").contains(".."))
    }
    return 0
}
