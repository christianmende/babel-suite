import Foundation

/// Einstellungen des Bibliotheks-Generators. Ein anderer Seed ergibt eine
/// komplett andere, aber genauso vollständige Bibliothek.
public struct LibraryConfiguration: Hashable, Codable, Sendable {
    /// Startwert für alle Schlüssel der Permutation.
    public var seed: UInt64
    /// Anzahl der affinen Runden (mindestens 1). Mehr Runden mischen stärker,
    /// kosten aber linear mehr Rechenzeit. Ab 2 hängt jedes Zeichen von jeder
    /// Stelle der Adresse ab.
    public var rounds: Int

    public init(seed: UInt64, rounds: Int = 3) {
        self.seed = seed
        self.rounds = max(1, rounds)
    }

    /// Standard-Bibliothek der Suite. Seed = ASCII "BABEL".
    public static let standard = LibraryConfiguration(seed: 0x42_41_42_45_4C, rounds: 3)
}

public enum LibrarySearchMode: String, CaseIterable, Codable, Sendable {
    /// Die Seite besteht genau aus dem Text, aufgefüllt mit Leerzeichen.
    case exactPage
    /// Der Text steht an zufälliger Stelle, umgeben von zufälligen Zeichen.
    case randomSurrounding

    public var displayName: String {
        switch self {
        case .exactPage: return "Nur dieser Text (Rest Leerzeichen)"
        case .randomSurrounding: return "Text inmitten zufälliger Zeichen"
        }
    }
}

public struct LibrarySearchResult: Hashable, Sendable {
    public var address: LibraryAddress
    public var page: String
    /// Zeichenpositionen des gefundenen Textes auf der Seite.
    public var matchRange: Range<Int>
    /// Der Text in der Form, in der er gesucht wurde (normalisiert).
    public var normalizedQuery: String
}

/// Die Bibliothek von Babel als umkehrbare Abbildung zwischen Adressen und Seiten.
///
/// Jede Adresse wird zu einer Zahl N = Hexagon · 262 400 + Seitenindex im Hexagon.
/// Eine geheime, aus dem Seed abgeleitete Bijektion P auf ℤ/29^3200 macht daraus
/// den Seiteninhalt. Weil P umkehrbar ist, findet die Suche zu jedem Text genau
/// eine Adresse, und jede mögliche Seite kommt genau einmal vor.
///
/// P besteht aus `rounds` Runden x ↦ a·x + c (mod 29^3200), zwischen denen die
/// Ziffernfolge umgedreht wird. Die Multiplikation verteilt niedrige Stellen nach
/// oben, das Umdrehen sorgt dafür, dass auch hohe Stellen alles beeinflussen.
public final class LibraryGenerator: Sendable {
    struct RoundKey: Sendable {
        let multiplier: BabelNumber
        let inverseMultiplier: BabelNumber
        let increment: BabelNumber
    }

    public let configuration: LibraryConfiguration
    let pageKeys: [RoundKey]
    let titleKeys: [RoundKey]

    public init(configuration: LibraryConfiguration = .standard) {
        self.configuration = configuration
        pageKeys = Self.makeKeys(seed: configuration.seed, rounds: configuration.rounds)
        titleKeys = Self.makeKeys(seed: configuration.seed ^ 0x7469_746C_6573, rounds: configuration.rounds) // "titles"
    }

    private static func makeKeys(seed: UInt64, rounds: Int) -> [RoundKey] {
        var rng = SplitMix64(seed: seed)
        return (0..<rounds).map { _ in
            var a = BabelNumber.random(using: &rng)
            if a.limbs[0] % 29 == 0 { a.limbs[0] += 1 } // nicht durch 29 teilbar ⇒ invertierbar
            let c = BabelNumber.random(using: &rng)
            guard let inverse = a.multiplicativeInverse else {
                preconditionFailure("Multiplikator nicht invertierbar – darf nicht passieren.")
            }
            return RoundKey(multiplier: a, inverseMultiplier: inverse, increment: c)
        }
    }

    // MARK: - Die Permutation

