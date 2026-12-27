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
    // MARK: - Diagnostics

    /// Prints a message to the standard error output.
    ///
    /// The standard output contains only the results, so that another program can read them.
    static func printDiagnostic(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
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
                printDiagnostic("Config settings:\n\(config)")
            }
            hasOutput = true
        }

        for (file, setting) in config.ignoredSettings {
            printDiagnostic(
                "Warning: ignoring '\(printable(setting))' from source config \(file); settings that delete, overwrite or rename files are only read from the destination .files or CLI flags"
            )
        }

        // The `.files` of the source can belong to another program and have many wrong lines
        let shown = 5
        for warning in config.warnings.prefix(shown) {
            printDiagnostic("Warning: \(printable(warning.localizedDescription))")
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
            print()
            print("⚠ Skipped (\(skipped.count)):")
            for operation in skipped.sorted(by: { $0.relativePath < $1.relativePath }) {
                print("  ! \(operation.relativePath): \(operation.reason ?? "skipped")")
            }
        }

        if operations.isEmpty && failedOperations.isEmpty {
            print("✓ No operations needed")
            return
        }

        if !operations.isEmpty {
            let (copies, updates, deletes, infos) = groupOperations(operations)

            print()
            let verb = dryRun ? "Would perform" : "Performed"
            print("\(verb) \(operations.count) operation(s)")
            print()

            if !copies.isEmpty {
                printOperationList("Copy", operations: copies, verbose: verbose)
                print()
            }

            if !updates.isEmpty {
                printOperationList("Update", operations: updates, verbose: verbose)
                print()
            }

            if !deletes.isEmpty {
                printOperationList("Delete", operations: deletes, verbose: verbose)
                print()
            }

            if !infos.isEmpty {
                printOperationList("Info", operations: infos, verbose: verbose)
                print()
            }
        }

        let existing = operations.count { $0.existingPath != nil }
        if existing > 0 {
            print(
                "⚠ Already in the destination under another name: \(existing) of the files to copy")
        }

        if !dryRun {
            // Skipped files do not count as successful
            print(
                "Summary: \(results.succeeded - skipped.count) succeeded, \(results.failed) failed"
            )
        }

        // A dry run can also have errors, because the comparison can fail
        if !failedOperations.isEmpty {
            print()
            print("❌ Failed Operations (\(failedOperations.count)):")
            for (operation, error) in failedOperations {
                print("  ✗ \(operation.pathDescription)")
                // An operation of the type `compare` has its error in place of the path
                if operation.type != .compare {
                    print("    Error: \(error.localizedDescription)")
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
        print("\(title) (\(operations.count))")
        if verbose {
            for operation in operations.sorted(by: { $0.relativePath < $1.relativePath }) {
                printOperation(operation)
            }
        }
    }

    /// Prints one operation with its symbol and its paths.
    static func printOperation(_ operation: FileOperation) {
        let existing = operation.existingPath.map { " (the destination has it as \($0))" }
        print(" \(operation.type) \(operation.pathDescription)\(existing ?? "")")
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

        print("Total operations: \(operations.count)")
        print("Copy: \(copies.count)")
        print("Update: \(updates.count)")
        print("Delete: \(deletes.count)")
        print("Info: \(infos.count)")
        print("Skipped: \(skippedOperations(results).count)")

        if !dryRun {
            print("Succeeded: \(results.succeeded)")
            print("Failed: \(results.failed)")
        } else {
            let existing = operations.count { $0.existingPath != nil }
            if existing > 0 {
                print("Already there under another name: \(existing)")
            }
            if results.failed > 0 {
                print("Failed: \(results.failed)")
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
            print(
                unreadable == 0
                    ? "✓ Directories are identical"
                    : "✗ No differences found, but \(unreadable) file(s) cannot be read")
            if verbose {
                print("  Common files: \(diff.common.count)")
            }
            return
        }

        print("✗ Directories differ")
        print()

        printFileList(
            "Only in LEFT", prefix: " +", files: diff.onlyInLeft, newPaths: diff.newPaths,
            verbose: verbose)
        print()
        printFileList("Only in RIGHT", prefix: " +", files: diff.onlyInRight, verbose: verbose)
        print()
        printFileList(
            "Modified", prefix: " ^", files: diff.modified, matches: diff.matches,
            verbose: verbose)
        print()
        printFileList(
            "Unchanged", prefix: " ~", files: diff.common, matches: diff.matches,
            verbose: verbose)
        print()

        printSkipped(diff)

        print(
            "Summary: \(diff.onlyInLeft.count) left-only, \(diff.onlyInRight.count) right-only, \(diff.modified.count) modified, \(diff.common.count) unchanged"
        )
    }

    /// Prints the items that are not part of the comparison, each with the reason.
    private static func printSkipped(_ diff: DirectoryDifference) {
        guard !diff.skipped.isEmpty else {
            return
        }
        print("⚠ Skipped (\(diff.skipped.count)):")
        for path in diff.skipped.sorted() {
            print("  ! \(path): \(diff.skipReason(for: path))")
        }
        print()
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

        print("\(message): (\(files.count)):")
        if verbose {
            for file in files.sorted() {
                if let match = matches[file] {
                    print("\(prefix) \(file) (matched with: \(match))")
                } else {
                    print("\(prefix) \(file.arrow(to: newPaths[file]))")
                }
            }
        } else {
            print("  Use --verbose to see file list")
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
        print("Identical: \(identical)")
        print("Only in left: \(diff.onlyInLeft.count)")
        print("Only in right: \(diff.onlyInRight.count)")
        print("Modified: \(diff.modified.count)")
        print("Unchanged: \(diff.common.count)")
        print("Skipped: \(diff.skipped.count)")
        print(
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
