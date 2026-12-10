#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="$ROOT/.tools"
PROXY="${CLASH_PROXY:-http://127.0.0.1:7890}"
PROTOC_VERSION="29.3"
SWIFT_PROTOBUF_VERSION="1.28.2"
mkdir -p "$TOOLS/downloads"

fetch() {
  local url="$1" output="$2"
  curl --fail --location --show-error --retry 2 --connect-timeout 15 \
    --proxy "$PROXY" --output "$output" "$url"
}

if [[ ! -x "$TOOLS/protoc/bin/protoc" ]]; then
  archive="$TOOLS/downloads/protoc-${PROTOC_VERSION}-osx-x86_64.zip"
  fetch "https://github.com/protocolbuffers/protobuf/releases/download/v${PROTOC_VERSION}/protoc-${PROTOC_VERSION}-osx-x86_64.zip" "$archive"
  mkdir -p "$TOOLS/protoc"
  unzip -oq "$archive" -d "$TOOLS/protoc"
fi

if [[ ! -d "$TOOLS/swift-protobuf/.git" ]]; then
  git -c http.proxy="$PROXY" clone --depth 1 --branch "$SWIFT_PROTOBUF_VERSION" \
    https://github.com/apple/swift-protobuf.git "$TOOLS/swift-protobuf"
fi

if [[ ! -x "$TOOLS/swift-protobuf/.build/release/protoc-gen-swift" ]]; then
  (cd "$TOOLS/swift-protobuf" && swift build -c release --product protoc-gen-swift)
fi

"$TOOLS/protoc/bin/protoc" --version
"$TOOLS/swift-protobuf/.build/release/protoc-gen-swift" --version
