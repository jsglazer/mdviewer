import Foundation

/// A Markdown file's text plus what is needed to write it back unchanged: its line-ending style
/// and UTF-8 byte-order mark. `text` always uses `\n`.
public struct MarkdownText: Equatable {
    public enum LineEnding: String {
        case lf = "\n"
        case crlf = "\r\n"
        case cr = "\r"
    }

    public var text: String
    public var lineEnding: LineEnding
    public var hasByteOrderMark: Bool

    private static let bom = Data([0xEF, 0xBB, 0xBF])

    public init(text: String = "") {
        self.text = text
        lineEnding = .lf
        hasByteOrderMark = false
    }

    /// Nil when `data` is not UTF-8.
    public init?(data: Data) {
        hasByteOrderMark = data.starts(with: Self.bom)
        let body = hasByteOrderMark ? Data(data.dropFirst(Self.bom.count)) : data
        // Not String(data:encoding:), which silently drops a second byte-order mark. Invalid bytes
        // are replaced while decoding, so they show up as a difference.
        // swiftlint:disable:next optional_data_string_conversion - validated on the next line
        let string = String(decoding: body, as: UTF8.self)
        guard string.utf8.elementsEqual(body) else { return nil }
        lineEnding = Self.detectLineEnding(in: string)
        text = Self.normalized(string)
    }

    /// The bytes written to disk: `text` with the original line endings and BOM.
    public func encoded() -> Data {
        var data = hasByteOrderMark ? Self.bom : Data()
        if lineEnding == .lf {
            data.append(contentsOf: text.utf8)
        } else {
            // By byte, as in `normalized`.
            let ending = Array(lineEnding.rawValue.utf8)
            var bytes: [UInt8] = []
            bytes.reserveCapacity(text.utf8.count)
            for byte in text.utf8 {
                if byte == 0x0A { bytes += ending } else { bytes.append(byte) }
            }
            data.append(contentsOf: bytes)
        }
        return data
    }

    /// The first line break decides the style; a file with none counts as LF.
    public static func detectLineEnding(in string: String) -> LineEnding {
        // Bytes, not Characters: Swift treats "\r\n" as one Character.
        let bytes = string.utf8
        guard let index = bytes.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }),
            bytes[index] == 0x0D
        else { return .lf }
        let next = bytes.index(after: index)
        return next < bytes.endIndex && bytes[next] == 0x0A ? .crlf : .cr
    }

    /// `string` with every `\r\n` and `\r` turned into `\n`. Works on bytes: Foundation's string
    /// search skips a line break that is followed by a combining mark.
    public static func normalized(_ string: String) -> String {
        guard string.utf8.contains(0x0D) else { return string }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(string.utf8.count)
        var afterReturn = false
        for byte in string.utf8 {
            if byte != 0x0A || !afterReturn { bytes.append(byte == 0x0D ? 0x0A : byte) }
            afterReturn = byte == 0x0D
        }
        // swiftlint:disable:next optional_data_string_conversion - already valid UTF-8
        return String(decoding: bytes, as: UTF8.self)
    }
}
