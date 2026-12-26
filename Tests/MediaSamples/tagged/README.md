# Samples with tags added

## Images

These are samples from [exiftool](../exiftool/README.md) that had no tags for the tests to read. ExifTool 13.71 wrote the tags into them, so they have the same license.

This command made each image:

```bash
exiftool -o tagged/image/PNG.png \
  -EXIF:DateTimeOriginal='2026:12:26 01:02:03' -EXIF:CreateDate='2025:01:02 03:04:05' \
  -EXIF:ModifyDate='2024:01:01 00:00:00' -EXIF:Make=Maker -EXIF:Model='Camera 5' \
  -EXIF:LensModel='Lens 24-70mm' exiftool/image/PNG.png
```

## Raw

`Olympus.orf` is `ExifTool.tif` from the images, with the first four bytes of a raw file from Olympus. It is not from a camera.

## Music

ffmpeg 9.1 made these files from silence, so no license applies to them. This command made each one:

```bash
ffmpeg -f lavfi -i anullsrc=r=8000:cl=mono -t 0.05 -fflags +bitexact -flags:a +bitexact \
  -metadata title='Título 日本' -metadata artist='The Artist' -metadata album='An Album' \
  -metadata album_artist='Album Artist' -metadata track=3/12 -metadata disc=2/2 \
  -metadata date=2026-12-26 -metadata genre=Jazz -metadata composer='A Composer' FLAC.flac
```

Some files need more options:

| File | Options |
|------|---------|
| `AIFF.aiff` | `-write_id3v2 1` |
| `ASF.wma` | `-c:a wmav2`, and `anullsrc=r=44100:cl=mono` for the silence |
| `FLAC.ogg` | `-c:a flac` |
| `ID3v23.mp3`, `ID3v24.mp3` | `-id3v2_version 3`, `-id3v2_version 4` |
| `Opus.opus` | `-c:a libopus -ar 48000` |
| `Vorbis.ogg` | `-c:a vorbis -strict -2 -ac 2` |

`ID3v1.mp3` is the sound of `ID3v24.mp3` without its tag. The 128 bytes of an ID3v1 tag were added at its end by hand.

## Video

ffmpeg 9.1 made these files from one black picture, so no license applies to them. This command made each one, with the tags of its row in place of `TAGS`:

```bash
ffmpeg -f lavfi -i color=black:s=16x16:r=5 -t 0.2 -c:v mjpeg -fflags +bitexact \
  -flags:v +bitexact TAGS MP4.mp4
```

| File | Tags |
|------|------|
| `MP4.mp4` | `-metadata title='Título 日本' -metadata show='The Show' -metadata season_number=2 -metadata episode_sort=7 -metadata creation_time=2026-12-26T01:02:03Z` |
| `M4V.m4v` | The same, with `-c:v mpeg4 -movflags +faststart` |
| `Matroska.mkv` | The same |
| `WebM.webm` | The same, with `-c:v libvpx` |
| `AVI.avi` | `-metadata title='Título 日本' -metadata date='2026-12-26 01:02:03'` |
| `Keys.mov` | `-metadata com.apple.quicktime.make=Maker -metadata com.apple.quicktime.model='Camera 5' -metadata com.apple.quicktime.creationdate=2025-06-07T23:58:59+0900 -metadata com.apple.quicktime.title='Título 日本' -metadata creation_time=2025-06-07T14:58:59Z -movflags use_metadata_tags` |
| `UserData.mov` | `-metadata make=Maker -metadata model='Camera 5' -metadata title='Título 日本' -metadata creation_time=2026-12-26T01:02:03Z` |

`Levels.mkv` was made by hand from `Matroska.mkv`. It has its tags after the video, at the levels of the show, the season and the episode, and a title of one track before them.
