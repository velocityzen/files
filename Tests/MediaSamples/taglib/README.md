# Samples from TagLib

These files are test files of [TagLib](https://taglib.org), from its `tests/data` folder at commit `f0df16399589b77bad27f705c29a9baff502dbd9`. They are exact copies. Three files had the extension `.id3` and have `.mp3` here: `broken-tenc.mp3`, `unsynch.mp3` and `unsynch24.mp3`.

They are not under the license of this repository. TagLib is distributed under the LGPL version 2.1 and the MPL version 1.1. `COPYING.LGPL` and `COPYING.MPL` are the license files from TagLib. Only the tests use these files. The libraries and the `files` command do not contain them.

Many of these files are unusual or damaged. TagLib got them from bug reports and from fuzzing. The property tests damage them more.

`Tests/MusicTags/TagLibSampleTests.swift` has the values that TagLib reads from the music files. `Tests/VideoTags/VideoSampleTests.swift` has the values that ExifTool reads from the videos.
