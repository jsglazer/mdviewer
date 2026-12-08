// swift-tools-version: 5.9
//
// MarkdownCore — mdview's pure logic, with no UI and no dependencies: image-path resolution,
// link policy, line diffing, text decoding/encoding, the Swift → JavaScript string literal and
// the file event source. MarkdownRenderKit (and so the app) uses it, and the fuzzers in Fuzz/
// compile these same sources on Linux, so only Foundation and Dispatch may be imported here.
import PackageDescription

let package = Package(
    name: "MarkdownCore",
    platforms: [.macOS(.v13)],
    products: [.library(name: "MarkdownCore", targets: ["MarkdownCore"])],
    targets: [
        .target(name: "MarkdownCore"),
        .testTarget(name: "MarkdownCoreTests", dependencies: ["MarkdownCore"]),
    ]
)
