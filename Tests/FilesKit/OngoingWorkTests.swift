import Foundation
import Synchronization
import Testing

@testable import FilesKit

@Suite("Work that ends with the program")
struct OngoingWorkTests {
    @Test("The end waits for a file that is about to appear, and then deletes it")
    func creationBeforeTheEnd() throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let path = directory.appendingPathComponent("copy").path(percentEncoded: false)
        let work = OngoingWork()
        let started = DispatchSemaphore(value: 0)
        let created = Mutex(false)

        work.add([path])
        Thread.detachNewThread {
            work.creating {
                started.signal()
                usleep(100_000)
                created.withLock {
                    $0 = FileManager.default.createFile(atPath: path, contents: nil)
                }
            }
        }
        try #require(started.wait(timeout: .now() + 10) == .success)

        #expect(end(work).wait(timeout: .now() + 10) == .success)
        #expect(created.withLock { $0 })
        #expect(!fileExists(at: path))
    }

    @Test("No file appears after the end")
    func creationAfterTheEnd() throws {
        let work = OngoingWork()
        try #require(end(work).wait(timeout: .now() + 10) == .success)

        let created = DispatchSemaphore(value: 0)
        Thread.detachNewThread { work.creating { _ = created.signal() } }

        #expect(created.wait(timeout: .now() + 0.2) == .timedOut)
    }

    @Test("A creation that never returns does not stop the end")
    func creationThatHangs() throws {
        let work = OngoingWork()
        let started = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            work.creating {
                started.signal()
                sleepForever()
            }
        }
        try #require(started.wait(timeout: .now() + 10) == .success)

        #expect(end(work).wait(timeout: .now() + 10) == .success)
    }

    // MARK: - Helpers

    /// Ends the work on a new thread. The result gets a signal at the point where the program ends.
    private func end(_ work: OngoingWork) -> DispatchSemaphore {
        let ended = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            work.end {
                ended.signal()
                sleepForever()
            }
        }
        return ended
    }
}

/// Stops the thread as the end of the program does, but the tests continue.
private func sleepForever() -> Never {
    while true {
        sleep(60)
    }
}
