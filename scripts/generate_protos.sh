#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS_DIR="$ROOT/.tools"
PROTO_SRC="$ROOT/proto"
OUT_DIR="$ROOT/Generated/Protos"
PROTOC="$TOOLS_DIR/protoc/bin/protoc"
GEN_SWIFT="$TOOLS_DIR/swift-protobuf/.build/release/protoc-gen-swift"

[[ -x "$PROTOC" ]] || { echo "缺少 protoc，先运行 scripts/bootstrap_tools.sh"; exit 1; }
[[ -x "$GEN_SWIFT" ]] || { echo "缺少 protoc-gen-swift，先运行 scripts/bootstrap_tools.sh"; exit 1; }
[[ -d "$PROTO_SRC" ]] || { echo "缺少协议源目录 $PROTO_SRC"; exit 1; }

PROTO_FILES=("$PROTO_SRC"/**/*.proto(N))
(( ${#PROTO_FILES} > 0 )) || { echo "proto/ 中没有 .proto 文件"; exit 1; }
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

"$PROTOC" \
  --plugin="$GEN_SWIFT" \
  --swift_out="$OUT_DIR" \
  --swift_opt=FileNaming=FullPath \
  -I "$PROTO_SRC" \
  "${PROTO_FILES[@]}"

python3 "$ROOT/scripts/dedup_proto_files.py"
echo "生成 $(find "$OUT_DIR" -name '*.swift' | wc -l | tr -d ' ') 个 Swift 文件"
