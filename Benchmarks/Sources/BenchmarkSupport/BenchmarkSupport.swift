import Benchmark

/// The metrics of all benchmarks: time, instructions, system calls, memory, and the retains and
/// releases of objects.
///
/// Each value is for one call of the measured function.
public let filesMetrics: [BenchmarkMetric] = [
    .wallClock,
    .cpuTotal,
    .throughput,
    .instructions,
    .syscalls,
    .mallocCountTotal,
    .mallocBytesCount,
    .memoryLeakedBytes,
    .objectAllocCount,
    .retainCount,
    .releaseCount,
]

/// The metrics that can cause `baseline check` to fail.
///
/// These counts are almost the same in each run of the same code. Times are not in this list,
/// because they depend on the load of the computer and on the disk cache.
public let checkedMetrics: [BenchmarkMetric] = [
    .mallocCountTotal,
    .objectAllocCount,
    .retainCount,
    .releaseCount,
]

/// The maximum change in the median of a checked metric, in percent.
///
/// `baseline check` reports a larger change.
public let checkedTolerance = 5.0

/// The metrics that can depend on the random seed of the hashes in Swift.
///
/// The seed is different in each process.
private let seededMetrics: [BenchmarkMetric] = [.retainCount, .releaseCount]

/// Returns the maximum change for each metric. Metrics that are not checked have none.
func filesThresholds(tolerance: Double, arcTolerance: Double)
    -> [BenchmarkMetric: BenchmarkThresholds]
{
    Dictionary(
        uniqueKeysWithValues: filesMetrics.map { metric in
            let thresholds =
                checkedMetrics.contains(metric)
                ? BenchmarkThresholds(
                    relative: [.p50: seededMetrics.contains(metric) ? arcTolerance : tolerance])
                : BenchmarkThresholds()
            return (metric, thresholds)
        }
    )
}

extension Benchmark.Configuration {
    /// Returns the configuration for a benchmark.
    ///
    /// - Parameters:
    ///   - tags: The tags of the benchmark.
    ///   - scaling: The number of calls in one sample. The benchmark must run them in a loop over
    ///     `benchmark.scaledIterations`. Use `.kilo` for calls that take microseconds or less, so
    ///     that the measurement itself has little effect. Use `.one` for calls that take about a
    ///     millisecond or more, such as most calls that read the disk.
    ///   - tolerance: The maximum change of the allocation counts, in percent.
    ///   - arcTolerance: The maximum change of the retain and release counts, in percent. Change it
    ///     only if these counts are different in each run of the same code.
    public static func files(
        _ tags: [String: String] = [:],
        scaling: BenchmarkScalingFactor = .one,
        tolerance: Double = checkedTolerance,
        arcTolerance: Double = checkedTolerance
    ) -> Self {
        .init(
            metrics: filesMetrics,
            tags: tags,
            warmupIterations: 5,
            scalingFactor: scaling,
            maxDuration: .seconds(1),
            maxIterations: 10_000,
            thresholds: filesThresholds(tolerance: tolerance, arcTolerance: arcTolerance)
        )
    }
}
