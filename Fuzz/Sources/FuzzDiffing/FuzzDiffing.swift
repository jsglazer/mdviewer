import Foundation

// build.sh compiles MarkdownCore's sources into the same module, where there is nothing to import.
#if canImport(MarkdownCore)
    import MarkdownCore
#endif

/// Exercises LineDiff.firstDivergingLine, which finds where new content starts after a file
/// update ("Jump to New").
///
/// Invariants checked:
///   - The result matches a plain line-by-line comparison.
///   - Identical inputs always return the line count (no spurious divergence).
public func fuzzDiffing(_ start: UnsafePointer<UInt8>, _ count: Int) -> CInt {
    guard
        count >= 2,
        let input = String(
            bytes: UnsafeBufferPointer(start: start, count: count),
            encoding: .utf8)
    else { return 0 }

    let mid =
        input.index(input.startIndex, offsetBy: count / 2, limitedBy: input.endIndex)
        ?? input.endIndex
    let old = String(input[..<mid])
    let new = String(input[mid...])

    let oldLines = old.utf8.split(separator: 0x0A, omittingEmptySubsequences: false).map(Array.init)
    let newLines = new.utf8.split(separator: 0x0A, omittingEmptySubsequences: false).map(Array.init)
    let shorter = min(oldLines.count, newLines.count)
    let expected = (0..<shorter).first { oldLines[$0] != newLines[$0] } ?? shorter

    let result = LineDiff.firstDivergingLine(old: old, new: new)
    precondition(result == expected, "expected line \(expected), got \(result)")
    precondition(
        LineDiff.firstDivergingLine(old: old, new: old) == oldLines.count,
        "identical inputs must diverge at end")
    return 0
}
