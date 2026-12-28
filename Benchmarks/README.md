# Benchmarks

Performance benchmarks for FilesKit and the tag libraries, built on [ordo-one/benchmark](https://github.com/ordo-one/benchmark) the same way as [fp-swift's](https://github.com/velocityzen/fp-swift/tree/main/Benchmarks). They live in their own package so the libraries never depend on the benchmark package.

Every benchmark records wall clock and CPU time, instructions, system calls, malloc count and bytes, bytes not freed, object allocations, and retain and release counts. All values are **per call** of the API under test.

## Suites

| Target | Covers |
| --- | --- |
| `DirectoryBenchmarks` | `directoryDifference` exact and fuzzy (`matchPrecision: 0.8`), fuzzy again where every name differs, a one-way `directorySync` dry run, the same on photos that are all copied already, with and without a pattern, and `Ignore.shouldIgnore` with the README's example patterns |
| `CueBenchmarks` | `CueSheet.parse` and `CueSheet.plan` at 12 and 99 tracks, and `cutTracks` of 30 seconds of WAV and FLAC in 10 tracks |
| `ImageTagsBenchmarks` | `ImageTags.read` on a sample of each format, on a JPEG with 20 MB of pixels, on PNG files with 16 and 1024 chunks of pixels and no EXIF, and on HEIC files with 16 and 1024 items before the EXIF |
| `MusicTagsBenchmarks` | `MusicTags.read` on a sample of each format, on MP3, FLAC and Ogg Vorbis files with a cover of 3 MB before the title, on an unsynchronized ID3v2.3 tag with such a cover, on FLAC files with 16 and 1024 other comments, on MP3 files with 16 and 1024 other frames, and on a library of 1000 files with 1, 4 and 16 threads |
| `VideoTagsBenchmarks` | `VideoTags.read` on a sample of each format, on an MP4 with 20 MB of pictures before its tags, on an MP4 with a large index at the end, and on MKV files with eight tags for each of 16 and 256 tracks |

The directory benchmarks run at `n: 100` and `n: 1000` files on two real trees of 4 KB files, ten per folder. 80% of the files are the same on both sides, so their contents are read and compared. 10% differ only in their last byte, and 10% are renamed on the right with two letters swapped, so fuzzy matching has pairs to find. In the benchmark where every name differs, no right file has its left file's name: half are renamed with two letters swapped and half have unrelated names, so fuzzy matching compares every left name with every right name. The files sit in the disk cache after warmup, so the numbers are FilesKit's scanning, matching and the reads it asks for. Every call gets an explicit `Ignore()`, so a `~/.filesignore` on the machine can't change the results.

The benchmarks of copied photos also run at `n: 100` and `n: 1000`. Every photo has 4 KB, and its copy is already on the right, at its own path or at the path that the pattern gives it. The gap between the two is the price of a pattern in a second run: Files reads the tags of every photo to find its copy.

The tag benchmarks read the samples in [Tests/MediaSamples](../Tests/MediaSamples). The large photo, the large video and the files with a large cover show that the readers skip what they do not need: their numbers must be close to those of the small samples. The unsynchronized ID3v2.3 tag is the exception, because its reader must go through every byte. The files with many chunks, items, comments, frames or tracks give the cost of one step: the difference between the two sizes, divided by the difference in `n`. The entry marked `(baseline)` is the hand-written floor: it opens a file, reads its first 64 bytes and closes it. The gap between the baseline and a reader is what an optimization can win back.

A small file takes six system calls: `open`, `close`, and two times `fstat` and one read. FileType reads the start of the file to find its type, and then the tag library reads the tags. The MP4 with its index at the end takes nine, because its headers are in four places. If this number grows, the reader reads the same part of the file again. The library benchmark records only time and system calls. All threads share the counters for memory and retains, and with them four threads are slower than one.

Fixtures are created in each benchmark's setup, in the temporary directory, and removed in its teardown.

## Running

Requires Swift 6.4 or later. Malloc statistics come from the benchmark package's malloc interposer, so there is nothing to install.

Run everything from this directory:

```bash
swift package --allow-writing-to-package-directory benchmark
```

SwiftPM runs benchmarks in a sandbox that blocks the Core Audio services `AVAudioFile` needs, so the `cutTracks` benchmarks are left out unless the sandbox is off:

```bash
swift package --disable-sandbox benchmark --target CueBenchmarks
```

Run one suite, or the benchmarks whose names match a regular expression. The expression must match the whole name without its `(n: …)` tags, so a filter selects every size of a benchmark:

```bash
swift package benchmark --target DirectoryBenchmarks
```

```bash
swift package benchmark --filter "directoryDifference.*"
```

List the benchmarks without running them:

```bash
swift package benchmark list
```

## Comparing before and after a change

Record a baseline, make the change, then compare the new code against it:

```bash
swift package --allow-writing-to-package-directory benchmark baseline update main
```

```bash
swift package benchmark baseline compare main
```

Baselines are saved in `.benchmarkBaselines/`, which is not committed: they are only comparable on the machine that recorded them.

Malloc, object-allocation and ARC counts are stable from run to run, even where comparison runs a task per file, so they are the numbers to watch first. The exception is the benchmark where every name differs: its retain and release counts depend on the random seed that Swift hashes with, which is another one in each run, and at 100 files they move by up to 13 percent. Times move with the machine's load and the disk; close other work before comparing them.

`baseline check` fails only when one of those four counts gets worse; times and the other metrics are reported by `compare` but never fail a check. The tolerance is `checkedTolerance` in [BenchmarkSupport.swift](Sources/BenchmarkSupport/BenchmarkSupport.swift), and 15 percent for the retain and release counts where every name differs.

```bash
swift package benchmark baseline check main
```

## Continuous integration

The [Benchmarks workflow](../.github/workflows/benchmarks.yml) benchmarks every push to `main` against the commit it was pushed on top of, and every pull request against its base branch. The job summary lists every metric's change, and the job fails when an allocation or ARC count regresses. It runs in SwiftPM's sandbox, so it leaves out `cutTracks`.

## Finding where allocations come from

Print the call stacks behind each benchmark's allocations, most frequent first:

```bash
swift package benchmark --target CueBenchmarks --filter "CueSheet.parse" --allocation-stacks
```

## Profiling

Each suite is an ordinary executable that runs all of its benchmarks when launched on its own, outside SwiftPM's sandbox, so it can be profiled in Instruments or debugged in lldb:

```bash
swift build -c release --product CueBenchmarks
```
