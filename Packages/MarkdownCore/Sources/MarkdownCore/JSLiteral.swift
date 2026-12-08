import Foundation

/// `value` as a JavaScript string literal (quotes included), safe to splice into a script.
/// Every string passed to a WebView's `evaluateJavaScript` goes through this.
public func jsLiteral(_ value: String) -> String {
    // Encoding a String cannot fail; the empty literal only satisfies the compiler.
    guard let data = try? JSONEncoder().encode(value),
        let literal = String(data: data, encoding: .utf8)
    else { return "\"\"" }
    return literal
}
