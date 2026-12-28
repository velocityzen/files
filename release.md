This release corrects bugs that can delete or lose files. If you use version 1.6.0 or 1.6.1, update before the next sync.

## Bugs in 1.6.0 and 1.6.1 that can lose files

- `--dry-run` did a real sync if the `.files` in the source had `dryRun = false`. Now an option in the command always replaces the setting.
- A `.files` in the source was able to turn on deletions in the destination. Now `cp` and `sync` read such settings only from the destination.
- If the update of a file failed, the old file was already gone. Now the old file stays until the new copy is complete and on the disk.

## New

- Files now has programs for Linux, on x86_64 and arm64. The command `cut` works only on macOS.
- `files cut` splits an album with a cue sheet into tracks, without a loss of quality.
- `files tags` shows the tags of images, music and videos.
- `files check` finds mistakes in a `.files`.
- Patterns such as `{artist}/{album}/{track} {title}` give the copied files a new path from their tags.
- A mirror stops if the source has no files, because such a source is often a drive that is not connected.
- If one file cannot be read, all other files are still copied.
- After Ctrl-C, no temporary file stays in the destination.
- Copies keep the Finder tags and all other attributes on each volume.

The [README](https://github.com/velocityzen/Files#readme) explains each of them.

## Before you update

- Files now needs macOS 27 or later. Version 1.6.1 needed macOS 15 or later.
- To let a mirror delete all files when the source has no files, use `--allow-empty-source`.
- A line in a `.filesignore` with a slash in the middle, such as `docs/notes.txt`, now matches only at the top level, as in Git. For each level, write `**/docs/notes.txt`.
- If a file cannot be read, `compare` gives the exit code 2, and `cp` and `sync` give 1.
- The JSON output has sorted keys, and the text of an error is now a sentence for people. It also has more fields, for example the reason why a file was skipped.
- An update waits until the new copy is on the disk. On an internal SSD, this takes less than one millisecond for a small file.

For Swift packages: `FilesKit` needs Swift 6.4. Some public types have new cases and functions have new parameters. `SyncProgress` and `ProgressHandler` are gone, because no function used them.
