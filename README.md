# Files

Files is a command-line tool for macOS and Linux. Use it to:

- Compare two folders
- Copy new and changed files to a backup
- Mirror a folder, or sync two folders in both directions
- Sort photos and videos by date, and music by artist and album
- Split an album into tracks with a cue sheet

## Contents

- [Install](#install)
  - [Homebrew](#homebrew)
  - [Nix](#nix)
  - [Download](#download)
  - [Make sure where the archive comes from](#make-sure-where-the-archive-comes-from)
  - [Build Files yourself](#build-files-yourself)
- [Quick start](#quick-start)
- [Compare two folders](#compare-two-folders)
- [Copy new and changed files](#copy-new-and-changed-files)
- [Sync two folders](#sync-two-folders)
  - [Mirror a folder](#mirror-a-folder)
  - [Sync in both directions](#sync-in-both-directions)
- [Leave files out](#leave-files-out)
- [Save your settings](#save-your-settings)
  - [Find mistakes in your settings](#find-mistakes-in-your-settings)
- [Sort photos, music and videos](#sort-photos-music-and-videos)
  - [See the tags of a file](#see-the-tags-of-a-file)
  - [Write a pattern](#write-a-pattern)
  - [Tags](#tags)
  - [Filters](#filters)
  - [Skipped files](#skipped-files)
  - [Change a pattern later](#change-a-pattern-later)
  - [Supported formats](#supported-formats)
- [Split an album into tracks](#split-an-album-into-tracks)
- [Match files with similar names](#match-files-with-similar-names)
- [Speed up network drives](#speed-up-network-drives)
- [Use Files in scripts](#use-files-in-scripts)
  - [Exit codes](#exit-codes)
  - [JSON output](#json-output)
  - [Compare snapshots](#compare-snapshots)
  - [Terminal status](#terminal-status)
- [All options](#all-options)
- [How Files protects your data](#how-files-protects-your-data)
- [Swift libraries](#swift-libraries)
- [Development](#development)
- [License](#license)

## Install

Files needs a Mac with Apple silicon and macOS 27 or later, or Linux on x86_64 or arm64. The command `cut` works only on macOS.

### Homebrew

```bash
brew install velocityzen/tap/files
```

To update Files, run `brew upgrade files`.

### Nix

```bash
nix profile install github:velocityzen/nix#files
```

To run Files once and not install it, use `nix run`. Write the options of Files after `--`:

```bash
nix run github:velocityzen/nix#files -- --help
```

To add Files to a Nix configuration, see [velocityzen/nix](https://github.com/velocityzen/nix#use-the-flake-in-your-configuration).

### Download

The [latest release](https://github.com/velocityzen/Files/releases/latest) has an archive for each system:

| System | Archive |
|--------|---------|
| macOS on Apple silicon | `files-macos-arm64.tar.gz` |
| Linux on x86_64 | `files-linux-x86_64.tar.gz` |
| Linux on arm64 | `files-linux-aarch64.tar.gz` |

#### macOS

Download `files-macos-arm64.tar.gz` and `files-macos-arm64.tar.gz.sha256`. Then run these commands in the folder of the download:

```bash
# Compare the archive with its checksum. The output must be "files-macos-arm64.tar.gz: OK"
shasum -a 256 -c files-macos-arm64.tar.gz.sha256

tar -xzf files-macos-arm64.tar.gz
sudo mkdir -p /usr/local/bin
sudo mv files /usr/local/bin/
```

The program is signed and notarized (Apple examined it for malware). macOS lets it run, also after a download with a browser.

#### Linux

The program contains all libraries that it needs, so it runs on each distribution.

Download the archive for your processor and its `.sha256` file. Then run these commands in the folder of the download. On arm64, write `aarch64` in place of `x86_64`:

```bash
# Compare the archive with its checksum. The output must be "files-linux-x86_64.tar.gz: OK"
sha256sum -c files-linux-x86_64.tar.gz.sha256

tar -xzf files-linux-x86_64.tar.gz
sudo mkdir -p /usr/local/bin
sudo mv files /usr/local/bin/
```

### Make sure where the archive comes from

If you have the [GitHub CLI](https://cli.github.com), you can also make sure that the release workflow of this repository built the archive. Use the name of your archive:

```bash
gh attestation verify files-macos-arm64.tar.gz --repo velocityzen/Files
```

### Build Files yourself

You need Swift 6.4 or later. On macOS, this is Xcode 27.1 or later:

```bash
git clone https://github.com/velocityzen/Files.git
cd Files
swift build -c release
sudo mkdir -p /usr/local/bin
sudo cp .build/release/files /usr/local/bin/
```

## Quick start

```bash
# See what is different
files ~/Photos /Volumes/Backup/Photos

# Preview a copy. This changes nothing
files cp ~/Photos /Volumes/Backup/Photos --dry-run

# Copy the new and changed files
files cp ~/Photos /Volumes/Backup/Photos
```

To see the help, run `files --help`, or `files help cp` for one command.

## Compare two folders

```bash
files left right --verbose
```

```
✗ Directories differ

Only in LEFT: (3):
 + deprecated/config.json
 + old-file.txt
 + temp/data.csv

Only in RIGHT: (2):
 + assets/logo.png
 + new-feature.swift

Modified: (1):
 ^ config.yaml

Unchanged: (2):
 ~ README.md
 ~ main.swift

Summary: 3 left-only, 2 right-only, 1 modified, 2 unchanged
```

Files compares the content of the files, and it includes all subfolders.

- Without `--verbose`, you see only the number of files in each group.
- With `--no-recursive`, Files compares only the top level.
- With `--format summary`, the output is a short list of numbers.

`files left right` is the short form of `files compare left right`.

## Copy new and changed files

Preview the copy first:

```bash
files cp source backup --dry-run
```

```
🔍 DRY RUN - No changes will be made


Would perform 4 operation(s)

Copy (3)
 + docs/guide.md
 + new-file.txt
 + src/main.swift

Update (1)
 ^ config.yaml
```

If the list is right, run the command again without `--dry-run`:

```bash
files cp source backup
```

`cp` never deletes a file. If a file is different in the two folders, the one from the source replaces the other, also if it is older.

## Sync two folders

Without more options, `sync` does the same as `cp`:

```bash
files sync source backup
```

### Mirror a folder

With `--deletions`, Files also deletes each file that is only in the destination. Files that a `.filesignore` leaves out stay. Do a dry run first:

```bash
files sync source backup --deletions --dry-run
```

```
🔍 DRY RUN - No changes will be made


Would perform 5 operation(s)

Copy (3)
 + docs/guide.md
 + new-file.txt
 + src/main.swift

Update (1)
 ^ config.yaml

Delete (1)
 - old-file.txt
```

A mirror also removes the folders that these deletions leave empty. Files does not copy empty folders.

If the source has no files, a mirror stops and deletes nothing, because the folder of a drive that is not connected is often empty. If the source is really empty, add `--allow-empty-source`. You cannot put this option in a `.files`.

### Sync in both directions

```bash
files sync laptop desktop --two-way
```

Each folder gets the new files of the other one. A two-way sync never deletes a file.

If a file is different in the two folders, `--conflict-resolution` decides which one stays:

| Value | Result |
|-------|--------|
| `newest` | The file that changed last. This is the default. If both have the same time, Files skips them |
| `source` | The file from the first folder |
| `destination` | The file from the second folder |
| `skip` | Both files stay as they are, and Files lists them |

```bash
files sync laptop desktop --two-way --conflict-resolution source
```

## Leave files out

List the files to leave out in a file with the name `.filesignore`. It works like a `.gitignore`:

```
# Ignore build artifacts
*.o
*.class
build/

# Ignore dependencies
node_modules/
vendor/

# Ignore version control
.git/
.svn/

# Ignore OS files
.DS_Store
Thumbs.db

# Ignore all log files
*.log

# But keep important.log
!important.log

# Ignore config.json only at the top level
/config.json

# Ignore all .txt files in the build folder at the top level and in its subfolders
build/**/*.txt
```

| Pattern | Meaning |
|---------|---------|
| `*` | Any text without a `/` |
| `?` | One character, but not `/` |
| `**/` | Any number of folders |
| `/` at the start or in the middle | Only at the top level. For each level, write `**/` first, such as `**/docs/notes.txt` |
| `/` at the end | Only folders, with everything in them |
| `!` at the start | Include these files again. This does not work for a file in an ignored folder |
| `\` | Take the next character as it is, such as `\*` or `\#` |
| `#` at the start | A comment |

Files reads the `.filesignore` from these places, in this order. If several lines match a file, the last one decides:

1. Your home folder, for all commands
2. The first folder
3. The second folder

To run a command without these files, use `--no-ignore`.

## Save your settings

If you use the same options each time, put them in a file with the name `.files`. Save it in one of the two folders, usually the destination:

```
# Mirror to a network drive
deletions = true
concurrentReads = 16 # the default is 4
```

- [All options](#all-options) lists the name of each setting.
- An option in the command replaces the setting. For example, `--no-deletions` turns off `deletions = true`.
- If both folders have a `.files`, the settings of the second folder win.
- For on and off, you can write `true` and `false`, `yes` and `no`, or `1` and `0`.
- To run a command without the `.files`, use `--no-config`.

See [.files.example](.files.example) for a file with all settings.

Some settings can delete or replace files. `cp` and `sync` read them only from the destination, so a folder that you copy from cannot change them:

- `deletions`
- `twoWay`
- `conflictResolution`
- `matchPrecision`
- `sizeTolerance`
- `noIgnore`

All commands read `imagePath`, `musicPath` and `videoPath` only from the second folder.

### Find mistakes in your settings

```bash
files check /Volumes/Music
```

```
/Volumes/Music/.files: 2 problems
  line 1: musicPath is not a valid pattern: unknown tag {titel}. Did you mean {title}? (character 11)
    {artist}/{titel}
              ^
  line 2: unknown setting `deletons`. Did you mean `deletions`?
  imagePath gives paths such as 2026/2026-12-26/IMG_0001.JPG
```

`files check` reads only the `.files` and changes nothing. Without a path, it uses the current folder.

The other commands read the settings before they start. A wrong pattern, or a `.files` in the second folder that Files cannot read, stops the command. For other mistakes, you get a warning, and the line has no effect.

## Sort photos, music and videos

Media files hold tags, such as the date of a photo or the artist of a song. A pattern uses the tags to give each file a folder and a name in the destination:

```bash
files cp /Volumes/CARD ~/Photos --image-path '{year}/{year}-{month}-{day}/{file}' --dry-run
```

```
🔍 DRY RUN - No changes will be made


Would perform 2 operation(s)

Copy (2)
 + DCIM/IMG_0001.JPG -> 2026/2026-12-26/IMG_0001.JPG
 + DCIM/IMG_0002.JPG -> 2026/2026-12-26/IMG_0002.JPG
```

Images, music and videos each have their own option: `--image-path`, `--music-path` and `--video-path`. To use the patterns each time, put them in the `.files` of the destination:

```
imagePath = {year}/{year}-{month}-{day}/{file}
musicPath = {album_artist|artist}/{album}/{disc:gt(1)-}{track} {title}
videoPath = {year}/{year}-{month}-{day}/{file}
```

- Patterns work with `cp`, `compare` and one-way `sync`.
- All other files keep their paths.
- Each file keeps its extension.
- To run a command without the patterns in the `.files`, use `--no-patterns`.

### See the tags of a file

```bash
files tags IMG_0001.JPG --pattern '{year}/{year}-{month}-{day}/{file}'
```

```
IMG_0001.JPG
  year: 2026
  month: 12
  day: 26
  hour: 01
  minute: 02
  second: 03
  make: Canon
  camera: Canon EOS R5
  lens: RF24-105mm F4 L IS USM
  file: IMG_0001
  modified_year: 2026
  modified_month: 12
  modified_day: 26
  new path: 2026/2026-12-26/IMG_0001.JPG
```

Use this command to try a pattern. It changes nothing. For music, name all files of the album, because the track and disc numbers depend on the whole album.

### Write a pattern

In the terminal, put the pattern in single quotes.

| Part | Meaning |
|------|---------|
| `{year}` | The value of a tag |
| `{camera\|make}` | The first of these tags that has a value |
| `{camera\|"Unknown"}` | The tag. For a file without this tag, the text in quotes |
| `{title:titlecase}` | The tag, changed by a [filter](#filters) |
| `{disc:gt(1)-}` | The tag and a `-`. If the filter gives no value, the `-` is left out too |
| `/` | A new folder |
| `\{` | The character `{`. The same works for `\}`, `\"`, `\#` and `\\` |

Some examples:

| Pattern | New path |
|---------|----------|
| `{year}/{month}/{file}` | `2026/12/IMG_0001.JPG` |
| `{camera\|"Unknown"}/{file}` | `Canon EOS R5/IMG_0001.JPG` |
| `{artist}/{album}/{track} {title}` | `The Beatles/Help!/07 Ticket to Ride.flac` |
| `{artist:replace("The ", ""):first(1)}/{artist}/{title}` | `B/The Beatles/Ticket to Ride.flac` |
| `{show}/Season {season}/{episode} {title}` | `Planet Earth/Season 01/02 Mountains.mp4` |

### Tags

| Files | Tags |
|-------|------|
| All | `file`, `modified_year`, `modified_month`, `modified_day` |
| Images | `year`, `month`, `day`, `hour`, `minute`, `second`, `make`, `camera`, `lens` |
| Music | `title`, `artist`, `album`, `album_artist`, `track`, `disc`, `year`, `genre`, `composer` |
| Videos | `title`, `show`, `season`, `episode`, `year`, `month`, `day`, `hour`, `minute`, `second`, `make`, `camera` |

- `file` is the name of the file without its extension.
- The `modified` tags give the day of the last change, in UTC.
- Many cameras write the date of a video in UTC, so a video from the evening can get the date of the next day.
- Many raw photos have no `lens` that Files can read. Use `{lens|camera}` for them.

### Filters

A filter comes after the tag and a `:`. You can use several, and they work from left to right.

| Filter | Tags | Result |
|--------|------|--------|
| `gt(1)` | `track`, `disc` | Only for albums with more than 1 |
| `lt(100)` | `track`, `disc` | Only for albums with fewer than 100 |
| `eq(1)` | `track`, `disc` | Only for albums with exactly 1 |
| `pad(3)` | Numbers | At least three digits: `007`. `pad(1)` adds no zeros |
| `titlecase` | Text | `hells bells` becomes `Hells Bells` |
| `lowercase` | Text | `Hells Bells` becomes `hells bells` |
| `uppercase` | Text | `Hells Bells` becomes `HELLS BELLS` |
| `first(1)` | Text | The first character |
| `last(4)` | Text | The last four characters |
| `truncate(40)` | Text | At most 40 characters, cut after a whole word |
| `replace(_, -)` | Text | A `-` for each `_` |

If a text in `replace` has a comma, a parenthesis, or a space at its start or end, put it in quotes: `{title:replace(" (Remastered)", "")}`.

With `{disc:gt(1)-}{track} {title}`, an album with two discs gets `2-03 Title`, and an album with one disc gets `03 Title`.

Without `pad`, a track number has two digits. In an album with 100 tracks or more, it has three.

### Skipped files

Files never guesses a name, and it never replaces a different file at a new path. It skips a file and prints the reason in these cases:

- A tag in the pattern has no value. Add a second choice, such as `{camera|"Unknown"}`.
- The tags are damaged.
- A different file has the same new path. Add more tags to the pattern, such as `{hour}{minute}{second}`.
- Another file with the same content has the same new path.
- A line in a `.filesignore` matches the new path.

If a file has no new path, a mirror deletes nothing in that run, because the old copy of the file can have any name.

### Change a pattern later

If you run the same command again, Files copies only new files. If you change the pattern, the files get new paths, and Files copies them again. A dry run shows the files that the destination already has:

```
 + DCIM/IMG_0001.JPG -> 2026/12/IMG_0001.JPG (the destination has it as 2026/2026-12-26/IMG_0001.JPG)
```

The old copies stay until you delete them or use `--deletions`.

### Supported formats

| Files | Extensions |
|-------|------------|
| Images | `jpg`, `jpeg`, `jpe`, `heic`, `heif`, `hif`, `avif`, `tif`, `tiff`, `png`, `webp`, `jfif` |
| Raw images | `dng`, `cr2`, `cr3`, `nef`, `arw`, `pef`, `orf`, `rw2`, `raf` |
| Music | `flac`, `mp3`, `mp2`, `aac`, `m4a`, `m4b`, `ogg`, `oga`, `opus`, `wav`, `aif`, `aiff`, `aifc`, `ape`, `wv`, `wma` |
| Videos | `mp4`, `m4v`, `mov`, `mkv`, `webm`, `avi`, `3gp`, `3g2` |

Less usual extensions of these formats also work, such as `apng` and `wave`.

## Split an album into tracks

Some albums are one large audio file with a cue sheet, a text file that lists the tracks. Files can split them only on macOS. Preview the tracks first:

```bash
files cut Album.cue --dry-run --verbose
```

```
🔍 DRY RUN - No files will be written

01 - Intro.flac
    Album.flac 00:00:00–00:04:00
02 - Guest - Second Song.flac
    Album.flac 00:04:00–00:08:00
03 - Track 03.flac
    Album.flac 00:08:00–end
```

Then cut the album into a new folder:

```bash
files cut Album.cue --output tracks
```

- The content of the audio file decides its format, not the extension.
- FLAC, WAV and AIFF keep their format and quality.
- APE and WavPack become FLAC. They need [ffmpeg](https://ffmpeg.org) (`brew install ffmpeg`).
- FLAC tracks get their tags from the cue sheet. WAV and AIFF tracks get no tags.
- If a track has a different artist than the album, its name has the artist too.
- The pause before a track stays at the end of the track before it.
- If a track exists already, Files does not replace it. To replace it, use `--overwrite`.
- If the titles look wrong, name the text encoding of the cue sheet, such as `--encoding windows-1251`.

## Match files with similar names

With `--match-precision`, Files also pairs files whose names are almost the same:

```bash
files source backup --match-precision 0.8 --verbose
```

```
Modified: (2):
 ^ document.txt (matched with: documnet.txt)
 ^ report.txt (matched with: reprot.txt)
```

| Value | Names that match |
|-------|------------------|
| `1.0` | Only equal names. This is the default |
| `0.9` | `document.txt` and `documnt.txt` |
| `0.8` | `report.txt` and `reprot.txt` |

Lower values also match names that have little in common.

With `--size-tolerance 0.2`, the sizes of such a pair can differ by up to 20%. The two files then count as the same, and Files does not compare their content.

A sync treats such a pair in this way:

- One-way: the source file is copied under its own name, and the old file stays.
- With `--deletions`: the source file is copied under its own name, and the old file is deleted.
- With `--two-way`: each file keeps its name, and `--conflict-resolution` decides which content stays.

## Speed up network drives

Files reads 4 files at the same time. For a network drive, a higher number can be much faster:

```bash
files sync ~/Photos /Volumes/NAS/Photos --concurrent-reads 16
```

To use it each time, put `concurrentReads = 16` in the `.files` on that drive.

## Use Files in scripts

```bash
#!/bin/bash

files ~/Photos /Volumes/Backup/Photos --format summary

case $? in
    0) echo "The backup is up to date" ;;
    1) files cp ~/Photos /Volumes/Backup/Photos ;;
    *) echo "The comparison failed" ;;
esac
```

### Exit codes

| Command | `0` | `1` | `2` |
|---------|-----|-----|-----|
| `compare`, `compare-snapshot` | No differences | Differences | An error |
| `cp`, `sync` | Everything worked | An operation failed | Wrong settings |
| `cut` | All tracks are cut | A track failed, or the audio file is damaged | A problem with the cue sheet, or no audio file |
| `tags` | All files were read | A file cannot be read | A wrong pattern |
| `check` | No problems | | A problem |

Skipped files do not change the exit code. An exception is a file that cannot be read: `compare` then gives `2`, and `cp` and `sync` give `1`. An option that does not exist gives the exit code `64`.

### JSON output

With `--format json`, the standard output has only JSON. Messages go to the standard error output. The keys and the files are sorted, and the operations have the order in which they run. The same result always gives the same text.

`compare` prints these keys:

| Key | Value |
|-----|-------|
| `onlyInLeft`, `onlyInRight`, `modified`, `common` | The files of each group |
| `matches` | The right file for each left file that has a different name there |
| `newPaths` | The new path that a pattern gives to a file |
| `skipped`, `skipReasons` | The skipped files, and the reason for each |
| `summary` | The number of files in each group, and `identical`. This is `false` if a file cannot be read |

`cp` and `sync` print a list of operations:

```bash
files sync /source /backup --dry-run --format json
```

```json
{
  "failedOperations" : [

  ],
  "operations" : [
    {
      "left" : "\/source\/new-file.txt",
      "path" : "new-file.txt",
      "right" : "\/backup\/new-file.txt",
      "type" : "+"
    }
  ],
  "summary" : {
    "failed" : 0,
    "succeeded" : 1,
    "total" : 1
  }
}
```

| `type` | Meaning |
|--------|---------|
| `+` | Copy |
| `^` | Update |
| `-` | Delete |
| `!` | Skip. `reason` gives the reason |
| `i` | Only in the destination. You see this with `--show-more-right` |

With a pattern, an operation also has a `newPath`. In a dry run, `existingPath` is the name that the file already has in the destination.

`tags` prints a list with a `path` and `tags` for each file, or an `error`. With a pattern, it adds the `newPath` or the `missingTags`.

### Compare snapshots

Save the result of a comparison, and compare it with a later one:

```bash
files left right --format json > before.json
# Change some files
files left right --format json > after.json
files compare-snapshot before.json after.json --verbose
```

`Modified` lists the files that moved to another group, for example from different to the same.

### Terminal status

Some terminals can show the progress of Files and send a notification at the end. They use the [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status). Other terminals show nothing, and redirected output stays clean.

```bash
# Turn the status off
FILES_STATUS=off files sync source backup

# Write the status to a file
FILES_STATUS=status.log files cut Album.cue
```

## All options

### Options for compare, cp and sync

You can put each option with a setting in a `.files`. For the options that are on or off, there is a `--no-` form, such as `--no-dry-run`.

| Option | Setting | Commands | What it does |
|--------|---------|----------|--------------|
| `--dry-run` | `dryRun` | `cp`, `sync` | Lists the changes and makes none |
| `--verbose`, `-v` | `verbose` | All | Lists each file. A dry run does this without the option |
| `--format` | `format` | All | `text` (default), `json` or `summary` |
| `--recursive` | `recursive` | `compare`, `sync` | Includes subfolders. This is on by default |
| `--deletions` | `deletions` | `sync` | Deletes files that are only in the destination. A two-way sync deletes no files |
| `--allow-empty-source` | | `sync` | Lets `--deletions` delete all files if the source has no files |
| `--two-way` | `twoWay` | `sync` | Syncs in both directions |
| `--conflict-resolution` | `conflictResolution` | `sync` | `newest` (default), `source`, `destination` or `skip` |
| `--show-more-right` | `showMoreRight` | `cp`, `sync` | Also lists files that are only in the destination, in folders that have files but no subfolders in the source |
| `--match-precision` | `matchPrecision` | All | From `0.0` to `1.0` (default). See [similar names](#match-files-with-similar-names) |
| `--size-tolerance` | `sizeTolerance` | All | From `0.0` (default) to `1.0`. See [similar names](#match-files-with-similar-names) |
| `--concurrent-reads` | `concurrentReads` | All | How many files to read at the same time. The default is 4 |
| `--image-path` | `imagePath` | All | The [pattern](#write-a-pattern) for images |
| `--music-path` | `musicPath` | All | The pattern for music |
| `--video-path` | `videoPath` | All | The pattern for videos |
| `--no-patterns` | | All | Ignores the patterns in the `.files` |
| `--no-ignore` | `noIgnore` | All | Ignores each `.filesignore` |
| `--no-config` | | All | Ignores each `.files` |

### Options for cut

| Option | What it does |
|--------|--------------|
| `--output`, `-o` | The folder for the tracks. The default is the folder of the cue sheet |
| `--encoding` | The text encoding of the cue sheet, such as `windows-1251` or `shift_jis` |
| `--overwrite` | Replaces tracks that exist |
| `--dry-run` | Lists the tracks and cuts none |
| `--verbose`, `-v` | Shows the audio file and the times of each track |

### Options for tags

| Option | What it does |
|--------|--------------|
| `--pattern` | Also shows the new path that this pattern gives |
| `--format` | `text` (default) or `json` |

### Options for compare-snapshot

| Option | What it does |
|--------|--------------|
| `--verbose`, `-v` | Lists each file |
| `--format` | `text` (default), `json` or `summary` |

## How Files protects your data

- `cp`, `sync` and `compare` skip symbolic links and everything else that is not a file or a folder. They never follow or replace a link.
- If Files cannot open a folder, it skips the folder on both sides. A mirror deletes nothing there.
- If Files cannot read a file to compare it, it does not change the file on either side. It continues with the other files and prints the reason.
- If one of the two folders is inside the other, `cp` and `sync` stop.
- If Files cannot read a `.filesignore`, the command stops. Without it, a mirror can delete files that you want to keep.
- Files never copies a `.files` or a `.filesignore`.
- If a drive treats `photo.jpg` and `Photo.jpg` as one file, Files does too. A mirror takes the name from the source.
- Before Files replaces or deletes an old copy, it waits until the new copy is on the disk. After a power failure, there is always one complete copy.
- A copy keeps the permissions and the modification date. On macOS, it also keeps the Finder tags, all other extended attributes, the access control list, and the hidden and locked flags.
- `cp`, `sync` and `cut` write each new file to a hidden temporary file first, whose name contains `.files-tmp`. After Ctrl-C, they delete this file and stop ffmpeg. If the computer loses power, the file stays. The next command that writes to the same folder deletes it. If a different computer wrote the file, this occurs one day later.

## Swift libraries

You can use the parts of Files in your own Swift package:

| Library | What it does |
|---------|--------------|
| `FilesKit` | Compares and syncs folders, and splits albums |
| `ImageTags` | Reads the tags of images |
| `MusicTags` | Reads the tags of music |
| `VideoTags` | Reads the tags of videos |

```swift
import ImageTags

switch ImageTags.read(from: "IMG_0001.JPG") {
    case .success(let tags):
        print(tags.cameraModel ?? "Unknown camera")
    case .failure(let error):
        print(error.localizedDescription)
}
```

```swift
import FilesKit

switch await directoryDifference(left: "source", right: "backup") {
    case .success(let difference):
        print("\(difference.onlyInLeft.count) new files")
    case .failure(let error):
        print(error.localizedDescription)
}
```

## Development

```bash
swift build
swift test
```

See [Benchmarks](Benchmarks/README.md) for the performance tests.

### Make a release

Write the notes of the release in `release.md` and commit the file. Then tag that commit and push the branch and the tag:

```bash
git tag 1.7.0
```

```bash
git push origin main 1.7.0
```

The [release workflow](.github/workflows/release.yml) tests the commit, builds the programs with the version from the tag, signs and notarizes the program for macOS, and publishes the release. Then it removes `release.md` from `main`, so pull before you write the next notes.

If `release.md` is missing or empty, the tag releases nothing. A tag with a suffix, such as `1.7.0-beta.1`, makes a pre-release. A build without the workflow has the version `dev`.

## License

Files has the [MIT License](LICENSE).

The test files in [Tests/MediaSamples/exiftool](Tests/MediaSamples/exiftool/README.md) come from ExifTool and have its license. The libraries and the `files` command do not contain them.