    static func permute(_ value: BabelNumber, keys: [RoundKey]) -> BabelNumber {
        var x = value
        for (index, key) in keys.enumerated() {
            x = key.multiplier * x + key.increment
            if index < keys.count - 1 { x = x.reversingDigits() }
        }
        return x
    }

    static func unpermute(_ value: BabelNumber, keys: [RoundKey]) -> BabelNumber {
        var x = value
        for (index, key) in keys.enumerated().reversed() {
            if index < keys.count - 1 { x = x.reversingDigits() }
            x = key.inverseMultiplier * (x - key.increment)
        }
        return x
    }

    // MARK: - Adressen ↔ Zahlen

    /// Wandelt den Hexagon-Namen in eine Zahl. Wirft, wenn er zu groß ist.
    static func hexagonNumber(_ hexagon: String) throws -> BabelNumber {
        var number = BabelNumber()
        for character in hexagon.lowercased() {
            guard let digit = LibraryGeometry.hexagonIndex[character] else { throw LibraryError.invalidHexagon }
            guard number.multiply(bySmall: 36), number.add(small: digit) else { throw LibraryError.hexagonOutOfRange }
        }
        return number
    }

    static func hexagonName(_ number: BabelNumber) -> String {
        var n = number
        if n.isZero { return "0" }
        let chunkBase: UInt64 = 60_466_176 // 36^5
        var chunks: [UInt64] = []
        while !n.isZero { chunks.append(n.divide(bySmall: chunkBase)) }
        var result = ""
        for (index, chunk) in chunks.reversed().enumerated() {
            var digits: [Character] = []
            var value = chunk
            for _ in 0..<5 {
                digits.append(LibraryGeometry.hexagonAlphabet[Int(value % 36)])
                value /= 36
            }
            var text = String(digits.reversed())
            if index == 0 { text = String(text.drop(while: { $0 == "0" })) }
            result += text
        }
        return result
    }

    /// Ortsnummer N einer Adresse.
    public func locationNumber(of address: LibraryAddress) throws -> BabelNumber {
        if let error = address.validate() { throw error }
        var n = try Self.hexagonNumber(address.hexagon)
        guard n.multiply(bySmall: UInt64(LibraryGeometry.pagesPerHexagon)),
              n.add(small: UInt64(address.pageIndex))
        else { throw LibraryError.hexagonOutOfRange }
        return n
    }

    /// Adresse zu einer Ortsnummer N. Jede Zahl im Ring ist eine gültige Adresse.
    public func address(ofLocation number: BabelNumber) -> LibraryAddress {
        var n = number
        let pageIndex = Int(n.divide(bySmall: UInt64(LibraryGeometry.pagesPerHexagon)))
        return LibraryAddress(hexagon: Self.hexagonName(n), pageIndex: pageIndex)
    }

    // MARK: - Lesen

    /// Inhalt der Seite: 3200 Zeichen, zeilenweise 40 × 80.
    public func page(at address: LibraryAddress) throws -> String {
        let n = try locationNumber(of: address)
        return LibraryText.string(from: Self.permute(n, keys: pageKeys).digits)
    }

    /// Titel des Bandes (25 Zeichen). Hängt nur von Hexagon, Wand, Regal und Band ab.
    public func title(at address: LibraryAddress) throws -> String {
        if let error = address.validate() { throw error }
        var t = try Self.hexagonNumber(address.hexagon)
        guard t.multiply(bySmall: UInt64(LibraryGeometry.volumesPerHexagon)),
              t.add(small: UInt64(address.volumeIndex))
        else { throw LibraryError.hexagonOutOfRange }
        let digits = Self.permute(t, keys: titleKeys).digits
        return LibraryText.string(from: digits.prefix(LibraryGeometry.titleLength))
    }

    // MARK: - Navigieren

    public func randomAddress<G: RandomNumberGenerator>(using generator: inout G) -> LibraryAddress {
        address(ofLocation: .random(using: &generator))
    }

    public func randomAddress() -> LibraryAddress {
        var rng = SystemRandomNumberGenerator()
        return randomAddress(using: &rng)
    }

