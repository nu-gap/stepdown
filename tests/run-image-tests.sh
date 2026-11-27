#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
clang $(gnustep-config --objc-flags) -std=gnu99 -Isrc \
    tests/ImageLoading.m src/StepDownDocument.m src/MarkdownRenderer.m \
    src/StepDownImageLoader.m src/StepDownLinkOpener.m \
    -o "$test_dir/ImageLoading" $(gnustep-config --gui-libs) -lcurl
python3 tests/image-server.py "$test_dir/ImageLoading"
