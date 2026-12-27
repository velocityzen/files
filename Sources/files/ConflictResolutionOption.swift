import ArgumentParser
import FilesKit

extension Files {
    /// The values of the option `--conflict-resolution`.
    enum ConflictResolutionOption: String, ExpressibleByArgument, CaseIterable {
        case newest
        case source
        case destination
        case skip

        /// Creates a value from its name. `left` means `source`, and `right` means `destination`.
        init?(argument: String) {
            switch argument {
                case "left": self = .source
                case "right": self = .destination
                default: self.init(rawValue: argument)
            }
        }

        /// The rule for the sync.
        var resolution: ConflictResolution {
            switch self {
                case .newest: return .keepNewest
                case .source: return .keepLeft
                case .destination: return .keepRight
                case .skip: return .skip
            }
        }
    }
}
