import FP

/// The rule for a two-way sync when a file is different on both sides.
public enum ConflictResolution: Sendable {
    /// Keep the file with the later modification date.
    case keepNewest
    /// Keep the file on the left side.
    case keepLeft
    /// Keep the file on the right side.
    case keepRight
    /// Keep both files as they are. The sync reports each of them as skipped.
    case skip
}

/// A file that is different on both sides of a two-way sync.
struct Conflict: Sendable {
    /// The relative path of the left file.
    let relativePath: String
    /// The path of the left file.
    let left: String
    /// The path of the right file. Its name can be different.
    let right: String

    /// Returns the step that a rule gives for this file.
    ///
    /// If the dates of the files cannot be read, the step is a failure, and the sync continues with
    /// the other files.
    func resolved(by rule: ConflictResolution) -> SyncStep {
        switch rule {
            case .keepLeft: .operation(update(from: left, to: right))
            case .keepRight: .operation(update(from: right, to: left))
            case .skip:
                .operation(skip("different on both sides, and the rule is to keep both files"))
            case .keepNewest: keepingNewest()
        }
    }

    /// Returns the step that keeps the file with the later modification date.
    private func keepingNewest() -> SyncStep {
        fileAttributes(at: left)
            .flatMap { left in fileAttributes(at: right).map { right in (left, right) } }
            .match(
                { left, right in
                    guard let leftDate = left.modificationDate,
                        let rightDate = right.modificationDate
                    else {
                        return .operation(
                            skip("changed on both sides, and a modification time is unknown"))
                    }
                    if leftDate == rightDate {
                        return .operation(skip("changed on both sides at the same time"))
                    }
                    return .operation(
                        leftDate > rightDate
                            ? update(from: self.left, to: self.right)
                            : update(from: self.right, to: self.left))
                },
                { error in
                    .failure(OperationError(operation: skip(error.description), error: error))
                }
            )
    }

    private func update(from source: String, to destination: String) -> FileOperation {
        FileOperation(
            type: .update, relativePath: relativePath, left: source, right: destination)
    }

    private func skip(_ reason: String) -> FileOperation {
        FileOperation(
            type: .skip, relativePath: relativePath, left: left, right: right, reason: reason)
    }
}
