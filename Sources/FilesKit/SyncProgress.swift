import Foundation

/// The progress of a sync at one moment.
public struct SyncProgress: Sendable {
    /// The operation that runs now, or `nil` if none runs.
    public let currentOperation: FileOperation?
    /// The number of operations that are complete.
    public let completedOperations: Int
    /// The number of all operations of the sync.
    public let totalOperations: Int
    /// The number of bytes of the current file that are already copied.
    public let currentFileBytes: Int64
    /// The size of the current file, in bytes.
    public let currentFileTotalBytes: Int64
    /// The number of bytes that the sync already copied, for all files.
    public let totalBytesTransferred: Int64
    /// The number of bytes that the sync must copy, for all files.
    public let totalBytes: Int64
    /// The speed of the copy, in bytes per second.
    public let bytesPerSecond: Double

    /// The part of the operations that is complete, from 0.0 to 1.0.
    public var percentage: Double {
        guard totalOperations > 0 else { return 0.0 }
        return Double(completedOperations) / Double(totalOperations)
    }

    /// The part of the current file that is copied, from 0.0 to 1.0.
    public var currentFilePercentage: Double {
        guard currentFileTotalBytes > 0 else { return 0.0 }
        return Double(currentFileBytes) / Double(currentFileTotalBytes)
    }

    /// The estimated time until the sync is complete, in seconds.
    ///
    /// The value is `nil` if the speed is not known.
    public var estimatedTimeRemaining: TimeInterval? {
        guard bytesPerSecond > 0 else { return nil }
        let bytesRemaining = totalBytes - totalBytesTransferred
        return Double(bytesRemaining) / bytesPerSecond
    }

    /// Creates a progress value. Each number is zero by default.
    ///
    /// - Parameters:
    ///   - currentOperation: The operation that runs now.
    ///   - completedOperations: The number of operations that are complete.
    ///   - totalOperations: The number of all operations.
    ///   - currentFileBytes: The number of copied bytes of the current file.
    ///   - currentFileTotalBytes: The size of the current file, in bytes.
    ///   - totalBytesTransferred: The number of copied bytes of all files.
    ///   - totalBytes: The number of bytes to copy for all files.
    ///   - bytesPerSecond: The speed of the copy.
    public init(
        currentOperation: FileOperation? = nil,
        completedOperations: Int = 0,
        totalOperations: Int = 0,
        currentFileBytes: Int64 = 0,
        currentFileTotalBytes: Int64 = 0,
        totalBytesTransferred: Int64 = 0,
        totalBytes: Int64 = 0,
        bytesPerSecond: Double = 0
    ) {
        self.currentOperation = currentOperation
        self.completedOperations = completedOperations
        self.totalOperations = totalOperations
        self.currentFileBytes = currentFileBytes
        self.currentFileTotalBytes = currentFileTotalBytes
        self.totalBytesTransferred = totalBytesTransferred
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
    }
}

/// A function that receives the progress of a sync.
public typealias ProgressHandler = @Sendable (SyncProgress) -> Void
