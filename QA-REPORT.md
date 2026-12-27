# Code Audit Report

Date: 2026-12-26. Commit: `22b47a6` on `main`. Scope: the full repository, in all six areas of the audit.

This report replaces the report of 2026-10-31. Git keeps the old text at commit `bbb09ef`.

The text below describes commit `22b47a6`. The section [Status of the Fixes](#status-of-the-fixes) says what changed after it, on the same day.

## Executive Summary

Overall health of `main`: 7.5 of 10. The report of October gave 6 of 10.

Of the 11 critical and high findings of October, 9 are fixed on `main` and 2 are fixed in part. The tests are strong, the code is well documented, and all checks pass. Two problems lower the score. The published release still has the old bugs that lose data. A build of `main` passed the same three tests. The command `files cut` can lose audio and still report success.

| Severity | Count |
|---|---|
| Critical | 1 |
| High | 3 |
| Medium | 13 |
| Low | 13 |

Top 3 priorities:

1. Publish a new release (F1). The download that the README names can delete files, also with `--dry-run`.
2. Make `files cut` complete, or make it fail (F2, F3). At this time it prints "0 failed" when audio is missing.
3. Keep the old backup until the new copy is complete (F4). A mirror can delete the only copy in the destination before a copy that fails.

## Status of the Fixes

Of the 30 findings, 28 are fixed on `main`. Two need a decision or an action of the owner:

- F1: the release is not published. The notes are in `release.md`, and the script `release` makes the release. The notes of release 1.6.1 also need a warning.
- F30: the program is not signed. The workflow signs it as soon as the repository has the five secrets that `release.yml` lists. The README now explains how to compare the checksum and how to start the program.

Each fix has its own ticket and commit. The last column of the next table names the commit.

These checks ran on macOS after the last change of the code:

- All 556 tests pass, with a line coverage of 97.9%. The 470 tests of `FilesKit` and the command also pass on a volume that sees the letter case.
- The 143 tests of the property suites pass at the size of the nightly run.
- A release build passes the audit cases of F1 to F8, F11 to F13, F18 to F20, and F24. The tests cover the other findings about the program.
- The builds, `swift format lint` and `zizmor` give no warning.
- The benchmarks for folders and cue sheets show two slower functions. An ignore rule needs 0.25 μs more for each path, because it now follows the rules of Git. The plan for a cue sheet with 99 tracks needs 0.07 ms more.

The first run on GitHub found that the program did not build on Linux, because of the signal code of F5. This is corrected. All 523 tests that exist for Linux now pass in a container with Swift 6.4.3. `files cut` and its tests need macOS.

The benchmark job on GitHub compares only two commits, and it fails if a function needs 5% more allocations or memory references. It failed for these fixes, because the ignore rules, the cue sheet plan and some tag formats need more. The next push has a new base.

The new release workflow is not tested, because it runs only for a tag.

These points are different from the recommendations, or stay as they are:

- F6: a folder that cannot be opened still does not change the exit code. A file that cannot be read gives 1 for `cp` and `sync`, and 2 for `compare`.
- F9: the parser keeps the good tags only in the three cases of the finding. For other damage, the file still counts as damaged.
- F12: a PNG with chunks of 4 KB works up to about 1 GB. Above this size, the error stays, because the limit protects against files that are made to waste time.
- F22: a copy now waits for the disk. This adds 0.7 ms to the update of a file of 4 KB on the internal SSD, and 13 ms on a disk image.
- F27: a tag with an unsynchronized cover of 3 MB now needs 17 percent more instructions, because the parser reads it in parts. RF64 files, old Monkey's Audio files, and MP3 files with only APE tags are still not supported.
- F28: the two parsers for Vorbis comments stay, because they have different rules. The code says why.

### All findings

"Seen" means that the problem occurred in a test run. "Read" means that it comes only from the code. The effort is the time that Claude needs for the change, its tests and the test runs. It does not include your review. S is about 10 minutes, M is about 30 minutes, and L is one hour or more.

| ID | Severity | Finding | Proof | Effort | Status |
|---|---|---|---|---|---|
| F1 | Critical | Release 1.6.1 still has the known bugs that lose data | Seen | S | Open. The release is ready (`1fb1bf0`) |
| F2 | High | `cut` drops the end of tracks from mono WAV files | Seen | S | Fixed in `e3bfd37` |
| F3 | High | `cut` reports success for a damaged or incomplete album | Seen | M | Fixed in `67c1a41` |
| F4 | High | A mirror deletes the old copy before the new copy exists | Seen | M | Fixed in `4779124` |
| F5 | Medium | Ctrl-C leaves hidden files and a running ffmpeg | Seen | M | Fixed in `c4eb179` |
| F6 | Medium | One unreadable file stops the whole command | Seen | M | Fixed in `90de99e` |
| F7 | Medium | Large copies to another volume lose Finder tags | Seen | S | Fixed in `83269b2` |
| F8 | Medium | A mirror of an empty source deletes everything | Seen | S | Fixed in `2b90377` |
| F9 | Medium | One damaged part hides all good tags of a file | Seen | M | Fixed in `88917e9` |
| F10 | Medium | A tag of one Matroska track becomes the title of the file | Seen | S | Fixed in `20cc85b` |
| F11 | Medium | A 54 KB video file uses 819 MB of memory | Seen | M | Fixed in `7704b96` |
| F12 | Medium | A large valid PNG gives an error | Seen | S | Fixed in `49bc702` |
| F13 | Medium | `cut` lowers 32-bit audio to 24 bits without a message | Seen | S | Fixed in `b3e1e46` |
| F14 | Medium | `cutTracks` does not stop when its reader stops | Seen | S | Fixed in `274b315` |
| F15 | Medium | A release runs no tests | Read | S | Fixed in `7ba147a` |
| F16 | Medium | Two files hold too much, and three commands repeat code | Read | L | Fixed in `a885995` |
| F17 | Medium | Tests miss the cases behind F2, F3, F4 and F7 | Read | M | Fixed. Each fix has its test |
| F18 | Low | `--conflict-resolution skip` does not list the conflicts | Seen | S | Fixed in `307a0b5` |
| F19 | Low | File names can send control codes to the terminal | Seen | S | Fixed in `3b9eff8` |
| F20 | Low | JSON output has debug text and a random order | Seen | S | Fixed in `0b32b45` |
| F21 | Low | Settings and rules differ from their documentation | Seen | S | Fixed in `2b2e0cb` |
| F22 | Low | A copy does not wait until the disk has the data | Read | S | Fixed in `ea66f6a` |
| F23 | Low | `cut` ends a title at a quote inside it | Seen | S | Fixed in `477d9cd` |
| F24 | Low | Some letters and emoji become `_` in file names | Seen | S | Fixed in `7f834dd` |
| F25 | Low | `cut --overwrite` can replace a folder or a new track | Seen | S | Fixed in `4ce1b6e` |
| F26 | Low | Smaller cue sheet problems | Seen | S | Fixed in `171a444` |
| F27 | Low | Smaller tag parser problems | Seen | M | Fixed in `e44d778` |
| F28 | Low | Unused and doubled code | Read | S | Fixed in `03e922c` |
| F29 | Low | The repository has no license file | Seen | S | Fixed in `cfee93d` |
| F30 | Low | The release program is not signed or notarized | Read | M | Partly fixed in `51910d4` |

## Findings by Category

### Architecture and Design

The structure is clear. `FilesKit` has the logic, `files` has the commands, and three separate libraries read tags. Errors are typed, and all modules use Swift 6 language mode. The sources have no `try!`, `as!`, `fatalError` or `@unchecked`.

#### Medium Priority

- F16. Two files hold too much, and three commands repeat code.
  - Where: `Sources/FilesKit/DirectoryDifference.swift` has 1,977 lines, and had 981 in October. It has the model, the JSON form, the scan, four comparisons and the search for similar names. `Sources/FilesKit/DirectorySync.swift` has 997 lines.
  - Where: `SyncCommand.swift:111-223` and `CopyCommand.swift:85-185` are almost the same. The `run` functions differ in 22 lines. `CompareCommand.swift` repeats the same options and the same `validate`.
  - Impact: a change to one option needs three edits. In October, the same bug was in all three commands for this reason.
  - Recommendation: move the shared options to one `ParsableArguments` type with one function that resolves them. Split the comparison file into scan, comparison, similar names and snapshot.

### Code Quality

#### High Priority

- F2. `cut` drops the end of tracks from mono WAV files.
  - Where: `Sources/FilesKit/Cue/CueCutter.swift:207-221`.
  - Cause: a read from `AVAudioFile` can return fewer frames than the request, also in the middle of a file. The code never compares the two numbers, and it plans the number of reads in advance.
  - Test: a mono 16-bit WAV of 4 minutes, cut into 3 tracks. The tracks lost 0.5, 46 and 92 milliseconds at the end. The command printed "3 cut, 0 failed" and gave the exit code 0. The same album in stereo was correct.
  - Impact: there are gaps between tracks. The audio is lost if the user then deletes the album. The README promises that WAV files keep their quality.
  - Recommendation: read in a loop until the range is complete, and fail if a read returns no frames. Report the number of frames that were written, not the planned number (line 133).

- F3. `cut` reports success for a damaged or incomplete album.
  - Where: `CueCutter.swift:213-221` and `Sources/FilesKit/Cue/FFmpeg.swift:49-72`.
  - Test: a stereo WAV that ends at 90 percent of its length. The last track lost 24 seconds. The result was "3 cut, 0 failed" with the exit code 0.
  - Test: 16 damaged bytes in the middle of a FLAC file and of a WavPack file. In both, 4,096 frames were missing and the later audio moved forward. The result was again "0 failed".
  - Cause: ffmpeg gives the exit code 0 after decoding errors, and the code ignores its messages in this case.
  - Recommendation: the loop from F2 finds the damaged FLAC file. For ffmpeg, add `-xerror`, and treat each message as a failure. For WAV, compare the length in the header with the size of the file.

- F4. A mirror deletes the old copy before the new copy exists.
  - Where: `Sources/FilesKit/DirectorySync.swift:529-556` and `:578-581`.
  - Condition: `--deletions`, and the name of a file differs only in letter case, or is similar with `--match-precision`.
  - Test: the source has `Photo.jpg`, which cannot be read. The destination has `photo.jpg` with an older version. After `files sync source backup --deletions`, the destination is empty. The copy failed after the deletion.
  - Impact: the backup is lost at the moment when the source has a problem. The same occurs if the user stops the command, or if the drive disconnects, between the two steps.
  - Recommendation: for such a pair, write the new file to its temporary path first. Then delete the old file and move the new file into place.

#### Medium Priority

- F6. One unreadable file stops the whole command.
  - Where: `DirectoryDifference.swift:927-966` and `:1566-1574`. The first error ends the comparison of all files.
  - Test: the source has `new.txt` and `locked.txt`. The file `locked.txt` has no read permission and has the same size on both sides. `files cp` copied nothing, and `files compare` gave only an error.
  - Impact: one bad sector or one wrong permission stops the backup of all other files. A folder that cannot be opened is only skipped, so the two cases are not consistent.
  - Recommendation: put such a file in `skipped` with a reason, as for a closed folder. Keep the exit code 1 for `cp` and `sync`.

- F8. A mirror of an empty source deletes everything.
  - Where: `DirectorySync.swift:547-556`.
  - Test: `files sync empty full --deletions` deleted all files in `full` without a question or a warning.
  - Impact: the folder of a drive that is not connected can exist and be empty. A scheduled mirror then deletes the backup.
  - Recommendation: stop if the source has no files and the destination has some. Add an option such as `--allow-empty-source` for the rare case in which this is correct.

- F9. One damaged part hides all good tags of a file.
  - Where: `Sources/VideoTags/Matroska.swift:72` and `:138`, `Sources/MusicTags/ID3v2.swift:34`, `ID3v2Frame.swift:36`, `MusicFormats.swift:71-86`, `Sources/BytesReader/Movie.swift:69` and `:125`, `Sources/ImageTags/EXIF.swift:34-41`.
  - Test: eight crafted files gave "its tags are damaged". This audit compared three of them with ExifTool, which reads the good values. One example is a JPEG with a wrong offset for the lens only. Its date and camera are lost.
  - Impact: patterns skip these files, and a mirror then deletes nothing in that run.
  - Decision for you: the README says that Files skips damaged tags, so a part of this is a policy. Three cases are clear bugs. They are a cut MKV, an old position in an MKV seek list, and a damaged ID3v2 tag before a valid ID3v1 tag. The comment at `Matroska.swift:133-134` promises a different result.

- F10. A tag of one Matroska track becomes the title of the file.
  - Where: `Sources/VideoTags/MatroskaTags.swift:98-102` and `Sources/BytesReader/Data+Values.swift:75-79`.
  - Cause: the identifier of a track has 64 bits. If its first bit is set, it does not fit in `Int` and becomes `nil`. The tag then looks like a tag of the whole file.
  - Test: a file with a track tag "Director commentary track" got this title. The same file with a small identifier got no title, which is correct. Half of all random identifiers have this bit.
  - Impact: `--video-path '{title}'` gives the file a wrong name.
  - Recommendation: do not convert the identifier. A target is present if one of its bytes is not zero.

- F12. A large valid PNG gives an error.
  - Where: `Sources/ImageTags/ImageFormats.swift:26` and `Sources/BytesReader/ByteReader.swift:18-20`.
  - Test: ffmpeg wrote a PNG of 8,000 by 8,000 pixels (193 MB). `files tags` printed "finding its tags takes too much reading". The correct result is a file without tags.
  - Cause: each chunk costs at least 512 bytes of the limit. A PNG from ffmpeg reaches the limit at about 134 MB.
  - Recommendation: charge less for a chunk header that the parser only steps over.

- F13. `cut` lowers 32-bit audio to 24 bits without a message.
  - Where: `FFmpeg.swift:68-72` and `Sources/FilesKit/Cue/OpenSource.swift:75-80`.
  - Test: a WavPack file with 32 bits became FLAC with 24 bits, and the command reported success. A WAV file with 64-bit numbers becomes 32-bit.
  - Impact: the documentation of `cutTracks` promises that the samples do not change.
  - Recommendation: refuse such files, as the code already does for FLAC with 32 bits.

- F14. `cutTracks` does not stop when its reader stops.
  - Where: `CueCutter.swift:59-69`. The documentation at lines 42-43 promises that it stops.
  - Test: the reader stopped after 1 track, and the library then wrote 10 more tracks.
  - Recommendation: use `continuation.onTermination`, as `DirectorySync.swift:746-756` does.

#### Low Priority

- F18. `--conflict-resolution skip` does not list the conflicts. The output is "No operations needed", also in JSON (`DirectorySync.swift:712-713`). For two files with equal dates, the command lists the conflict. Return an operation of the type `skip` with a reason.
- F20. JSON output has debug text and a random order.
  - A failed operation has the text `nestedDirectories("a", "b")` in `error`, not the message for the user (`OutputFormatter.swift:219`).
  - The operations and the list of failures have a different order in each run, because they come from a dictionary (`SyncCommand.swift:194-210`, `CopyCommand.swift:156-172`).
  - If the JSON cannot be made, `printJSON` prints nothing and reports no error (`OutputFormatter.swift:409-416`).
  - The JSON form of a comparison is defined twice (`OutputFormatter.swift:365-390`, `DirectoryDifference.swift:129-149`).
- F21. Settings and rules differ from their documentation.
  - The README says that `.filesignore` works like `.gitignore`. A rule with a slash in the middle, such as `docs/n.txt`, matches at each level in Files. In Git, it matches only at the top level. Files therefore leaves `x/docs/n.txt` out of a copy.
  - The source folder can set `sizeTolerance` (`Config.swift:179-202`). With similar names, a changed file then counts as the same and is not copied.
  - `.files.example:5-8` does not name `matchPrecision` in the list of settings that only the destination can set.
  - `--two-way` with `--deletions` ignores the second option without a message.
- F23. `cut` ends a title at a quote inside it (`Sources/FilesKit/Cue/CueCommand.swift:107-113`). `TITLE "The "Best" Song"` gives the file name `01 - The`. Use the last quote on the line.
- F24. Some letters and emoji become `_` in file names (`Sources/FilesKit/FileName.swift:39-55`). An emoji of a family becomes `_`, and some Persian words lose a letter. Keep the invisible joiners U+200C and U+200D between visible characters.
- F25. `cut --overwrite` can replace a folder or a new track.
  - A folder with the name of a track is replaced together with its files (`CueCutter.swift:141-147`, `FileSystem.swift:690-704`). Replace only regular files.
  - Two titles that only APFS sees as equal, such as `Straße` and `STRASSE`, can write to one file. This needs the same track number twice (`TrackFileName.swift:63-82`).
- F26. Smaller cue sheet problems.
  - `PERFORMER ""` in a track removes the artist. The artist of the album is the better value (`CueSheet+Plan.swift:110`).
  - There is no size limit for a cue sheet. With a WAV of 10 MB in place of the cue sheet, the command ran for 6 seconds before the error.
  - An audio file that cannot be read gives the exit code 1, but the README says 2.
- F27. Smaller tag parser problems.
  - A crafted HEIC file with an apparent size of 128 TiB stops the program (`ByteSection+Joined.swift:29`). This is the only crash that the audit found in the parsers.
  - ID3v2.3 tags with the short frame names of old programs lose the later tags (`ID3v2Frame.swift:34`).
  - An unsynchronized ID3v2 tag larger than 16 MB gives an error (`ID3v2.swift:67`).
  - A WAV file with a data length of 0 and silence after it gives an error (`Chunks.swift:141-144`).
  - RF64 files, old Monkey's Audio files, and MP3 files with only APE tags are not supported.

### Security

There are no secrets in the repository. In the tests, titles, tags and patterns never wrote outside the destination. The program gives ffmpeg a list of arguments, so a file name cannot add a command. The source folder cannot turn on deletions. `zizmor` reports no problem in the workflows, and each external action has a fixed commit.

#### Medium Priority

- F11. A 54 KB video file uses 819 MB of memory.
  - Where: `Sources/VideoTags/Matroska.swift:71-73` and `Sources/VideoTags/EBMLElement+Children.swift:10-12`.
  - Cause: a seek list can name the same element many times, and each entry is read again. Each part in memory also starts with a new limit.
  - Test: a file with 330 such entries used 819 MB and 2 seconds. A file with 1 entry used 9 MB.
  - Impact: a few files from an unknown source can use all memory of the computer.
  - Recommendation: read each position only once. Then count the parts in memory against the limit of the file.

#### Low Priority

- F19. File names can send control codes to the terminal. In the test, the output contained the escape codes of a name without a change. Such codes can change the title of the terminal or clear it. The function `printable` exists, but these places do not use it: `OutputFormatter.swift:110`, `:166`, `:194-197` and `:329-357`, `CutCommand.swift:77`, `TagsReport.swift:76`, and `Progress.swift:77-79`.
- F30. The release program is not signed or notarized (`.github/workflows/release.yml`). macOS can block a program that a browser downloaded, and the README does not explain this. The new workflow adds a checksum and a proof of origin, which is an improvement.

### Performance and Resources

The speed is good. The release build compared two folders with 50,000 files each in 1.2 seconds with 53 MB of memory. It compared 5,000 names with 5,000 other names in 0.1 seconds.

#### Medium Priority

- F5. Ctrl-C leaves hidden files and a running ffmpeg.
  - Where: `Sources/FilesKit/FileSystem+Bracket.swift:10-52`, `Sources/FilesKit/Ignore.swift:253-255` and `FFmpeg.swift:46-59`. The program has no code for signals.
  - Test: three stops during the copy of a 250 MB file left three hidden files with 262 MB in total. `compare` did not show them, and a mirror did not delete them, because all commands ignore these names.
  - Test: after Ctrl-C during `cut`, the ffmpeg process continued, and its temporary folder stayed.
  - Impact: a backup drive fills up, and no command shows the reason. The README does not mention these files.
  - Recommendation: delete the current temporary file and stop ffmpeg on `SIGINT` and `SIGTERM`. Also delete old files with this name in the destination at the start of `cp` and `sync`, or list them.

- F7. Large copies to another volume lose Finder tags.
  - Where: `DirectorySync.swift:940-944`. The code sets only the permissions and the date.
  - Test: two files with the same attributes, copied to a second volume. The file of 12 KB kept its Finder tags and other extended attributes, and stayed hidden. The file of 12 MB lost all of them.
  - Condition: the file has 10 MiB or more, and the volume cannot clone it. This is the usual case for a backup drive.
  - Recommendation: after the copy, call `copyfile` with `COPYFILE_METADATA`.

#### Low Priority

- F22. A copy does not wait until the disk has the data. There is no `fsync` before the new file replaces the old one (`DirectorySync.swift:895-903`). After a power failure, the new file can be incomplete although the old one is gone. Call `F_FULLFSYNC` or `F_BARRIERFSYNC` before the move, and measure the cost for many small files.

### Testing

All 496 tests in 93 suites pass in 62 seconds, build included. The line coverage is 97.4 percent. Property tests read damaged files, and a nightly run gives them ten times more inputs. The last eight nightly runs passed. No test is turned off.

| Module | Line coverage |
|---|---|
| BytesReader | 98.6% |
| FilesKit | 97.0% |
| ImageTags | 97.8% |
| MusicTags | 99.8% |
| VideoTags | 99.8% |
| files | 95.7% (0% in October) |

#### Medium Priority

- F17. Tests miss the cases behind the main findings. The coverage is high, but these inputs never occur:
  - Mono audio. All files in `CueCutterTests.swift` have two channels (F2).
  - Damaged or incomplete audio, and an ffmpeg that fails (F3).
  - A mirror in which the copy of a renamed file fails (F4).
  - Extended attributes without a clone. `CopySafetyTests.swift:94-97` tests large files only with clones, and the test above it tests only the permissions and the date (F7).
  - An unreadable file with the same size on both sides (F6).
  - An empty source with `--deletions` (F8).
  - A signal during a copy or a cut (F5), and the end of a `cutTracks` reader (F14).
  - Matroska identifiers with 8 bytes (F10), and a limit for memory (F11).

### Maintainability

The README is complete, each public symbol has documentation, and the dependencies are up to date. The format check of `swift format` gives no warning. The build gives no warning.

#### Critical

- F1. Release 1.6.1 still has the known bugs that lose data.
  - Where: the tag `1.6.1` is commit `1947d51`, the same commit as `1.6.0`. The report of October audited this commit. `main` has 63 commits after it.
  - Test: a build of this tag did a real sync with `--dry-run`, because the source had `dryRun = false`. It deleted a file in the destination, because the source had `deletions = true`. It also deleted the old file when an update failed.
  - Impact: `README.md:49` sends each new user to this download. The README also describes `cut`, `tags`, `check` and patterns, which this release does not have.
  - Recommendation: fix F2, F3 and F4, publish a new version, and add a warning to the notes of release 1.6.1.

#### Medium Priority

- F15. A release runs no tests.
  - Where: `.github/workflows/release.yml` builds and publishes each tag, from any commit. The script `release` does not stop after an error, because it has no `set -e`. It also does not look for a clean folder or passed tests.
  - Impact: the script can push a tag after a failed commit. The tag `1.6.1` has a program that reports the version `1.6.0`.
  - Recommendation: run the tests in the release workflow before the build. Compare the tag with the version in `Sources/files/files.swift`, and stop if they differ.

#### Low Priority

- F28. Unused and doubled code. Nothing uses `SyncProgress` and `ProgressHandler`, but they are public (`Sources/FilesKit/SyncProgress.swift`, 0% coverage). `FilesKit` and `MusicTags` each have a parser for Vorbis comments.
- F29. The repository has no license file. The README says MIT, but GitHub shows no license. Add the text as `LICENSE`.

## Status of the October Report

| October | Status now |
|---|---|
| C1, C2 (settings override options, source can delete) | Fixed on `main`, not in a release (F1) |
| H1 (update deletes before the copy) | Fixed (F4) |
| H2, H3, H5, H6, A1, T1, T2 | Fixed |
| H4 (large copies lose attributes) | Fixed (F7) |
| Q1 to Q5, P1 to P5, P7, S1 | Fixed |
| A2, M3 (repeated options, large files) | Fixed (F16) |
| A3 (three comparisons) | Partly fixed. They share more functions now |
| A4 (two-way sync has no memory of the last run) | Open. The README says that a two-way sync never deletes |
| Q6, Q7, Q9, P8 | Fixed (F28, F20, F21, F20) |
| P6 (path falls back to the file name) | Almost fixed. The last fallback stays in `Scan.swift`, at the end of `ScanRoot.relativePath(of:)` |
| M1, M2, S2 (release process) | Fixed, except the signature (F30) |

## Prioritized Action Plan

This was the plan at the time of the audit. Only F1, the signature of F30, and the state file for a two-way sync are open.

### 1. Quick wins (S)

1. F2: read the audio in a loop.
2. F7: copy all attributes of large files.
3. F8: stop a mirror with an empty source.
4. F10, F12, F13, F14: four small corrections in the parsers and in `cut`.
5. F15 and F29: tests before a release, and the license file.
6. F18 to F26, without F22: small corrections of output, settings and names.

### 2. Medium-term improvements (M)

1. F3: find damaged and incomplete audio.
2. F4: keep the old backup until the new copy is complete.
3. F1: publish the new release after F2, F3 and F4.
4. F5 and F6: signals, old temporary files, and unreadable files.
5. F11 and F9: memory limit and damaged tags.
6. F17: add each missing test together with its correction.
7. F22, F27 and F30.

### 3. Long-term initiatives (L)

1. F16: one type for the shared options, and smaller files.
2. A4 of October: a file with the state of the last two-way sync, so that deletions and real conflicts are known.

## Metrics

- Files analyzed: 347 tracked files, with 126 Swift source files in 6 modules
- Lines of code: 16,078 in the sources (10,805 without comments and empty lines), and 19,655 in the tests
- Test coverage: 97.4% of the lines (11,605 of 11,913)
- Complexity hotspots: 12 functions above a complexity of 10. The highest are `FileSystemError.classify` and `directorySync`, each with 16
- Warnings: 0 from the build, 0 from `swift format lint`, 0 from `zizmor`
- Dependencies: 5 direct packages, all at their latest release

## How This Audit Was Done

- One agent read the tag libraries and one read the cue and pattern code. The main session read the comparison, copy, settings and command code.
- The main session repeated the tests for all critical, high and medium findings with the proof "Seen", but not the test for F14. For F14, it read the code.
- For the low findings, some tests ran only in the agents: parts of F19, F25, F26 and F27. The same is true for the WAV file with 64-bit numbers in F13.
- The commands ran on macOS 27.3.1 with Swift 6.4.4 and ffmpeg 9.1, only in temporary folders.
- Not tested: Linux (only the results of the CI), network drives, volumes that see letter case, Monkey's Audio files, and the published download itself. The test of F1 used a build from the source of the tag.

## Appendix: How to Repeat the Main Tests

The comments give the result of the audited version. With the fixes, none of these problems occurs.

F1, with a build of the tag `1.6.1`:

```bash
mkdir -p l r; echo x > l/a.txt; echo precious > r/precious.txt; echo 'deletions = true' > l/.files
files sync l r; ls r    # precious.txt is gone
```

F2, with `mono.wav` as a 16-bit mono WAV of 4 minutes and a cue sheet with three tracks:

```bash
files cut mono.cue --output out    # "3 cut, 0 failed", but each track is too short
```

F4, on a volume that ignores letter case:

```bash
mkdir -p l r; echo 'new version' > l/Photo.jpg; echo old > r/photo.jpg; chmod 000 l/Photo.jpg
files sync l r --deletions; ls r    # the folder is empty
```

F6:

```bash
mkdir -p l r; echo aaaa > l/locked.txt; echo bbbb > r/locked.txt; echo new > l/new.txt; chmod 000 l/locked.txt
files cp l r; ls r    # new.txt is missing
```

F7, with a second volume at `/Volumes/Test`:

```bash
mkdir l; dd if=/dev/urandom of=l/big.bin bs=1m count=12; xattr -w user.note hello l/big.bin
files cp l /Volumes/Test; xattr /Volumes/Test/big.bin    # user.note is missing
```

F8:

```bash
mkdir -p empty full; echo 1 > full/a
files sync empty full --deletions; ls full    # the folder is empty
```
