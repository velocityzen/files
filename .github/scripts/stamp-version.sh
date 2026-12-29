#!/usr/bin/env bash
# Writes the tag of a release into files.swift, without a "v" at its start, so that
# `files --version` prints the version of the release. The script fails if the tag is
# not a version.
set -euo pipefail

TAG="${1:?usage: stamp-version.sh <tag>}"
if ! [[ "$TAG" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+[0-9A-Za-z.+-]*$ ]]; then
  echo "::error::$TAG is not a version."
  exit 1
fi

VERSION="${TAG#v}"
FILE=Sources/files/files.swift
sed "s/^\( *version: \)\"dev\",$/\1\"$VERSION\",/" "$FILE" > "$FILE.stamped"
mv "$FILE.stamped" "$FILE"
grep "^ *version: \"$VERSION\",$" "$FILE"
