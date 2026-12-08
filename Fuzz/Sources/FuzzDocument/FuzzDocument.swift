import Foundation

// build.sh compiles MarkdownCore's sources into the same module, where there is nothing to import.
#if canImport(MarkdownCore)
    import MarkdownCore
#endif

/// Exercises MarkdownText (reading and writing a document) and the WebView handoff.
///
/// Invariants checked:
///   - The text given to the editor never contains a carriage return.
///   - A file whose line endings are all `\n` is written back byte for byte.
///   - Saving and reopening gives the same text.
///   - jsLiteral produces a literal that decodes to the same text.
public func fuzzDocument(_ start: UnsafePointer<UInt8>, _ count: Int) -> CInt {
    let data = Data(bytes: start, count: count)
    guard let document = MarkdownText(data: data) else { return 0 }

    precondition(!document.text.utf8.contains(0x0D), "carriage return left in text")
    let saved = document.encoded()
    if !data.contains(0x0D) { precondition(saved == data, "round-trip mismatch") }
    precondition(MarkdownText(data: saved)?.text == document.text, "reopened text differs")

    let literal = Data(jsLiteral(document.text).utf8)
    precondition((try? JSONDecoder().decode(String.self, from: literal)) == document.text)
    return 0
}
