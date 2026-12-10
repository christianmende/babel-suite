import Foundation

/// Permutationstabellen für ein Format: zu jedem Schlüssel k eine Permutation
/// `F[k]` der Stufen 0..<n und ihre Inverse `I[k]`.
///
/// Flach gespeichert: Eintrag `(k − minKey) · n + v`.
public struct GalleryTables: Sendable, Equatable {
    public let levels: Int
    public let minKey: Int
    public let keyCount: Int
    public private(set) var forward: [UInt8]
    public private(set) var inverse: [UInt8]

    public var maxKey: Int { minKey + keyCount - 1 }

    /// Größter Schlüssel, den encode/decode brauchen kann: 4n − 3.
    public static func requiredMaxKey(levels n: Int) -> Int { 4 * n - 3 }

    public init(levels: Int, minKey: Int, forward: [[UInt8]]) throws {
        self.levels = levels
        self.minKey = minKey
        keyCount = forward.count
        self.forward = []
        inverse = [UInt8](repeating: 0, count: forward.count * levels)
        self.forward.reserveCapacity(forward.count * levels)
        for (k, permutation) in forward.enumerated() {
            guard permutation.count == levels else {
                throw GalleryError.wrongLength(expected: levels, actual: permutation.count)
            }
            var seen = [Bool](repeating: false, count: levels)
            for (v, image) in permutation.enumerated() {
                guard Int(image) < levels, !seen[Int(image)] else { throw GalleryError.valueOutOfRange }
                seen[Int(image)] = true
                inverse[k * levels + Int(image)] = UInt8(v)
            }
            self.forward += permutation
        }
        guard minKey <= -1, maxKey >= Self.requiredMaxKey(levels: levels) else {
            throw GalleryError.importFailed("Schlüsselbereich \(minKey)…\(maxKey) reicht nicht.")
        }
    }

    /// Eigene Tabellen: Fisher-Yates mit `SplitMix64(seed ^ n)`, Schlüssel −1…4n.
    public static func generated(seed: UInt64, levels n: Int) -> GalleryTables {
        var rng = SplitMix64(seed: seed ^ UInt64(n))
        let keys = Array(-1...(4 * n))
        let permutations: [[UInt8]] = keys.map { _ in
            var p = (0..<n).map { UInt8($0) }
            for i in stride(from: n - 1, to: 0, by: -1) {
                let j = Int(rng.next() % UInt64(i + 1))
                p.swapAt(i, j)
            }
            return p
        }
        // Kann nicht fehlschlagen: alles echte Permutationen im vollen Bereich.
        return try! GalleryTables(levels: n, minKey: -1, forward: permutations)
    }

    /// Dieselben Tabellen mit vertauschten Rollen von Vorwärts und Invers.
    public var swapped: GalleryTables {
        var copy = self
        copy.forward = inverse
        copy.inverse = forward
        return copy
    }

    /// Die Vorwärts-Permutationen als verschachtelte Arrays (für JSON).
    public var forwardPermutations: [[UInt8]] {
        (0..<keyCount).map { Array(forward[($0 * levels)..<(($0 + 1) * levels)]) }
    }
}

/// Woher die Tabellen der Galerie kommen.
public enum GalleryTableSource: Hashable, Codable, Sendable {
    /// Eigene, aus einem Seed erzeugte Tabellen (Teil des Repos).
    case seeded(UInt64)
    /// Die lokal importierten Original-Tabellen von galleryofbabel.com.
    case original

    /// Standard-Seed der Suite: ASCII "GALERIE".
    public static let standardSeed: UInt64 = 0x47_41_4C_45_52_49_45
    public static let standard = GalleryTableSource.seeded(standardSeed)

    public var displayName: String {
        switch self {
        case let .seeded(seed): return "Eigene Tabellen (Seed \(String(seed, radix: 16)))"
        case .original: return "Original von galleryofbabel.com"
        }
    }
}

/// Tabellen für beide Formate.
public struct GalleryTableSet: Sendable, Equatable {
    public var lowRes: GalleryTables
    public var highRes: GalleryTables

    public init(lowRes: GalleryTables, highRes: GalleryTables) {
        self.lowRes = lowRes
        self.highRes = highRes
    }

    public func tables(for format: GalleryFormat) -> GalleryTables {
        format == .lowRes ? lowRes : highRes
    }

    public static func seeded(_ seed: UInt64) -> GalleryTableSet {
        GalleryTableSet(
            lowRes: .generated(seed: seed, levels: GalleryFormat.lowRes.levels),
            highRes: .generated(seed: seed, levels: GalleryFormat.highRes.levels)
        )
    }

    /// Lädt die Tabellen für eine Quelle. Für `.original` aus Application Support.
    public static func load(_ source: GalleryTableSource) throws -> GalleryTableSet {
        switch source {
        case let .seeded(seed): return seeded(seed)
        case .original: return try GalleryTableStore.loadOriginal()
        }
    }
}

/// Ablage der importierten Original-Tabellen. Liegt nur lokal, nie im Repo.
public enum GalleryTableStore {
    public static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("BabelSuite", isDirectory: true)
    }

    public static var originalTablesURL: URL {
        directory.appendingPathComponent("gallery-original-tables.json")
    }

    public static var hasOriginalTables: Bool {
        FileManager.default.fileExists(atPath: originalTablesURL.path)
    }

    struct StoredTables: Codable {
        var minKey: Int
        var forward: [[UInt8]]
    }

    struct StoredFile: Codable {
        var version: Int
        var source: String
        var importedAt: Date
        var lowRes: StoredTables
        var highRes: StoredTables
    }

    public static func saveOriginal(_ set: GalleryTableSet, sourceDescription: String, to url: URL? = nil) throws {
        let target = url ?? originalTablesURL
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let file = StoredFile(
            version: 1, source: sourceDescription, importedAt: Date(),
            lowRes: StoredTables(minKey: set.lowRes.minKey, forward: set.lowRes.forwardPermutations),
            highRes: StoredTables(minKey: set.highRes.minKey, forward: set.highRes.forwardPermutations)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(file).write(to: target, options: .atomic)
    }

    public static func loadOriginal(from url: URL? = nil) throws -> GalleryTableSet {
        let source = url ?? originalTablesURL
        guard let data = try? Data(contentsOf: source) else { throw GalleryError.tablesMissing }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(StoredFile.self, from: data)
        return GalleryTableSet(
            lowRes: try GalleryTables(levels: 8, minKey: file.lowRes.minKey, forward: file.lowRes.forward),
            highRes: try GalleryTables(levels: 256, minKey: file.highRes.minKey, forward: file.highRes.forward)
        )
    }
}
