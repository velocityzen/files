# Files

A fast and efficient command-line tool for comparing and synchronizing directories, and for splitting album images into tracks with cue sheets.

## Features

### Directory Comparison
- **Recursive directory comparison** - Scan subdirectories automatically
- **Multiple output formats** - Text, JSON, or summary output
- **Fast concurrent processing** - Uses Swift's modern concurrency for optimal performance
- **Smart file comparison** - Quickly identifies identical, modified, and unique files
- **Fuzzy filename matching** - Match files with similar names using configurable precision threshold
- **Fuzzy size tolerance** - Treat fuzzy-matched files with similar sizes as renamed rather than modified
- **Clear exit codes** - Easy integration with scripts and CI/CD pipelines
- **Pattern-based file filtering** - Use .filesignore to exclude files from operations
- **Configuration files** - Use .files to set default options per directory. `files check` finds mistakes in them. See [Check Command](#check-command)

### Directory Synchronization
- **One-way sync** - Mirror source directory to destination
- **Two-way sync** - Bidirectional synchronization with conflict resolution
- **Conflict resolution strategies** - Keep newest, source, destination, or skip
- **Dry-run mode** - Preview changes before applying them
- **Safe operations** - Creates intermediate directories and validates paths. Sync refuses two directories when one is inside the other, and a copy never replaces a file or folder that it did not compare
- **Names the volume treats as one** - On a case-insensitive volume, `photo.jpg` and `Photo.jpg` are one file. Sync updates it under its existing name. A mirror (`--deletions`) gives it the source's name: it deletes the file and copies it again
- **Unicode forms** - A name such as `café` can be written with `é` as one character or as `e` and an accent. Sync and compare take the two forms as one name. They read and write each side's file by that side's own spelling, so a volume that keeps the forms apart, as Linux volumes usually do, gets no second file when each path uses one form throughout. A mirror keeps the destination's spelling
- **Links and pipes left alone** - Symbolic links, named pipes and other items that are not files or folders are skipped on both sides, with everything at their paths on the other side, also under another spelling that the volume takes as the same name. Sync and compare list each one as skipped. A copy never follows or replaces a link, also a link to nothing
- **Closed folders are not empty folders** - If a folder cannot be listed, for example because you have no right to read it, sync and compare list it as skipped. A mirror deletes nothing at its path in the destination. If the source or the destination itself cannot be listed, the command stops with an error

### Folders from Tags
- **Photos and videos by date** - A pattern such as `{year}/{month}/{file}` puts each file in a folder by the date that the camera wrote in it
- **Music by artist and album** - A pattern such as `{artist}/{album}/{track} {title}` does the same with the tags of a music file. See [Naming Files by Their Tags](#naming-files-by-their-tags)

### Cue Sheet Splitting
- **Lossless, bit-exact cuts** - Tracks keep the source format and bit depth
- **FLAC, WAV, AIFF** natively through Core Audio; **APE and WavPack** through ffmpeg
- **Tags from the cue sheet** - FLAC tracks get title, artist, album, track and disc numbers
- **Legacy encodings** - On macOS, detects Windows-1251, Windows-1252, Shift JIS, Central European, Greek, Chinese, Korean and other code pages. A title of a letter or two can fit several code pages. For such a title, give `--encoding`

### Terminal Status
- **Program Status Protocol (OSC 7501)** - Terminals that support it can show progress on the tab and notify when a long sync, copy or cut finishes

## Installation

Files requires macOS 27 or later.

### Download Pre-built Binary

The latest macOS build can be downloaded from the [GitHub Releases](https://github.com/velocityzen/Files/releases) page.

### Build from Source

See the [Building](#building) section below for instructions on building from source.

## File Filtering with .filesignore

Files supports `.filesignore` files to exclude certain files and directories from comparison and sync operations. This works similarly to `.gitignore`.

### .filesignore File Locations

The tool automatically looks for `.filesignore` files in three locations (in order):

1. **User home directory**: `~/.filesignore` - Global patterns for all operations
2. **Source/left directory**: `<source-dir>/.filesignore`
3. **Destination/right directory**: `<dest-dir>/.filesignore`

Patterns from all found files are merged together.

### Pattern Syntax

- `*` - Matches any characters except `/`
- `?` - Matches a single character except `/`
- `**` - Matches zero or more directories
- `/` at start - Pattern is relative to directory root
- `/` at end - Pattern matches directories only (e.g. `node_modules/` ignores everything inside any `node_modules` folder)
- `!` - Negates a pattern (includes files that were previously excluded). As in `.gitignore`, it can't re-include a file inside an ignored directory
- `\` - Matches the next character literally, for example `\*`, `\?`, `\#` or `\!`
- `#` - Comment line
- Empty lines are ignored
- Spaces and tabs at the start and end of a line are ignored. To match a name that ends in a space, escape the space: `name\ `

### Default Ignored Files

`.filesignore` and `.files` are always ignored, in any case such as `.Files`, and are never copied to the destination. A source folder cannot sync its own settings into the destination, where the next run reads them. No negation pattern such as `!.files` includes them again. The hidden `.files-tmp` files that a copy builds before it moves them into place are ignored too, so one left by an interrupted run is never compared or synced.

### Example .filesignore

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

# Ignore config.json only at root
/config.json

# Ignore all .txt files in build directory and subdirectories
build/**/*.txt
```

### Disabling .filesignore

You can disable `.filesignore` pattern matching with the `--no-ignore` flag:

```bash
files compare dir1 dir2 --no-ignore
files sync source dest --no-ignore
```

The default ignored files stay ignored with `--no-ignore`.

If a `.filesignore` cannot be read, the command stops with exit code 2. Without its patterns, a mirror could delete files that you want to keep.

## Configuration with .files

Instead of passing options via CLI flags every time, you can create a `.files` configuration file in either the left or right directory. This is especially useful for directories that always need the same settings.

### .files File Locations

The tool looks for `.files` in two locations:

1. **Source/left directory**: `<source-dir>/.files`
2. **Destination/right directory**: `<dest-dir>/.files`

Right directory values override left directory values. CLI flags override all `.files` settings: every on/off flag has a `--no-` form (for example `--no-dry-run`, `--no-deletions`, `--no-verbose`, and `--ignore` to undo `noIgnore`), so you can switch off a value a `.files` turned on.

### Settings Read Only from the Destination

For `sync` and `cp`, the settings that can delete or overwrite files are read only from the destination `.files` or from CLI flags:

- `matchPrecision`, because a loose match pairs files with different names, and a sync then writes one over the other
- `deletions`
- `twoWay`
- `conflictResolution`
- `noIgnore`

If the source `.files` contains any of them, they are ignored and a warning naming the file is printed to stderr. This keeps a `.files` inside a folder you sync *from* (a download, a USB drive, a shared folder) from deleting or overwriting files in your destination. `compare` changes no files, so it reads these settings from both directories.

Every command reads `imagePath`, `musicPath` and `videoPath` only from the destination/right `.files`. A folder that you copy from cannot choose where the files go.

### Format

Simple `key = value` format, one per line. A comment starts with `#`, on its own line or after a value. If a key appears more than once, its last valid value wins. A value that is not valid for its key sets nothing, so a misspelled `dryRun = ture` after `dryRun = true` keeps the preview. Files prints a warning for each such line and for each unknown key.

These problems in the destination `.files` stop the command with exit code 2, before it reads or changes any other file:

- `imagePath`, `musicPath` or `videoPath` has a wrong pattern.
- A line has an unknown key or no `=`, but it contains a `{`. It is probably a pattern, such as `musicpath = {artist}/{title}`.
- The file cannot be read, or it is not UTF-8 text. This is also the case if Files cannot open its folder. On macOS, the message tells you when the privacy settings are the cause, and not the rights of the file.

To find all problems before you copy, use the [Check Command](#check-command).

```
# Fuzzy matching settings
matchPrecision = 0.8
sizeTolerance = 0.2 # similar sizes count as renamed

# Sync behavior
recursive = true
deletions = false
```

### Available Options

| Key | Type | Description |
|-----|------|-------------|
| `matchPrecision` | `0.0–1.0` | Fuzzy filename matching threshold |
| `sizeTolerance` | `0.0–1.0` | File size difference tolerance for fuzzy matches |
| `concurrentReads` | `1` or more | How many files to read and compare at once (default: 4) |
| `recursive` | `true/false` | Scan subdirectories recursively |
| `deletions` | `true/false` | Delete files not in source (one-way sync) |
| `showMoreRight` | `true/false` | Show additional right-side diff info |
| `dryRun` | `true/false` | List the changes and apply none |
| `verbose` | `true/false` | Show detailed output. `false` also leaves the list of files out of a dry run |
| `format` | `text/json/summary` | Output format |
| `twoWay` | `true/false` | Enable two-way sync |
| `conflictResolution` | `newest/source/destination/left/right/skip` | Conflict resolution strategy |
| `noIgnore` | `true/false` | Disable .filesignore loading |
| `imagePath` | pattern | Where images go in the destination. See [Naming Files by Their Tags](#naming-files-by-their-tags) |
| `musicPath` | pattern | Where music files go in the destination. See [Naming Files by Their Tags](#naming-files-by-their-tags) |
| `videoPath` | pattern | Where videos go in the destination. See [Naming Files by Their Tags](#naming-files-by-their-tags) |

Boolean values accept: `true`/`false`, `yes`/`no`, `1`/`0`.

See [.files.example](.files.example) for a complete example with documentation.

### Disabling .files

You can disable `.files` configuration loading with the `--no-config` flag:

```bash
files compare dir1 dir2 --no-config
files sync source dest --no-config
```

### Default Behavior

Like `.filesignore`, the `.files` configuration file is automatically excluded from comparison and sync operations. It will not be copied to destination directories.

## Naming Files by Their Tags

Cameras name photos `IMG_0001.JPG`, but each photo holds its date and its camera in tags. Music files hold their artist, album and title in the same way, and videos hold a date or the title of a show. A pattern uses these tags to give each file a folder and a name in the destination.

This command shows what a pattern does, and copies nothing:

```bash
files cp /Volumes/CARD ~/Photos --image-path '{year}/{year}-{month}-{day}/{file}' --dry-run
```

```
Copy (2)
 + DCIM/IMG_0001.JPG -> 2026/2026-12-26/IMG_0001.JPG
 + DCIM/IMG_0002.JPG -> 2026/2026-12-26/IMG_0002.JPG
```

If the names are right, run the command again without `--dry-run`. To use a pattern each time, put it in the `.files` of the destination:

```
imagePath = {year}/{year}-{month}-{day}/{file}
musicPath = {album_artist|artist}/{album}/{disc:gt(1)-}{track} {title}
videoPath = {year}/{year}-{month}-{day}/{file}
```

To see which tags a file has, and which path a pattern gives it, use the [Tags Command](#tags-command). To check the patterns in a `.files` without any media file, use the [Check Command](#check-command).

A pattern works in `cp`, `compare` and one-way `sync`. Images, music files and videos each have a pattern of their own. All other files keep their paths, and so does a kind without a pattern.

### Pattern Parts

| Part | Meaning |
|------|---------|
| `{year}` | The value of one tag |
| `{camera\|make}` | The first of these tags that has a value |
| `{camera\|"Unknown"}` | The tag, or the text in quotes if the tag has no value |
| `{disc:gt(1)-}` | A tag with a filter, and text that belongs to it. See [Filters](#filters) |
| `/` | The end of a folder name |
| `\{` | The character `{`. Write `\}`, `\"`, `\#` and `\\` the same way |
| Other text | Itself |

A file always keeps its extension, so a pattern does not name it.

In a `.files`, a `#` without a `\` before it starts a comment. In a shell, put the pattern in single quotes.

### Filters

A filter comes after the name of a tag and a `:`.

| Filter | Tags | Meaning |
|--------|------|---------|
| `gt(1)` | `track`, `disc` | The tag has a value only if the album has more than one of them |
| `lt(100)` | `track`, `disc` | The tag has a value only if the album has fewer than 100 of them |
| `eq(1)` | `track`, `disc` | The tag has a value only if the album has exactly one of them |
| `pad(3)` | All numbers | The number has three digits or more. `pad(1)` adds no zeros |
| `titlecase` | All texts | Each word starts with a capital letter: `hells bells` gives `Hells Bells` |
| `lowercase` | All texts | All letters are small: `hells bells` |
| `uppercase` | All texts | All letters are capitals: `HELLS BELLS` |
| `first(1)` | All texts | The first character. `first(3)` is the first three |
| `last(4)` | All texts | The last four characters |
| `truncate(40)` | All texts | At most 40 characters, with a whole word at the end. If the first word is longer, it is cut |
| `replace(_, -)` | All texts | A `-` in the place of each `_` |

`gt`, `lt` and `eq` compare how many tracks or discs the album has, and not the number of the one file. With several of them, all must be true: `{track:gt(9):lt(100)}`. You can write the name of a filter in any case, such as `{title:TitleCase}`.

Filters for texts work from left to right. `{artist:replace("The ", ""):first(1)}/{artist}` puts `The Beatles` in the folder `B`. If the filters leave no text, the tag has no value.

`replace` finds capital and small letters only as you write them. Put a text in quotes if it has a comma, a parenthesis, or a space at its start or end. To remove a text, replace it with nothing: `{title:replace(" (Remastered)", "")}`.

`titlecase` keeps the other capitals of a text, such as the ones in `DJ` and `McCartney`. A text that is all in capitals gets small letters first, so `HELLS BELLS` gives `Hells Bells`. To lower the other capitals too, use `{title:lowercase:titlecase}`.

Text after the last filter belongs to the tag. If the tag has no value, the text is left out too. With `{disc:gt(1)-}{track} {title}`, an album with two discs gets `2-03 Title`, and an album with one disc gets `03 Title`. A tag with `gt`, `lt` or `eq` never causes a skipped file.

A folder with no text is left out. With `{album}/{disc:gt(1)}/{title}`, only an album with several discs gets a folder for each disc.

Files looks at all music files of a run to find how many discs and tracks an album has. The biggest number in the album counts. A total in a tag, such as `1/2`, `DISCTOTAL` or `TOTALDISCS`, counts too, so a single file with a total also gets the right name.

Without `pad`, a number has as many digits as the biggest number in the album needs. In an album with 120 tracks, track 3 is `003`. A track always has two digits or more. The seasons and episodes of a show work the same way.

Files with the same `album` and `album_artist` are one album. If the files have no `album_artist`, they are one album only if they are in one folder, or in folders beside each other. Files with no `album` count with the others in their folder.

### Tags

Every file has these tags:

| Tag | Value |
|-----|-------|
| `file` | The name of the file, without its extension |
| `modified_year`, `modified_month`, `modified_day` | When the file last changed, in UTC |

Images have these too:

| Tag | Value |
|-----|-------|
| `year`, `month`, `day`, `hour`, `minute`, `second` | When the photo was taken, in the time of the camera |
| `make`, `camera`, `lens` | The maker of the camera, its model, and the lens |

Music files have these:

| Tag | Value |
|-----|-------|
| `title`, `artist`, `album`, `album_artist`, `genre`, `composer` | The text of the tag. If a file has several values for one tag, the first counts |
| `track` | The number of the track, with two digits or more: `03` |
| `disc` | The number of the disc: `1` |
| `year` | When the music was recorded or released. If the tag has a full date, only the year counts |

Videos have these:

| Tag | Value |
|-----|-------|
| `title`, `show` | The title, and the name of the show |
| `season`, `episode` | Their numbers, with two digits or more: `02` |
| `year`, `month`, `day`, `hour`, `minute`, `second` | When the video was taken |
| `make`, `camera` | The maker of the camera and its model |

Phones write the date of a video in the time of the place. Many cameras write only a date in UTC, and Files uses it as it is. A video from a late evening can then get the date of the next day. A film from a shop has the date when its file was made. Files reads the camera only from MP4 and QuickTime files, and from AVI files only the title and the date.

The `imagePath` pattern applies to raw images too, so a raw file and the JPEG of the same photo get the same folder. Many cameras write the lens of a raw file only in a part that Files does not read. If your pattern has `{lens}`, give it a second choice: `{lens|camera}`.

Files uses the extension of a file to find its kind, and its content to find the format:

| Kind | Formats | Extensions |
|------|---------|------------|
| Images | JPEG, HEIC, AVIF, TIFF, PNG, WebP | `jpg`, `jpeg`, `jpe`, `heic`, `heif`, `hif`, `avif`, `tif`, `tiff`, `png`, `webp` |
| Raw images | DNG, Canon, Nikon, Sony, Pentax, Olympus, Panasonic, Fujifilm | `dng`, `cr2`, `cr3`, `nef`, `arw`, `pef`, `orf`, `rw2`, `raf` |
| Music | FLAC, MP3, AAC and ALAC in M4A, Ogg Vorbis, Opus, WAV, AIFF, Monkey's Audio, WavPack, WMA | `flac`, `mp3`, `m4a`, `m4b`, `ogg`, `oga`, `opus`, `wav`, `aif`, `aiff`, `aifc`, `ape`, `wv`, `wma` |
| Videos | MP4, QuickTime, Matroska, WebM, AVI | `mp4`, `m4v`, `mov`, `mkv`, `webm`, `avi` |

A tag never makes a folder or a hidden file. If a tag holds a character that a file name cannot hold, such as `/`, the name gets a `_` in its place.

### Skipped Files

Files never guesses a name and never replaces a file with a different one. It skips a file and prints the reason in these cases:

- A tag in the pattern has no value. Use `|` with a second tag or a text to give the file a name. The command `files tags` shows the tags that the file has.
- The tags are damaged, or the content is of another kind than the extension says.
- A different file has the new path, in the destination or from the same copy. Add more tags to the pattern to make the names different, such as `{hour}{minute}{second}` for photos and videos, and `{disc:gt(1)-}` for music.
- Another file with the same content has the new path. One copy is enough.
- A `.filesignore` pattern matches the new path.

A skipped file does not change the exit code of `cp` and `sync`.

### The Second Run

Files works out the new path of each file on each run and looks for the file there. A second `cp` copies only new files, and `compare` finds no difference after a copy. If you change the pattern or the tags, the files get new paths, and the next run copies them again.

New files can change the paths of an album too. If you add the first file of a second disc, `{disc:gt(1)-}` puts the disc number in the name of every file of that album. The next run copies the album under the new names. The old copies stay until you delete them or use `--deletions`.

If you change a pattern, look at a dry run first. It shows the files that the destination already has under another name:

```
 + DCIM/IMG_0001.JPG -> 2026/03/IMG_0001.JPG (the destination has it as 2026/IMG_0001.JPG)

⚠ Already in the destination under another name: 1 of the files to copy
```

A copy gives the destination these files twice. With `--deletions`, the file with the old name is deleted in the same run. To find these files, a dry run with a pattern lists the whole destination and reads the files of the same size. This takes longer on a network volume.

If only the case of the letters changes, the result depends on the volume. Most macOS volumes take `Title` and `TITLE` as one name. There, the destination has the file already, and it keeps its old name.

### Patterns with --deletions

A mirror deletes each file in the destination that no source file maps to. If the new path of one file is unknown, Files deletes nothing in that run and says so. The copy of that file can be in the destination under a name that Files cannot work out. This is also the case for the files in a source folder that cannot be listed. To leave such a folder out, for example `.Trashes` on a memory card, add it to a `.filesignore`.

### Invalid Patterns

A wrong pattern stops the command with exit code 2 before Files reads or changes any other file. The message names the line in the `.files` and the problem, and a `^` shows the wrong character:

```
Error: /Volumes/Music/.files, line 3: musicPath is not a valid pattern: unknown tag {titel}. Did you mean {title}? (character 11)
  {artist}/{titel}
            ^
```

If several patterns are wrong, Files prints all of them. Two-way sync stops the same way, because a path does not lead back to the original name. To run once without the patterns in a `.files`, use `--no-patterns`.

## Terminal Status Reports

Files tells the terminal what it is doing with the [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status) (OSC 7501), so a terminal that supports it can show progress and notify you when a command finishes. Terminals that don't support the protocol ignore the reports.

| Command | While it runs | When it ends |
|---|---|---|
| `compare`, `compare-snapshot` | Comparing `left` and `right` | Done, with the number of differences, or error |
| `sync`, `cp` | The route, then each file being copied, updated or deleted | Done, with the number of operations, or error if any failed |
| `cut` | The album, with the share of tracks cut so far | Done, or error if any track failed |

Reports go to the controlling terminal, never into redirected output, so pipes and `--format json` stay clean. Set `FILES_STATUS` to change that:

```bash
FILES_STATUS=off files sync src dst              # send no reports
FILES_STATUS=status.log files cut album.cue      # append the reports to a file
```

## Usage

Files has three main commands: `compare` (default), `sync`, and `cp`. Two more commands work on media files: `cut` and `tags`.

### Compare Command

Compare two directories and report differences:

```bash
files compare <left-directory> <right-directory> [options]
# or simply (compare is the default command):
files <left-directory> <right-directory> [options]
```

#### Options

- `--recursive` / `--no-recursive` - Scan subdirectories recursively (default: recursive)
- `--match-precision THRESHOLD` - Fuzzy filename matching threshold from 0.0 to 1.0 (default: 1.0 for exact matching). Lower values enable matching files with similar names using Levenshtein distance
- `--size-tolerance TOLERANCE` - File size difference tolerance for fuzzy matches from 0.0 to 1.0 (default: 0.0 for exact comparison)
- `--concurrent-reads N` - How many files to read and compare at once, at least 1 (default: 4). Raise it for network volumes; see [Comparing on network volumes](#comparing-on-network-volumes)
- `--verbose`, `-v` - Show detailed output with all file paths
- `--format FORMAT` - Output format: `text` (default), `json`, `summary`
- `--no-ignore` - Disable .filesignore pattern matching
- `--image-path PATTERN` - Where images go in the destination, by their tags. See [Naming files by their tags](#naming-files-by-their-tags)
- `--music-path PATTERN` - The same for music files
- `--video-path PATTERN` - The same for videos
- `--no-patterns` - Turn off the patterns in .files
- `--no-config` - Disable .files configuration loading
- `--help`, `-h` - Show help message
- `--version` - Show version information

#### Exit Codes

- `0` - Directories are identical
- `1` - Differences found
- `2` - Error occurred (invalid directory, access denied, invalid pattern, etc.)

### Copy Command

Copy new and modified files from source to destination (without deletions):

```bash
files cp <source-directory> <destination-directory> [options]
```

This is a convenience command equivalent to `files sync --no-deletions` with one-way mode. It's useful for updating a destination directory with new and changed files from source while preserving any extra files in the destination.

#### Options

- `--show-more-right` - Scan leaf directories on the right side for additional diff information
- `--match-precision THRESHOLD` - Fuzzy filename matching threshold from 0.0 to 1.0 (default: 1.0 for exact matching)
- `--size-tolerance TOLERANCE` - File size difference tolerance for fuzzy matches from 0.0 to 1.0 (default: 0.0 for exact comparison)
- `--concurrent-reads N` - How many files to read and compare at once, at least 1 (default: 4). Raise it for network volumes; see [Comparing on network volumes](#comparing-on-network-volumes)
- `--dry-run` - List the changes, with the new path of each file, and apply none. With a pattern, it also shows the files that the destination already has under another name. `--no-verbose` leaves out the list and shows only the counts
- `--verbose`, `-v` - Show detailed output with all operations
- `--format FORMAT` - Output format: `text` (default), `json`, `summary`
- `--no-ignore` - Disable .filesignore pattern matching
- `--image-path PATTERN` - Where images go in the destination, by their tags. See [Naming files by their tags](#naming-files-by-their-tags)
- `--music-path PATTERN` - The same for music files
- `--video-path PATTERN` - The same for videos
- `--no-patterns` - Turn off the patterns in .files
- `--no-config` - Disable .files configuration loading

#### Example

```bash
# Preview what would be copied
files cp /source /backup --dry-run

# Copy new and modified files
files cp /source /backup --verbose
```

### Sync Command

Synchronize two directories:

```bash
files sync <source-directory> <destination-directory> [options]
```

#### Options

- `--two-way` / `--no-two-way` - Enable bidirectional sync (default: one-way)
- `--conflict-resolution STRATEGY` - For two-way sync: `newest` (default), `source`, `destination`, `skip`
- `--recursive` / `--no-recursive` - Scan subdirectories recursively (default: recursive)
- `--deletions` / `--no-deletions` - Delete files in destination that don't exist in source (one-way sync only, default: false)
- `--show-more-right` - Scan leaf directories on the right side for additional diff information (one-way sync without deletions only)
- `--match-precision THRESHOLD` - Fuzzy filename matching threshold from 0.0 to 1.0 (default: 1.0 for exact matching). Lower values enable matching files with similar names using Levenshtein distance
- `--size-tolerance TOLERANCE` - File size difference tolerance for fuzzy matches from 0.0 to 1.0 (default: 0.0 for exact comparison)
- `--concurrent-reads N` - How many files to read and compare at once, at least 1 (default: 4). Raise it for network volumes; see [Comparing on network volumes](#comparing-on-network-volumes)
- `--dry-run` - List the changes, with the new path of each file, and apply none. With a pattern, it also shows the files that the destination already has under another name. `--no-verbose` leaves out the list and shows only the counts
- `--verbose`, `-v` - Show detailed output with all operations
- `--format FORMAT` - Output format: `text` (default), `json`, `summary`
- `--no-ignore` - Disable .filesignore pattern matching
- `--image-path PATTERN` - Where images go in the destination, by their tags. See [Naming files by their tags](#naming-files-by-their-tags)
- `--music-path PATTERN` - The same for music files
- `--video-path PATTERN` - The same for videos
- `--no-patterns` - Turn off the patterns in .files
- `--no-config` - Disable .files configuration loading

#### Sync Modes

**One-way sync** (default): Copies and updates files from source to destination
- Copies files that exist only in source
- Updates files that differ between source and destination
- By default, does NOT delete files that exist only in destination
- Use `--deletions` flag to delete extra files in destination (mirrors source exactly). It also removes the folders that these deletions leave empty, and keeps the other empty folders.
- A mirror gives the destination the source's names: for each fuzzy-matched pair, it deletes the destination's file and copies the source's file by the source's name. Deletions go first.
- Sync copies files, not folders: a source folder that holds no file is not copied. A destination folder that holds no file, only empty folders or nothing, gives way to a source file at its path.

**Two-way sync** (`--two-way`): Bidirectional synchronization
- Copies files that exist only in either directory to the other
- Never deletes files (syncs in both directions)
- Resolves conflicts for modified files based on `--conflict-resolution` strategy

#### Conflict Resolution Strategies

- `newest` - Keep the file with the most recent modification time (default). If both files have the same modification time, sync skips the file and lists it as skipped, on every run, until one of them changes
- `source` - Always prefer the source file
- `destination` - Always prefer the destination file
- `skip` - Skip conflicting files, leave both unchanged

### Cut Command

Split an album image into tracks using its cue sheet (macOS only):

```bash
files cut <cue-file> [options]
```

- FLAC, WAV and AIFF are cut with Core Audio and keep their format and bit depth (16, 20 or 24-bit).
- APE and WavPack need [ffmpeg](https://ffmpeg.org) (`brew install ffmpeg`), which is found on `PATH`, `/opt/homebrew/bin` or `/usr/local/bin`. They are decoded once and written as FLAC.
- FLAC tracks are tagged with `TITLE`, `ARTIST`, `ALBUM`, `ALBUMARTIST`, `COMPOSER`, `GENRE`, `DATE`, `ISRC`, `TRACKNUMBER`, `TRACKTOTAL`, `DISCNUMBER` and `DISCTOTAL` from the cue sheet, with 8 KB of padding after the tags so a tag editor can change them later without rewriting the audio. WAV and AIFF tracks are not tagged.
- Tracks are named `NN - Title.ext`, or `NN - Performer - Title.ext` when a track's performer differs from the album's. A track with no title, or one of only spaces and dots, is named `NN - Track NN.ext`.

How tracks are cut:

- A track runs from its `INDEX 01` to the next track's `INDEX 01`, so pregaps (`INDEX 00`) stay at the end of the track before them.
- The first track of each file starts at the beginning of the file, so a hidden track or lead-in is kept in track 1.
- With several `FILE` lines, a track ends with its file.
- If the audio named by `FILE` is missing, the same name with another audio extension is used (a `.wav` sheet next to a `.flac` image), and a sheet with one `FILE` also matches audio named like the cue sheet.

#### Options

- `--output DIR`, `-o DIR` - Directory to write the tracks to (default: the cue sheet's directory)
- `--encoding NAME` - Cue sheet text encoding as an IANA name, e.g. `windows-1251` or `shift_jis` (default: UTF-8, then detected)
- `--overwrite` - Replace track files that already exist (a source file is never replaced)
- `--dry-run` - List the tracks without cutting them
- `--verbose`, `-v` - Show the source and time range of each track

#### Exit Codes

- `0` - All tracks were cut
- `1` - One or more tracks failed (for example, the file already exists)
- `2` - The cue sheet could not be read or its audio was not found

#### Example

```bash
# Preview the track names and ranges
files cut "Album.cue" --dry-run --verbose

# Cut into a separate folder
files cut "Album.cue" -o tracks
```

### Tags Command

Show the tags of images, music files and videos:

```bash
files tags <file>... [options]
```

For each file, the command prints every tag that has a value, by the name that the tag has in a pattern. If you give a pattern, it also prints the new path of the file. To see the names that a copy gives to an album, name all files of the album, because the [numbers depend on each other](#filters). The command changes no files:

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

If the pattern needs a tag that has no value, the last line names that tag: `no new path: no value for {lens}`. The command does not look for other files with the same new path.

#### Options

- `--pattern PATTERN` - A pattern to try. It must be valid for each kind of file in the list
- `--format FORMAT` - Output format: `text` (default) or `json`

With `--format json`, the output is a list with one object for each file. Each object has a `path` and `tags`, or an `error`. With a pattern, it also has a `newPath` or a list of `missingTags`.

#### Exit Codes

- `0` - All files were read. A tag without a value is not an error
- `1` - One or more files could not be read. The command prints the reason and goes on with the next file
- `2` - The pattern is not valid

### Check Command

Check a `.files` before you use it:

```bash
files check [<path>...]
```

A path is a directory with a `.files`, or a `.files` itself. Without a path, the command checks the current directory. It reads only the `.files`, so it is fast on a slow volume too, and it changes nothing:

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

For each right pattern, the last lines show the path of a file with made-up tags. To see the path of a real file, use the [Tags Command](#tags-command).

`files check --help` lists all settings with their values, and all tags and filters that a pattern can have. The help of `cp`, `sync`, `compare` and `tags` lists the tags and filters too.

#### Exit Codes

- `0` - Nothing is wrong
- `2` - A `.files` has a problem, or there is none at a path

## Fuzzy Filename Matching

The `--match-precision` option enables fuzzy matching of filenames using Levenshtein distance algorithm. This is useful when comparing directories with files that may have typos, slight variations, or systematic naming differences.

### How It Works

- **Threshold value**: A number from 0.0 to 1.0
  - `1.0` (default): Only exact filename matches
  - `0.8`: Allows ~20% character differences (recommended for typo detection)
  - `0.5`: Allows ~50% character differences (very permissive)
  - `0.0`: Matches any files (not recommended)

- **Matching is based on filename only**, not the full path
- **Exact matches are always preferred** over fuzzy matches
- **One-to-one mapping**: Each right file can only match one left file
- **Best pairs first**: the most similar pairs are matched first; ties go to files in the same folder, then to the alphabetically first path, so every run gives the same result
- **Ignore patterns and `--no-recursive` apply** to the files considered for matching
- **One-way sync** updates a changed pair by the source's name. It writes the source's file next to the destination's file, which stays as it is (see the example below). With `--deletions`, it deletes the destination's file of the pair and copies the source's file by its name, so the destination matches the source exactly
- **Two-way sync** resolves a matched pair between its two actual files and overwrites the losing file in place, so each side keeps its own name

### Size Tolerance

When fuzzy matching is enabled, matched files with different names will almost always have different content. The `--size-tolerance` option controls how to handle these pairs:

- **`0.0` (default)**: Exact content comparison. Files are compared byte by byte
- **`0.2`**: Files with sizes within 20% of each other are treated as the same file (renamed)
- **`0.5`**: Files with sizes within 50% are treated as the same file

Formula: files match if `abs(size1 - size2) <= min(size1, size2) * tolerance`

This is useful for detecting renamed files without treating them as modified.

### Use Cases

1. **Typo detection**: Find files with misspelled names (e.g., "report.txt" vs "reprot.txt")
2. **Version variations**: Match files with version numbers (e.g., "file_v1.txt" vs "file_v2.txt")
3. **Renamed files**: Identify files that were slightly renamed between directories
4. **Import cleanup**: Find near-duplicate files from different sources

### Examples

#### Detect typos in filenames

```bash
# Compare with fuzzy matching (80% similarity threshold)
files /backup /current --match-precision 0.8 --verbose
```

Output shows fuzzy-matched files as "modified":
```
Modified: (2):
 ^ document.txt (matched with: documnet.txt)
 ^ report.txt (matched with: reprot.txt)
```

#### Sync with fuzzy matching

```bash
# Sync files even if names have minor differences
files sync /source /dest --match-precision 0.8 --verbose
```

This will:
- Match `report.txt` in the source with `reprot.txt` in the destination
- Write `report.txt` with the content of the source to the destination
- Keep `reprot.txt` as it is. With `--deletions`, the sync deletes it

#### Fuzzy matching with size tolerance

```bash
# Match similar filenames and treat similar-sized files as renamed
files compare /dir1 /dir2 --match-precision 0.8 --size-tolerance 0.2
```

This matches files with 80% filename similarity. Fuzzy-matched pairs with sizes within 20% of each other are treated as the same file (renamed), not as modified.

#### Conservative fuzzy matching

```bash
# Use higher threshold (90%) for stricter matching
files /dir1 /dir2 --match-precision 0.9
```

Only files with very similar names match. For example, `document.txt` matches `documnt.txt`, but `report.txt` does not match `reprot.txt`. The two swapped letters count as two changes in a name of 10 characters, which is 20%.

## Comparing on Network Volumes

Comparing reads every file that exists on both sides, a few at a time: 4 by default. That suits a local SSD, where opening files contends in the kernel and reading more at once only uses more CPU. On a network volume each read waits on the server instead, so reading more files at once can be much faster:

```bash
files sync ~/Photos /Volumes/NAS/Photos --concurrent-reads 16
```

To use it every time, put it in the `.files` of the folder on that volume:

```
concurrentReads = 16
```

## Examples

### Compare Examples

### Basic comparison

```bash
files /path/to/dir1 /path/to/dir2
```

Output:
```
✗ Directories differ

Only in LEFT: (3):
  Use --verbose to see file list

Only in RIGHT: (2):
  Use --verbose to see file list

Modified: (1):
  Use --verbose to see file list

Unchanged: (2):
  Use --verbose to see file list

Summary: 3 left-only, 2 right-only, 1 modified, 2 unchanged
```

### Verbose output

```bash
files /path/to/dir1 /path/to/dir2 --verbose
```

Output:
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

### JSON output

```bash
files /path/to/dir1 /path/to/dir2 --format json
```

Status lines such as `Using config:` and `DRY RUN` go to stderr, so stdout holds only the JSON. The order of the keys is not fixed.

`matches` maps a left file to the right file it was paired with when their names differ: a fuzzy match, a name that differs only in case on a case-insensitive volume, or a name in another Unicode form. Each side's path is that side's own spelling.

`skipped` lists the items that are not part of the comparison, and `skipReasons` gives the reason for each of them. `newPaths` maps a left file to the path that a pattern gives it.

Output:
```json
{
  "onlyInLeft": [
    "deprecated/config.json",
    "old-file.txt",
    "temp/data.csv"
  ],
  "onlyInRight": [
    "assets/logo.png",
    "new-feature.swift"
  ],
  "modified": [
    "config.yaml"
  ],
  "common": [
    "README.md",
    "main.swift"
  ],
  "matches": {},
  "skipped": [],
  "skipReasons": {},
  "newPaths": {},
  "summary": {
    "onlyInLeftCount": 3,
    "onlyInRightCount": 2,
    "modifiedCount": 1,
    "commonCount": 2,
    "identical": false
  }
}
```

### Summary output

```bash
files /path/to/dir1 /path/to/dir2 --format summary
```

Output:
```
Identical: no
Only in left: 3
Only in right: 2
Modified: 1
Unchanged: 2
Skipped: 0
Total files: 8
```

### Non-recursive comparison

Compare only top-level files without scanning subdirectories:

```bash
files /path/to/dir1 /path/to/dir2 --no-recursive
```

### Use in scripts

```bash
#!/bin/bash

if files /backup /current --format summary; then
    echo "Backup is up to date"
else
    echo "Backup needs updating"
fi
```

### Sync Examples

#### Basic one-way sync (without deletions)

Copy and update files from source to destination (extra files in destination are kept):

```bash
files sync /source/dir /backup/dir --dry-run
```

Output:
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

Execute the sync:

```bash
files sync /source/dir /backup/dir --verbose
```

Output:
```
 ^ config.yaml (340 B)
 + docs/guide.md (2.10 KB)
 + new-file.txt (512 B)
 + src/main.swift (1.30 KB)
Performed 4 operation(s)

Copy (3)
 + docs/guide.md
 + new-file.txt
 + src/main.swift

Update (1)
 ^ config.yaml

Summary: 4 succeeded, 0 failed
```

#### One-way sync with deletions

Mirror source to destination exactly (deletes extra files in destination):

```bash
files sync /source/dir /backup/dir --deletions --dry-run
```

Output:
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

Execute the sync:

```bash
files sync /source/dir /backup/dir --deletions --verbose
```

Output:
```
 - old-file.txt
 ^ config.yaml (340 B)
 + docs/guide.md (2.10 KB)
 + new-file.txt (512 B)
 + src/main.swift (1.30 KB)
Performed 5 operation(s)

Copy (3)
 + docs/guide.md
 + new-file.txt
 + src/main.swift

Update (1)
 ^ config.yaml

Delete (1)
 - old-file.txt

Summary: 5 succeeded, 0 failed
```

#### Two-way sync with newest conflict resolution

Synchronize two directories bidirectionally, keeping the newest version of conflicting files:

```bash
files sync /dir1 /dir2 --two-way --conflict-resolution newest --verbose
```

Output:
```
 + another-file.md (2.10 KB)
 ^ conflicting-file.txt (340 B)
 + unique-in-dir1.txt (512 B)
 + unique-in-dir2.txt (1.30 KB)
Performed 4 operation(s)

Copy (3)
 + another-file.md
 + unique-in-dir1.txt
 + unique-in-dir2.txt

Update (1)
 ^ conflicting-file.txt

Summary: 4 succeeded, 0 failed
```

#### Two-way sync preferring source

Always prefer the source directory for conflicts:

```bash
files sync /source /dest --two-way --conflict-resolution source
```

#### Two-way sync skipping conflicts

Sync unique files but skip conflicting files:

```bash
files sync /dir1 /dir2 --two-way --conflict-resolution skip --verbose
```

#### JSON output for automation

```bash
files sync /source /dest --dry-run --format json
```

`left` is the file to read, and `right` is the file to write or delete. In a two-way sync, `left` can be a file in the destination. `type` is a symbol:

| Symbol | Operation |
|--------|-----------|
| `+` | Copy a file |
| `^` | Update a file |
| `-` | Delete a file |
| `!` | Skip a file. `reason` says why |
| `i` | Report a file that is only in the destination. This needs `--show-more-right` |

If a pattern gives a file a new path, the operation also has a `newPath`. In a dry run, `existingPath` shows the name under which the destination already has the file. `succeeded` also counts the skipped files, and in a dry run it counts the planned operations.

Output:
```json
{
  "operations": [
    {
      "type": "+",
      "path": "new-file.txt",
      "left": "/source/new-file.txt",
      "right": "/dest/new-file.txt"
    },
    {
      "type": "^",
      "path": "modified.txt",
      "left": "/source/modified.txt",
      "right": "/dest/modified.txt"
    }
  ],
  "failedOperations": [],
  "summary": {
    "total": 2,
    "succeeded": 2,
    "failed": 0
  }
}
```

#### Backup automation script

```bash
#!/bin/bash

# Mirror production to backup with exact mirroring (including deletions)
echo "Checking what would change..."
files sync /production /backup --deletions --dry-run --format summary

read -p "Proceed with sync? (y/n) " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    files sync /production /backup --deletions --verbose
    if [ $? -eq 0 ]; then
        echo "Backup completed successfully"
    else
        echo "Backup failed!"
        exit 1
    fi
fi
```

#### Bidirectional project sync

Keep two working directories in sync:

```bash
# Sync laptop and desktop project directories
files sync ~/projects/myapp /mnt/desktop/projects/myapp --two-way --conflict-resolution newest
```

# Building

Building needs Swift 6.4 or later (Xcode 27.1 or later).

```
swift build -c release \
  -Xswiftc -O \
  -Xswiftc -whole-module-optimization
```

# Benchmarks

FilesKit's directory comparison, sync planning, ignore matching and cue pipeline have performance benchmarks in [Benchmarks](Benchmarks/README.md), run from that directory:

```bash
swift package --allow-writing-to-package-directory benchmark
```

# Installation

You can copy it to your PATH:

```bash
cp .build/release/files /usr/local/bin/
```

Or create a symlink:

```bash
ln -s $(pwd)/.build/release/files /usr/local/bin/files
```

LICENSE: MIT

The test samples in [Tests/MediaSamples/exiftool](Tests/MediaSamples/exiftool/README.md) come from ExifTool and have its license. The libraries and the `files` command do not contain them.
