# Samples with tags added

These are samples from [exiftool](../exiftool/README.md) that had no tags for the tests to read. ExifTool 13.71 wrote the tags into them, so they have the same license.

This command made each image:

```bash
exiftool -o tagged/image/PNG.png \
  -EXIF:DateTimeOriginal='2026:12:26 01:02:03' -EXIF:CreateDate='2025:01:02 03:04:05' \
  -EXIF:ModifyDate='2024:01:01 00:00:00' -EXIF:Make=Maker -EXIF:Model='Camera 5' \
  -EXIF:LensModel='Lens 24-70mm' exiftool/image/PNG.png
```
