#!/bin/bash
# Writes what ExifTool reads from the samples to expected/*.json, which the tests compare with.
# Run it in this folder, with the version of ExifTool that README.md names.
set -euo pipefail
exiftool=${1:-exiftool}

"$exiftool" -q -json -EXIF:DateTimeOriginal -EXIF:CreateDate -EXIF:Make -EXIF:Model \
    -EXIF:LensModel exiftool/image/* tagged/image/* > expected/image.json

"$exiftool" -q -json -EXIF:DateTimeOriginal -EXIF:CreateDate -EXIF:Make -EXIF:Model \
    -EXIF:LensModel exiftool/raw/* tagged/raw/* > expected/raw.json

# ExifTool takes the text of WAV as Latin-1 if it is not told that it is UTF-8
"$exiftool" -q -json -charset riff=utf8 -Title -Artist -Album -Product -AlbumArtist -Band \
    -Author -AlbumTitle -Track -TrackNumber -Disc -DiscNumber -DiskNumber -PartOfSet -Year -RecordingTime -DateCreated \
    -ContentCreateDate -Date -Genre -Composer exiftool/music/* tagged/music/* \
    > expected/music.json

"$exiftool" -q -json -charset riff=utf8 -Title -TVShow -TVSeason -TVEpisode -Matroska:Show \
    -SeasonNumber -EpisodeSort -Keys:Make -Keys:Model -UserData:Make -UserData:Model \
    -Keys:CreationDate -QuickTime:CreateDate -Info:DateTimeOriginal -RIFF:DateTimeOriginal \
    -DateCreated exiftool/video/* tagged/video/* > expected/video.json
