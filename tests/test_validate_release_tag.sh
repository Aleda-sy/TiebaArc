#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VALIDATOR="$ROOT/scripts/validate_release_tag.sh"

"$VALIDATOR" 1.1.0 1.1.0

if "$VALIDATOR" v1.1.0 1.1.0 >/dev/null 2>&1; then
  echo "v-prefixed tag unexpectedly passed" >&2
  exit 1
fi

if "$VALIDATOR" 1.1.1 1.1.0 >/dev/null 2>&1; then
  echo "mismatched tag unexpectedly passed" >&2
  exit 1
fi

for invalid in 1.1 1.1.0-beta nightly 1..0; do
  if "$VALIDATOR" "$invalid" "$invalid" >/dev/null 2>&1; then
    echo "invalid tag unexpectedly passed: $invalid" >&2
    exit 1
  fi
done

echo "validate_release_tag: all checks passed"
