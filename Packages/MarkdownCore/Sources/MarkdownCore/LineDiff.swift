/// Finds where new content starts after a file update ("Jump to New").
public enum LineDiff {
    /// The 0-based index of the first line that differs, or the shorter text's line count when
    /// one text is a line-for-line prefix of the other. One pass over the bytes, no line arrays.
    public static func firstDivergingLine(old: String, new: String) -> Int {
        let newline = UInt8(ascii: "\n")
        var line = 0
        var oldBytes = old.utf8.makeIterator()
        var newBytes = new.utf8.makeIterator()
        while true {
            switch (oldBytes.next(), newBytes.next()) {
            case (nil, nil):
                return line + 1
            case (nil, let next?), (let next?, nil):
                // The shorter text ended: its last line is unchanged only if the longer one
                // breaks the line at the same place.
                return next == newline ? line + 1 : line
            case (let lhs?, let rhs?):
                if lhs != rhs { return line }
                if lhs == newline { line += 1 }
            }
        }
    }
}
