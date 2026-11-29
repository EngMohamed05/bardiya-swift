import Foundation

/// Locates the shared contract corpus.
///
/// The corpus lives at `sdk/contract` in the monorepo and at `contract` in the
/// public split repository, so the tests walk up from their own directory
/// instead of counting levels.
enum ContractCorpus {
    static let root: URL? = {
        var directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while directory.pathComponents.count > 1 {
            let candidate = directory.appendingPathComponent("contract")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            directory.deleteLastPathComponent()
        }
        return nil
    }()

    static func fixture(_ name: String) -> URL? {
        root?.appendingPathComponent("fixtures").appendingPathComponent(name)
    }

    static var baseline: URL? {
        root?.appendingPathComponent("baseline").appendingPathComponent("operations.json")
    }
}
