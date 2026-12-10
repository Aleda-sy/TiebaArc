#!/bin/zsh
set -euo pipefail

OUT="$1"
URL="$2"
MIN_BYTES="${3:-1000}"
PROXY="${CLASH_PROXY:-http://127.0.0.1:7890}"
mkdir -p "$(dirname "$OUT")"
curl --fail --location --show-error --retry 2 --connect-timeout 15 \
  --proxy "$PROXY" --output "$OUT.part" "$URL"
SIZE="$(stat -f%z "$OUT.part")"
if (( SIZE < MIN_BYTES )); then
  rm -f "$OUT.part"
  echo "下载文件过小：$SIZE < $MIN_BYTES" >&2
  exit 1
fi
mv "$OUT.part" "$OUT"
echo "$OUT ($SIZE bytes)"
