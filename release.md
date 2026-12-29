## New

- Sort photos, music and videos by their tags, such as the date of a photo or the artist of a song. A pattern gives each copied file its folder and its name:

  ```bash
  files cp /Volumes/CARD ~/Photos --image-path '{year}/{year}-{month}-{day}/{file}' --dry-run
  ```

  Patterns work for more than 40 file extensions, and camera raw files are included. See [Sort photos, music and videos](https://github.com/velocityzen/Files#sort-photos-music-and-videos).
- `files tags` shows the tags of a file, and the path that a pattern gives it.
- `files cut` splits an album with a cue sheet into tracks, without a loss of quality. It works only on macOS. See [Split an album into tracks](https://github.com/velocityzen/Files#split-an-album-into-tracks).
- `files check` finds mistakes in a `.files`. The other commands also give a warning for a line that has no effect.
- Files now has programs for Linux, on x86_64 and arm64.
- Apple notarized the program for macOS, so macOS also starts it after a download with a browser.
- `--concurrent-reads` sets how many files to read at the same time. A number higher than 4, the default, can be much faster for a network drive.
- Options that are on or off now have a `--no-` form. For example, `--no-deletions` turns off `deletions = true` for one run.
- Terminals that support the [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status) show the progress and send a notification at the end.

## Faster

| Task | 1.6.1 | This release |
|------|-------|--------------|
| Compare two folders with 10,000 equal files | 1.0 s | 0.25 s |
| Copy 5,000 new files | 2.2 s | 1.3 s |
| Match 1,500 files with similar names in each folder | 18 s | 0.05 s |

The times are from a Mac with an M4 Max and its internal drive, with small files. If the source and the destination are on the same APFS volume, large files are also faster. macOS then clones them, so a copy takes no more space until one of the files changes.

## Other fixes

- A line for a folder in a `.filesignore`, such as `build/`, had no effect. Now it leaves out the folder with everything in it.
- Copies of files of 10 MB or more lost their permissions, their modification date and their Finder tags. Now all copies keep them.
- If one file cannot be read, Files still copies all other files.
- After Ctrl-C, no incomplete file and no temporary file stays in the destination.
- `--conflict-resolution` accepts `source` and `destination`, as the documentation says. `left` and `right` still work.
- A dry run with `--format json` prints only JSON. Before, a line of text came first.
- A two-way sync lists the files that it skips, and the reason for each.
- If one of the two folders is inside the other, `cp` and `sync` stop.
- `files --version` shows the version of the release. The program of release 1.6.1 shows 1.6.0.

## Before you update

- Files needs macOS 27 or later. Version 1.6.1 needed macOS 15 or later.
- The archive for macOS has the new name `files-macos-arm64.tar.gz`. If a script downloads `files.tar.gz`, change the name in the script.
- Files skips symbolic links. Version 1.6.1 copied them. Links that are already in a backup stay there.
- If the `.files` of a source has one of these settings, move it to the `.files` of the destination: `deletions`, `twoWay`, `conflictResolution`, `matchPrecision`, `sizeTolerance` or `noIgnore`.
- A line in a `.filesignore` with a slash in the middle, such as `docs/notes.txt`, matches only at the top level, as in Git. To match it at each level, write `**/docs/notes.txt`.
- Files never copies a `.files` or a `.filesignore`. The lines `!.files` and `!.filesignore` have no effect.
- A mirror also removes the folders that its deletions leave empty.
- If the source is really empty and a mirror must delete all files, add `--allow-empty-source`.
- In the JSON output of `cp` and `sync`, a skipped file is an operation of the type `!`, and `summary` counts it. The text of an error is now a sentence for people.

## For Swift packages

- `FilesKit` needs Swift 6.4 and macOS 27.
- The new libraries `ImageTags`, `MusicTags` and `VideoTags` read the tags of media files. You can use each one without `FilesKit`.
- Some public types have new cases, and some functions have new parameters.
- `SyncProgress`, `ProgressHandler` and `DirectorySyncError.operationFailed` are gone.
