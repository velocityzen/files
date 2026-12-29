import Foundation
import Testing

@testable import FilesKit
@testable import files

@Suite("Interrupted commands")
struct InterruptionTests {
    private static let signals = [SIGINT, SIGTERM, SIGHUP]

    // MARK: - Signals

    @Test("A signal during a copy leaves no temporary file", arguments: signals)
    func copy(signal: Int32) async throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        guard let source = try Self.folderThatCannotBeCloned(in: directory) else {
            return
        }
        // If the computer is busy, the copy can end before the signal. Then try again
        for attempt in 0..<20 {
            let output = directory.appendingPathComponent("out\(attempt)")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let process = try start(["cp", source, output.lastPathComponent], in: directory)
            var sawFile = false
            waits {
                sawFile = (try? TestHelpers.leftoverTempFiles(in: output))?.isEmpty == false
                return sawFile || !process.isRunning
            }
            kill(process.processIdentifier, signal)
            process.waitUntilExit()

            #expect(try TestHelpers.leftoverTempFiles(in: output).isEmpty)
            if sawFile, process.terminationReason == .uncaughtSignal {
                #expect(process.terminationStatus == signal)
                return
            }
            try FileManager.default.removeItem(at: output)
        }
        Issue.record("Each copy ended before the signal")
    }

    #if canImport(AVFoundation)
    @Test("A signal during a cut stops ffmpeg and deletes its folder", arguments: signals)
    func cut(signal: Int32) async throws {
        let directory = try TestHelpers.createTestDirectory(files: [
            "album.cue": "FILE \"album.wv\" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:00:00\n",
            "album.wv": "",
            // It writes its number and its arguments, makes the FLAC file, and never ends. It also
            // ignores the usual signals
            "bin/ffmpeg": """
            #!/bin/sh
            trap '' INT TERM HUP
            for argument; do
                case "$argument" in
                    file:*decoded.flac) echo "${argument#file:}" > folder; echo x > "${argument#file:}" ;;
                esac
            done
            echo $$ > number.new && mv number.new number
            while :; do sleep 0.1; done
            """,
        ])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let bin = directory.appendingPathComponent("bin").path(percentEncoded: false)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: bin + "/ffmpeg")

        let process = try start(
            ["cut", "album.cue"], in: directory, environment: ["PATH": "\(bin):/usr/bin:/bin"])
        let number = directory.appendingPathComponent("number")
        #expect(waits { fileExists(at: number.path(percentEncoded: false)) })
        let ffmpeg = try #require(
            pid_t(
                TestHelpers.readFile(at: number).trimmingCharacters(in: .whitespacesAndNewlines)))
        let decoded = try TestHelpers.readFile(at: directory.appendingPathComponent("folder"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(fileExists(at: decoded))
        kill(process.processIdentifier, signal)
        process.waitUntilExit()

        #expect(process.terminationReason == .uncaughtSignal)
        #expect(process.terminationStatus == signal)
        #expect(waits { kill(ffmpeg, 0) == -1 })
        #expect(!directoryExists(at: (decoded as NSString).deletingLastPathComponent))
    }
    #endif

    /// On Linux, each program that this process starts also ignores the signals that this process
    /// ignores. The tests above then fail if a command ran in this process before them.
    @Test("A command that runs in this process does not change the signals of the process")
    func signalsOfThisProcess() async throws {
        let missing = "/nonexistent-\(UUID().uuidString)"
        var sync = try Files.SyncCommand.parse([missing, missing, "--dry-run"])
        var cut = try Files.CutCommand.parse([missing])
        await #expect(throws: (any Error).self) { try await sync.run() }
        await #expect(throws: (any Error).self) { try await cut.run() }

        // A shell or `nohup` can ignore the other two signals before the tests start
        #expect(!Signals.isIgnored(SIGTERM))
    }

    // MARK: - Files of earlier commands

    @Test("A sync deletes the temporary files of a process that does not run")
    func abandonedFiles() async throws {
        let ended = try start([], in: TestHelpers.temporaryDirectory, program: "/usr/bin/true")
        ended.waitUntilExit()
        let running = try start(["60"], in: TestHelpers.temporaryDirectory, program: "/bin/sleep")
        defer { running.terminate() }

        let mine = TemporaryFileName.computer
        let other = mine == "00000000" ? "00000001" : "00000000"
        let id = UUID().uuidString
        let abandoned = ".\(id).\(mine)-\(ended.processIdentifier).files-tmp.flac"
        let kept = [
            ".\(id).\(mine)-\(running.processIdentifier).files-tmp",
            // This computer does not know the processes of a different one
            ".\(id).\(other)-\(ended.processIdentifier).files-tmp",
            ".\(id).files-tmp.jpg",
            // Not a name that this program makes
            ".notes.files-tmp", "\(id).\(mine)-\(ended.processIdentifier).files-tmp",
        ]
        let left = try TestHelpers.createTestDirectory(files: ["a/new.txt": "1"])
        let right = try TestHelpers.createTestDirectory(
            files: Dictionary(uniqueKeysWithValues: ([abandoned] + kept).map { ("a/" + $0, "x") }))
        defer {
            try? TestHelpers.cleanupTestDirectory(left)
            try? TestHelpers.cleanupTestDirectory(right)
        }
        func sync(dryRun: Bool) async throws -> Set<String> {
            _ = await TestHelpers.collect(
                await directorySync(
                    left: left.path(percentEncoded: false),
                    right: right.path(percentEncoded: false), mode: .oneWay, dryRun: dryRun,
                    ignore: Ignore(patterns: [])))
            return Set(
                try FileManager.default.contentsOfDirectory(
                    atPath: right.appendingPathComponent("a").path(percentEncoded: false)))
        }

        #expect(try await sync(dryRun: true) == Set(kept + [abandoned]))
        #expect(try await sync(dryRun: false) == Set(kept + ["new.txt"]))
    }

    @Test("A temporary file of an unknown process is abandoned after one day")
    func oldFiles() throws {
        let id = UUID().uuidString
        let names = [".\(id).files-tmp", ".\(id).files-tmp.flac"]
        let directory = try TestHelpers.createTestDirectory(
            files: Dictionary(uniqueKeysWithValues: names.map { ($0, "x") }))
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let day = TemporaryFileName.maximumAge
        for name in names {
            let path = directory.appendingPathComponent(name).path(percentEncoded: false)
            // A copy gets the date of its source, so an old date alone does not count
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: path)
            let later = { Date().addingTimeInterval($0) }
            #expect(!TemporaryFileName.isAbandoned(name, at: path))
            #expect(!TemporaryFileName.isAbandoned(name, at: path, now: later(day - 60)))
            #expect(TemporaryFileName.isAbandoned(name, at: path, now: later(day + 60)))
        }
        let folder = directory.path(percentEncoded: false)
        #expect(!TemporaryFileName.isAbandoned(names[0], at: folder, now: .distantFuture))
    }

    @Test("A new temporary file has a name that a later command knows")
    func newNames() throws {
        let name = TemporaryFileName.make(fileExtension: "flac")
        let directory = try TestHelpers.createTestDirectory(files: [name: "x"])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let path = directory.appendingPathComponent(name).path(percentEncoded: false)
        // This process still runs
        #expect(!TemporaryFileName.isAbandoned(name, at: path, now: .distantFuture))
        #expect(name.contains(".\(TemporaryFileName.computer)-\(getpid())."))
    }

    // MARK: - Helpers

    private func start(
        _ arguments: [String], in directory: URL, environment: [String: String] = [:],
        program: String? = nil
    ) throws -> Process {
        let process = Process()
        process.executableURL =
            program.map { URL(fileURLWithPath: $0) } ?? TestHelpers.filesExecutable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ProcessInfo.processInfo.environment
            .merging(["FILES_STATUS": "off"]) { $1 }.merging(environment) { $1 }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }

    /// Waits until a condition is true, for 10 seconds at most
    ///
    /// This does not use `Task.sleep`, because the other tests keep the threads of Swift busy
    @discardableResult
    private func waits(for condition: () -> Bool) -> Bool {
        let end = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < end {
            if condition() { return true }
            usleep(200)
        }
        return false
    }

    /// Returns a folder with files that need some time to copy, or `nil` if there is none.
    ///
    /// A clone needs no time. The system of a Mac is on a different volume, so its files cannot be
    /// clones.
    private static func folderThatCannotBeCloned(in directory: URL) throws -> String? {
        #if canImport(Darwin)
        let fonts = "/System/Library/Fonts"
        return directoryExists(at: fonts) ? fonts : nil
        #else
        let source = directory.appendingPathComponent("source")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for index in 0..<4 {
            try Data(count: 200 << 20).write(to: source.appendingPathComponent("\(index)"))
        }
        return source.path(percentEncoded: false)
        #endif
    }
}
