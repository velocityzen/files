import ArgumentParser
import FilesKit
import Foundation

/// The values of the option `--format`.
enum OutputFormat: String, ExpressibleByArgument, CaseIterable {
    /// Text for people.
    case text
    /// JSON for other programs.
    case json
    /// Only the number of files in each group.
    case summary
}

/// Prints the results and the messages of the commands.
enum OutputFormatter {
    // MARK: - Lines

    /// Prints one line for people to the standard output.
    ///
    /// Use this for all text except JSON, because a line can contain the name of a file. See
    /// ``printable(_:)``.
    static func printLine(_ line: String = "") {
        print(printable(line))
    }

    /// Prints the lines of a message to the standard error output.
    ///
    /// The standard output contains only the results, so that another program can read them.
    static func printDiagnostic(_ lines: String...) {
        printDiagnostic(lines)
    }

    /// Prints the lines of a message to the standard error output.
    static func printDiagnostic(_ lines: [String]) {
        let text = lines.map { printable($0) + "\n" }.joined()
        FileHandle.standardError.write(Data(text.utf8))
    }

    // MARK: - Config Printing

    /// Prints the `.files` and `.filesignore` files that a command uses, and all warnings.
    static func printConfig(_ config: Config, ignore: Ignore, verbose: Bool) {
        var hasOutput = false

        if config.hasLoadedFiles {
            for file in config.loadedFiles {
                printDiagnostic("Using config: \(file)")
            }
            if verbose {
                printDiagnostic(
                    ["Config settings:"] + "\(config)".components(separatedBy: "\n"))
            }
            hasOutput = true
        }

        for (file, setting) in config.ignoredSettings {
            printDiagnostic(
                "Warning: ignoring '\(setting)' from source config \(file); settings that delete, overwrite or rename files are only read from the destination .files or CLI flags"
            )
        }

        // The `.files` of the source can belong to another program and have many wrong lines
        let shown = 5
        for warning in config.warnings.prefix(shown) {
            printDiagnostic("Warning: \(warning.localizedDescription)")
        }
        if config.warnings.count > shown {
            printDiagnostic(
                "Warning: \(config.warnings.count - shown) more problems. 'files check' lists all of them"
            )
        }

        if verbose && ignore.hasLoadedFiles {
            for file in ignore.loadedFiles {
                printDiagnostic("Using ignore: \(file)")
            }
            hasOutput = true
        }

        if hasOutput {
            printDiagnostic("")
        }
    }

    // MARK: - Error Printing

    /// Prints an error to the standard error output.
    static func printError(_ error: any Error) {
        printDiagnostic("Error: \(error.localizedDescription)")
    }

    // MARK: - Sync Results Printing

    /// Prints the results of a sync or a copy.
    ///
    /// - Parameters:
    ///   - format: The output format.
    ///   - results: The last result of each operation.
    ///   - verbose: Pass `true` to list each file.
    ///   - dryRun: Pass `true` if no file was changed.
    static func printResults(
        format: OutputFormat, results: [OperationResult], verbose: Bool, dryRun: Bool
    ) {
        switch format {
            case .text:
                printTextFormat(results: results, verbose: verbose, dryRun: dryRun)
            case .json:
                printJSONFormat(results: results)
            case .summary:
                printSummaryFormat(results: results, dryRun: dryRun)
        }
    }

