#!/bin/bash
# Writes what ExifTool reads from the samples to expected/*.json, which the tests compare with.
# Run it in this folder, with the version of ExifTool that README.md names.
set -euo pipefail
exiftool=${1:-exiftool}

"$exiftool" -q -json -EXIF:DateTimeOriginal -EXIF:CreateDate -EXIF:Make -EXIF:Model \
    -EXIF:LensModel exiftool/image/* tagged/image/* > expected/image.json
