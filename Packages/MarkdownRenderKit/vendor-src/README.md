# Vendored preview libraries

`package.json` records the exact version of every JavaScript library the preview page loads: markdown-it, highlight.js, KaTeX and DOMPurify. The copies in `../Sources/MarkdownRenderKit/Resources` are committed, so building the app never needs Node.

Dependabot checks this manifest every week. To take an update, change the pinned version, then run `make vendor` from the repository root and commit `package.json`, `package-lock.json` and the changed files in `Resources` together. A test fails while the manifest and the committed files disagree, so a Dependabot pull request stays red until `make vendor` has been run on it.