    private static func printTextFormat(results: [OperationResult], verbose: Bool, dryRun: Bool) {
        let operations = fileOperations(results)
        let failedOperations = results.failedOperations
        let skipped = skippedOperations(results)

        // Always list the skipped files, because the sync did not do what the user wanted
        if !skipped.isEmpty {
            printLine()
            printLine("⚠ Skipped (\(skipped.count)):")
            for operation in skipped.sorted(by: { $0.relativePath < $1.relativePath }) {
                printLine("  ! \(operation.relativePath): \(operation.reason ?? "skipped")")
            }
        }

        if operations.isEmpty && failedOperations.isEmpty {
            printLine("✓ No operations needed")
            return
        }

        if !operations.isEmpty {
            let (copies, updates, deletes, infos) = groupOperations(operations)

            printLine()
            let verb = dryRun ? "Would perform" : "Performed"
            printLine("\(verb) \(operations.count) operation(s)")
            printLine()

            if !copies.isEmpty {
                printOperationList("Copy", operations: copies, verbose: verbose)
                printLine()
            }

            if !updates.isEmpty {
                printOperationList("Update", operations: updates, verbose: verbose)
                printLine()
            }

            if !deletes.isEmpty {
                printOperationList("Delete", operations: deletes, verbose: verbose)
                printLine()
            }

            if !infos.isEmpty {
                printOperationList("Info", operations: infos, verbose: verbose)
                printLine()
            }
        }

        let existing = operations.count { $0.existingPath != nil }
        if existing > 0 {
            printLine(
                "⚠ Already in the destination under another name: \(existing) of the files to copy")
        }

        if !dryRun {
            // Skipped files do not count as successful
            printLine(
                "Summary: \(results.succeeded - skipped.count) succeeded, \(results.failed) failed"
            )
        }

        // A dry run can also have errors, because the comparison can fail
        if !failedOperations.isEmpty {
            printLine()
            printLine("❌ Failed Operations (\(failedOperations.count)):")
            for (operation, error) in failedOperations {
                printLine("  ✗ \(operation.pathDescription)")
                // An operation of the type `compare` has its error in place of the path
                if operation.type != .compare {
                    printLine("    Error: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Returns the files that the sync skipped, without those that it cannot read.
    ///
    /// A file that cannot be read is in the list of the failed operations.
    private static func skippedOperations(_ results: [OperationResult]) -> [FileOperation] {
        let failed = Set(results.failedOperations.map(\.operation))
        return results.operations.filter { $0.type == .skip && !failed.contains($0) }
    }

    /// Returns the operations on files, without those of the types `compare` and `skip`.
    private static func fileOperations(_ results: [OperationResult]) -> [FileOperation] {
        results.operations.filter { $0.type != .compare && $0.type != .skip }
    }

    /// Prints a title with the number of operations, and also each operation if `verbose` is
    /// `true`.
    static func printOperationList(
        _ title: String, operations: [FileOperation], verbose: Bool
    ) {
        printLine("\(title) (\(operations.count))")
        if verbose {
            for operation in operations.sorted(by: { $0.relativePath < $1.relativePath }) {
                printOperation(operation)
            }
        }
    }

    /// Prints one operation with its symbol and its paths.
    static func printOperation(_ operation: FileOperation) {
        let existing = operation.existingPath.map { " (the destination has it as \($0))" }
        printLine(" \(operation.type) \(operation.pathDescription)\(existing ?? "")")
    }

    private static func printJSONFormat(results: [OperationResult]) {
        let operations = results.operations.map { op in
            var entry = [
                "type": String(describing: op.type),
                "path": op.relativePath,
                "left": op.left ?? "",
                "right": op.right,
            ]
            entry["reason"] = op.reason
            entry["newPath"] = op.newPath
            entry["existingPath"] = op.existingPath
            return entry
        }

        let failedOps = results.failedOperations.map { (operation, error) in
            var entry = [
                "type": String(describing: operation.type),
                "path": operation.relativePath,
                "left": operation.left ?? "",
                "right": operation.right,
                "error": String(describing: error),
            ]
            entry["newPath"] = operation.newPath
            return entry
        }

        let resultDict: [String: Any] = [
            "operations": operations,
            "failedOperations": failedOps,
            "summary": [
                "total": results.operations.count,
                "succeeded": results.succeeded,
                "failed": results.failed,
            ],
        ]

        printJSON(resultDict)
    }

    private static func printSummaryFormat(results: [OperationResult], dryRun: Bool) {
        let operations = fileOperations(results)
        let (copies, updates, deletes, infos) = groupOperations(operations)

        printLine("Total operations: \(operations.count)")
        printLine("Copy: \(copies.count)")
        printLine("Update: \(updates.count)")
        printLine("Delete: \(deletes.count)")
        printLine("Info: \(infos.count)")
        printLine("Skipped: \(skippedOperations(results).count)")

        if !dryRun {
            printLine("Succeeded: \(results.succeeded)")
            printLine("Failed: \(results.failed)")
        } else {
            let existing = operations.count { $0.existingPath != nil }
            if existing > 0 {
                printLine("Already there under another name: \(existing)")
            }
            if results.failed > 0 {
                printLine("Failed: \(results.failed)")
            }
        }
    }

    // MARK: - Difference Results Printing

    /// Prints the differences between two directories.
    ///
    /// - Parameters:
    ///   - diff: The differences.
    ///   - format: The output format.
    ///   - verbose: Pass `true` to list each file.
    static func printDifferenceResults(
        diff: DirectoryDifference, format: OutputFormat, verbose: Bool
    ) {
        switch format {
            case .text:
                printDifferenceTextFormat(diff: diff, verbose: verbose)
            case .json:
                printDifferenceJSONFormat(diff: diff)
            case .summary:
                printDifferenceSummaryFormat(diff: diff)
        }
    }

    private static func printDifferenceTextFormat(diff: DirectoryDifference, verbose: Bool) {
        let totalDifferences =
            diff.onlyInLeft.count + diff.onlyInRight.count + diff.modified.count

        if totalDifferences == 0 {
            printSkipped(diff)
            let unreadable = diff.unreadableFiles.count
            printLine(
                unreadable == 0
                    ? "✓ Directories are identical"
                    : "✗ No differences found, but \(unreadable) file(s) cannot be read")
            if verbose {
                printLine("  Common files: \(diff.common.count)")
            }
            return
        }

        printLine("✗ Directories differ")
        printLine()

        printFileList(
            "Only in LEFT", prefix: " +", files: diff.onlyInLeft, newPaths: diff.newPaths,
            verbose: verbose)
        printLine()
        printFileList("Only in RIGHT", prefix: " +", files: diff.onlyInRight, verbose: verbose)
        printLine()
        printFileList(
            "Modified", prefix: " ^", files: diff.modified, matches: diff.matches,
            verbose: verbose)
        printLine()
        printFileList(
            "Unchanged", prefix: " ~", files: diff.common, matches: diff.matches,
            verbose: verbose)
        printLine()

        printSkipped(diff)

        printLine(
            "Summary: \(diff.onlyInLeft.count) left-only, \(diff.onlyInRight.count) right-only, \(diff.modified.count) modified, \(diff.common.count) unchanged"
        )
    }

    /// Prints the items that are not part of the comparison, each with the reason.
    private static func printSkipped(_ diff: DirectoryDifference) {
        guard !diff.skipped.isEmpty else {
            return
        }
        printLine("⚠ Skipped (\(diff.skipped.count)):")
        for path in diff.skipped.sorted() {
            printLine("  ! \(path): \(diff.skipReason(for: path))")
        }
        printLine()
    }

    /// Prints a title with the number of files, and also each file if `verbose` is `true`.
    ///
    /// - Parameters:
    ///   - message: The title.
    ///   - prefix: The text before each file.
    ///   - files: The relative paths of the files.
    ///   - matches: The right path for each file that has a different name there.
    ///   - newPaths: The new path for each file to which a pattern applies.
    ///   - verbose: Pass `true` to list each file.
    static func printFileList(
        _ message: String, prefix: String, files: Set<String>, matches: [String: String] = [:],
        newPaths: [String: String] = [:], verbose: Bool
    ) {
        if files.isEmpty {
            return
        }

        printLine("\(message): (\(files.count)):")
        if verbose {
            for file in files.sorted() {
                if let match = matches[file] {
                    printLine("\(prefix) \(file) (matched with: \(match))")
                } else {
                    printLine("\(prefix) \(file.arrow(to: newPaths[file]))")
                }
            }
        } else {
            printLine("  Use --verbose to see file list")
        }
    }

    private static func printDifferenceJSONFormat(diff: DirectoryDifference) {
        let result: [String: Any] = [
            "onlyInLeft": Array(diff.onlyInLeft).sorted(),
            "onlyInRight": Array(diff.onlyInRight).sorted(),
            "modified": Array(diff.modified).sorted(),
            "common": Array(diff.common).sorted(),
            "matches": diff.matches,
            "skipped": Array(diff.skipped).sorted(),
            "skipReasons": Dictionary(
                uniqueKeysWithValues: diff.skipped.map {
                    ($0, diff.skipReason(for: $0).description)
                }
            ),
            "newPaths": diff.newPaths,
            "summary": [
                "onlyInLeftCount": diff.onlyInLeft.count,
                "onlyInRightCount": diff.onlyInRight.count,
                "modifiedCount": diff.modified.count,
                "commonCount": diff.common.count,
                "identical": !diff.hasDifferences && diff.unreadableFiles.isEmpty,
            ],
        ]

        printJSON(result)
    }

    private static func printDifferenceSummaryFormat(diff: DirectoryDifference) {
        let identical =
            diff.hasDifferences ? "no" : diff.unreadableFiles.isEmpty ? "yes" : "unknown"
        printLine("Identical: \(identical)")
        printLine("Only in left: \(diff.onlyInLeft.count)")
        printLine("Only in right: \(diff.onlyInRight.count)")
        printLine("Modified: \(diff.modified.count)")
        printLine("Unchanged: \(diff.common.count)")
        printLine("Skipped: \(diff.skipped.count)")
        printLine(
            "Total files: \(diff.onlyInLeft.count + diff.onlyInRight.count + diff.modified.count + diff.common.count)"
        )
    }

    // MARK: - Utility Functions

    /// Prints a dictionary or an array as JSON.
    static func printJSON(_ object: Any) {
        if let jsonData = try? JSONSerialization.data(
            withJSONObject: object, options: .prettyPrinted),
            let jsonString = String(data: jsonData, encoding: .utf8)
        {
            print(jsonString)
        }
    }

    /// Groups operations by their type.
    private static func groupOperations(_ operations: [FileOperation]) -> (
        copies: [FileOperation],
        updates: [FileOperation],
        deletes: [FileOperation],
        infos: [FileOperation]
    ) {
        let grouped = operations.reduce(
            into: [FileOperation.OperationType: [FileOperation]]()
        ) { dict, operation in
            dict[operation.type, default: []].append(operation)
        }

        return (
            copies: grouped[.copy] ?? [],
            updates: grouped[.update] ?? [],
            deletes: grouped[.delete] ?? [],
            infos: grouped[.info] ?? []
        )
    }
}
