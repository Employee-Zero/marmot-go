// Modified by Marmot Go contributors from Omni 0.24.3.
import Foundation

/// The decision model from its GitHub release (DecisionModelCatalog), every file checked against the
/// manifest's SHA-256 before it takes its place.
public final class DecisionModelDownloader: ReleaseDownloader, @unchecked Sendable {
    public func download(to destination: URL, onProgress: @escaping @Sendable (Progress) -> Void) async throws {
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try expect(0, at: destination, onProgress: { _ in })
        let file = DecisionModelCatalog.manifestFile
        try await pinned(file, from: DecisionModelCatalog.assetURL(file), into: destination)
        try await downloadFiles(to: destination, onProgress: onProgress)
    }

    func downloadFiles(to destination: URL, onProgress: @escaping @Sendable (Progress) -> Void) async throws {
        let manifest = try DecisionModelCatalog.manifest(at: destination)
        try expect(Int64(manifest.bytes), missing: Int64(manifest.bytes) - Self.there(manifest, in: destination), at: destination, onProgress: onProgress)
        for file in manifest.files {
            try await fetch(file.name, from: [DecisionModelCatalog.assetURL(file.name)], bytes: Int64(file.bytes), into: destination,
                            complete: { $0 == file.bytes }, check: { url in
                guard try Self.sha256(url) == file.sha256 else { throw OmniError.model("\(file.name) arrived damaged; try again") }
            })
        }
    }

    private static func there(_ m: DecisionModelCatalog.Manifest, in dir: URL) -> Int64 {
        m.files.reduce(0) { $0 + min(Int64($1.bytes), bytesThere($1.name, in: dir)) }
    }

    /// What an earlier attempt left to go on from; 0 once the model is whole.
    public static func begun() -> Int64 {
        guard let dir = DecisionModelCatalog.installDir, !DecisionModelCatalog.isInstalled(at: dir),
              let m = try? DecisionModelCatalog.manifest(at: dir) else { return 0 }
        return there(m, in: dir)
    }
}
