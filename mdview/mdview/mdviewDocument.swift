import MarkdownRenderKit
import SwiftUI
import UniformTypeIdentifiers

/// A Markdown file, viewed and (optionally) edited.
///
/// The editor always works on `\n`-separated text; `MarkdownText` remembers the file's own
/// line-ending style and UTF-8 byte-order mark on read and restores them on write, so saving
/// an untouched CRLF or BOM file leaves it byte-for-byte identical. The trailing
/// newline (or its absence) is part of `text` and is never added or stripped.
struct mdviewDocument: FileDocument {  // swiftlint:disable:this type_name
    private var content = MarkdownText()

    var text: String {
        get { content.text }
        set { content.text = newValue }
    }

    init() {}

    static let readableContentTypes: [UTType] = [
        UTType(filenameExtension: "md") ?? .plainText,
        UTType(filenameExtension: "markdown") ?? .plainText,
    ]

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard let decoded = MarkdownText(data: data) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        content = decoded
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        .init(regularFileWithContents: content.encoded())
    }
}