    /// Nächste Seite; am Ende eines Bandes geht es im nächsten Band weiter,
    /// am Ende der Bibliothek wieder bei der ersten Seite.
    public func address(after address: LibraryAddress) throws -> LibraryAddress {
        self.address(ofLocation: try locationNumber(of: address) + .one)
    }

    public func address(before address: LibraryAddress) throws -> LibraryAddress {
        self.address(ofLocation: try locationNumber(of: address) - .one)
    }

    // MARK: - Suchen

    /// Findet die eine Seite, deren Inhalt genau `pageText` ist (wird normalisiert
    /// und mit Leerzeichen aufgefüllt).
    public func address(ofPage pageText: String) throws -> LibraryAddress {
        var rng = SystemRandomNumberGenerator()
        return try search(pageText, mode: .exactPage, using: &rng).address
    }

    public func search(_ text: String, mode: LibrarySearchMode) throws -> LibrarySearchResult {
        var rng = SystemRandomNumberGenerator()
        return try search(text, mode: mode, using: &rng)
    }

    public func search<G: RandomNumberGenerator>(
        _ text: String, mode: LibrarySearchMode, using generator: inout G
    ) throws -> LibrarySearchResult {
        let normalized = LibraryText.normalize(text)
        let query = LibraryText.digits(of: normalized)
        let length = LibraryGeometry.pageLength
        guard query.count <= length else { throw LibraryError.textTooLong(maximum: length) }

        var digits: [UInt8]
        let offset: Int
        switch mode {
        case .exactPage:
            digits = [UInt8](repeating: LibraryGeometry.alphabetIndex[" "]!, count: length)
            offset = 0
        case .randomSurrounding:
            digits = (0..<length).map { _ in UInt8.random(in: 0..<29, using: &generator) }
            offset = Int.random(in: 0...(length - query.count), using: &generator)
        }
        digits.replaceSubrange(offset..<(offset + query.count), with: query)

        let page = BabelNumber(digits: digits)
        let location = Self.unpermute(page, keys: pageKeys)
        return LibrarySearchResult(
            address: address(ofLocation: location),
            page: LibraryText.string(from: digits),
            matchRange: offset..<(offset + query.count),
            normalizedQuery: normalized
        )
    }

    /// Sucht einen Band mit genau diesem Titel (wird auf 25 Zeichen mit Leerzeichen
    /// aufgefüllt). Nur etwa jeder 205. Versuch landet innerhalb der Bibliothek,
    /// deshalb wird mit neuem Zufall wiederholt.
    public func searchTitle<G: RandomNumberGenerator>(
        _ title: String, maximumAttempts: Int = 5000, using generator: inout G
    ) throws -> LibraryAddress {
        let normalized = LibraryText.normalize(title)
        var query = LibraryText.digits(of: normalized)
        guard query.count <= LibraryGeometry.titleLength else {
            throw LibraryError.textTooLong(maximum: LibraryGeometry.titleLength)
        }
        query += [UInt8](repeating: LibraryGeometry.alphabetIndex[" "]!, count: LibraryGeometry.titleLength - query.count)

        for _ in 0..<maximumAttempts {
            var digits = (0..<LibraryGeometry.pageLength).map { _ in UInt8.random(in: 0..<29, using: &generator) }
            digits.replaceSubrange(0..<query.count, with: query)
            var t = Self.unpermute(BabelNumber(digits: digits), keys: titleKeys)
            let volumeIndex = Int(t.divide(bySmall: UInt64(LibraryGeometry.volumesPerHexagon)))
            // Liegt der letzte Ort dieses Bandes noch im Ring?
            var check = t
            guard check.multiply(bySmall: UInt64(LibraryGeometry.pagesPerHexagon)),
                  check.add(small: UInt64(volumeIndex * LibraryGeometry.pagesPerVolume + LibraryGeometry.pagesPerVolume - 1))
            else { continue }
            return LibraryAddress(hexagon: Self.hexagonName(t), pageIndex: volumeIndex * LibraryGeometry.pagesPerVolume)
        }
        throw LibraryError.titleNotFound
    }

    public func searchTitle(_ title: String) throws -> LibraryAddress {
        var rng = SystemRandomNumberGenerator()
        return try searchTitle(title, using: &rng)
    }
}
