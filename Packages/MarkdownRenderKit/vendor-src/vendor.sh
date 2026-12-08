#!/bin/sh
# Copies the pinned libraries from node_modules into the package's Resources folder.
set -eu
cd "$(dirname "$0")"
out=../Sources/MarkdownRenderKit/Resources
cp node_modules/markdown-it/dist/markdown-it.min.js "$out/"
cp node_modules/@highlightjs/cdn-assets/highlight.min.js "$out/"
cp node_modules/dompurify/dist/purify.min.js "$out/"
cp node_modules/katex/dist/katex.min.js "$out/"
cp node_modules/katex/dist/fonts/* "$out/"
# Resources is one flat folder, so the stylesheet names its fonts without "fonts/".
sed 's#url(fonts/#url(#g' node_modules/katex/dist/katex.min.css > "$out/katex.min.css"
