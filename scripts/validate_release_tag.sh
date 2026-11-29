#!/bin/bash
set -euo pipefail

TAG_NAME="${1:?usage: validate_release_tag.sh <tag> <app-version>}"
APP_VERSION="${2:?usage: validate_release_tag.sh <tag> <app-version>}"
VERSION_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+$'

if [[ ! "$TAG_NAME" =~ $VERSION_PATTERN ]]; then
  echo "Release tag must be a plain version without a v prefix: $TAG_NAME" >&2
  exit 1
fi

if [[ "$TAG_NAME" != "$APP_VERSION" ]]; then
  echo "Release tag $TAG_NAME does not match app version $APP_VERSION" >&2
  exit 1
fi
