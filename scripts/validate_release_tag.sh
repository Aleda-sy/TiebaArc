#!/bin/bash
set -euo pipefail

TAG_NAME="${1:?usage: validate_release_tag.sh <tag> <app-version>}"
APP_VERSION="${2:?usage: validate_release_tag.sh <tag> <app-version>}"
case "$TAG_NAME" in
  v*) TAG_VERSION="${TAG_NAME#v}" ;;
  *) echo "Release tag must start with v: $TAG_NAME" >&2; exit 1 ;;
esac

if [[ "$TAG_VERSION" != "$APP_VERSION" ]]; then
  echo "Release tag $TAG_NAME does not match app version $APP_VERSION" >&2
  exit 1
fi
