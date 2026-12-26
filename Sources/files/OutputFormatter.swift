import ArgumentParser
import FilesKit
import Foundation

enum OutputFormat: String, ExpressibleByArgument, CaseIterable {
    case text
    case json
    case summary
}

enum OutputFormatter {
    // MARK: - Diagnostics

    /// Prints a status line to stderr so stdout carries only the results (e.g. JSON)
    static func printDiagnostic(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }

    // MARK: - Config Printing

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

        // A `.files` in the source can be of another program, with any number of lines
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

    static func printError(_ error: any Error) {
        printDiagnostic("Error: \(error.localizedDescription)")
    }

    // MARK: - Sync Results Printing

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
        let skipped = results.operations.filter { $0.type == .skip }

        // Skipped files always show, since sync did not do what their mode asks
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
            // A skipped file is not a success
            print(
                "Summary: \(results.succeeded - skipped.count) succeeded, \(results.failed) failed"
            )
        }

        // In a dry run, failures are comparison or planning errors and must still show
        if !failedOperations.isEmpty {
            print()
            print("❌ Failed Operations (\(failedOperations.count)):")
            for (operation, error) in failedOperations {
                print("  ✗ \(operation.pathDescription)")
                // The comparison is of no one file, and has its error in the place of a path
                if operation.type != .compare {
                    print("    Error: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Operations that touch files, without `.compare` entries that only carry an error and
    /// `.skip` entries for files left alone
    private static func fileOperations(_ results: [OperationResult]) -> [FileOperation] {
        results.operations.filter { $0.type != .compare && $0.type != .skip }
    }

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
        print("Skipped: \(results.operations.filter { $0.type == .skip }.count)")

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
            print("✓ Directories are identical")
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

    /// Items left out of the comparison always show, since they were not compared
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
                "identical": diff.onlyInLeft.isEmpty && diff.onlyInRight.isEmpty
                    && diff.modified.isEmpty,
            ],
        ]

        printJSON(result)
    }

    private static func printDifferenceSummaryFormat(diff: DirectoryDifference) {
        let identical =
            diff.onlyInLeft.isEmpty && diff.onlyInRight.isEmpty && diff.modified.isEmpty
        print("Identical: \(identical ? "yes" : "no")")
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

    /// - Parameter object: A dictionary or an array
    static func printJSON(_ object: Any) {
        if let jsonData = try? JSONSerialization.data(
            withJSONObject: object, options: .prettyPrinted),
            let jsonString = String(data: jsonData, encoding: .utf8)
        {
            print(jsonString)
        }
    }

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
