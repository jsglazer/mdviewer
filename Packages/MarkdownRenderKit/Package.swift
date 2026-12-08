// swift-tools-version: 6.2
//
// MarkdownRenderKit — the rendering engine shared by mdview (viewer) and mdedit (editor):
// the WKWebView preview (markdown-it, KaTeX, highlight.js, callouts, highlights,
// frontmatter, relative images), Outline/Find sidebars, Print Preview + PDF export,
// and the CodeMirror 6 editor view.
//
// Resources are copied verbatim (not processed) so the render template, its scripts,
// stylesheets and the KaTeX fonts stay side by side in one folder: katex.min.css
// references its fonts by bare filename.
import PackageDescription

let package = Package(
    name: "MarkdownRenderKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MarkdownRenderKit", targets: ["MarkdownRenderKit"])
    ],
    dependencies: [
        // Shared look for all my apps (https://github.com/jsglazer/devstyle): style profiles
        // for the preview and editor, and the app's Style Profile menu and Settings section.
        .package(url: "https://github.com/jsglazer/devstyle", exact: "1.0.5"),
        .package(path: "../MarkdownCore"),
    ],
    targets: [
        .target(
            name: "MarkdownRenderKit",
            dependencies: [
                .product(name: "DevStyleKit", package: "devstyle"), "MarkdownCore",
            ],
            resources: [.copy("Resources")],
            swiftSettings: [
                // Match the app targets: UI code, main-actor by default.
                .defaultIsolation(MainActor.self),
                .swiftLanguageMode(.v5),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .testTarget(name: "MarkdownRenderKitTests", dependencies: ["MarkdownRenderKit"]),
    ]
)
