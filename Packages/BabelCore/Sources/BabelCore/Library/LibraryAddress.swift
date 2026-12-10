import Foundation

/// Ein Ort in der Bibliothek: Hexagon, Wand, Regal, Band und Seite.
///
/// Textform wie auf libraryofbabel.info: `<hexagon>-w<wand>-s<regal>-v<band>:<seite>`,
/// zum Beispiel `1a2b3c-w2-s4-v17:203`.
public struct LibraryAddress: Hashable, Codable, Sendable, CustomStringConvertible {
    /// Name des Hexagons zur Basis 36 (0–9, a–z), ohne führende Nullen.
    public var hexagon: String
    /// 1…4
    public var wall: Int
    /// 1…5
    public var shelf: Int
    /// 1…32
    public var volume: Int
    /// 1…410
    public var page: Int

    public init(hexagon: String, wall: Int, shelf: Int, volume: Int, page: Int) {
        self.hexagon = hexagon
        self.wall = wall
        self.shelf = shelf
        self.volume = volume
        self.page = page
    }

    public var description: String {
        "\(hexagon)-w\(wall)-s\(shelf)-v\(volume):\(page)"
    }

    /// Gekürzte Form zur Anzeige, z. B. `3f9a…b21c-w1-s2-v3:4`.
    public func shortDescription(keep: Int = 8) -> String {
        let hex = hexagon.count > keep * 2 + 1
            ? "\(hexagon.prefix(keep))…\(hexagon.suffix(keep))"
            : hexagon
        return "\(hex)-w\(wall)-s\(shelf)-v\(volume):\(page)"
    }

    /// Liest die Textform. Akzeptiert auch `v01` und Leerzeichen am Rand.
    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = trimmed.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 4,
              parts[1].hasPrefix("w"), parts[2].hasPrefix("s"), parts[3].hasPrefix("v")
        else { return nil }
        let volumeAndPage = parts[3].dropFirst().split(separator: ":")
        guard volumeAndPage.count == 2,
              let wall = Int(parts[1].dropFirst()),
              let shelf = Int(parts[2].dropFirst()),
              let volume = Int(volumeAndPage[0]),
              let page = Int(volumeAndPage[1])
        else { return nil }
        self.init(hexagon: String(parts[0]), wall: wall, shelf: shelf, volume: volume, page: page)
        guard validate() == nil else { return nil }
    }

    /// Prüft die Wertebereiche (nicht, ob das Hexagon existiert).
    public func validate() -> LibraryError? {
        if hexagon.isEmpty || !hexagon.allSatisfy({ LibraryGeometry.hexagonIndex[$0] != nil }) {
            return .invalidHexagon
        }
        if !(1...LibraryGeometry.walls).contains(wall) { return .outOfRange("Wand", 1...LibraryGeometry.walls) }
        if !(1...LibraryGeometry.shelvesPerWall).contains(shelf) { return .outOfRange("Regal", 1...LibraryGeometry.shelvesPerWall) }
        if !(1...LibraryGeometry.volumesPerShelf).contains(volume) { return .outOfRange("Band", 1...LibraryGeometry.volumesPerShelf) }
        if !(1...LibraryGeometry.pagesPerVolume).contains(page) { return .outOfRange("Seite", 1...LibraryGeometry.pagesPerVolume) }
        return nil
    }

    /// Laufende Nummer des Bandes im Hexagon, 0…639.
    var volumeIndex: Int {
        ((wall - 1) * LibraryGeometry.shelvesPerWall + (shelf - 1)) * LibraryGeometry.volumesPerShelf + (volume - 1)
    }

    /// Laufende Nummer der Seite im Hexagon, 0…262 399.
    var pageIndex: Int {
        volumeIndex * LibraryGeometry.pagesPerVolume + (page - 1)
    }

    init(hexagon: String, pageIndex: Int) {
        var rest = pageIndex
        let page = rest % LibraryGeometry.pagesPerVolume + 1
        rest /= LibraryGeometry.pagesPerVolume
        let volume = rest % LibraryGeometry.volumesPerShelf + 1
        rest /= LibraryGeometry.volumesPerShelf
        let shelf = rest % LibraryGeometry.shelvesPerWall + 1
        rest /= LibraryGeometry.shelvesPerWall
        self.init(hexagon: hexagon, wall: rest + 1, shelf: shelf, volume: volume, page: page)
    }
}

public enum LibraryError: Error, Equatable, CustomStringConvertible {
    case invalidHexagon
    case hexagonOutOfRange
    case outOfRange(String, ClosedRange<Int>)
    case textTooLong(maximum: Int)
    case titleNotFound

    public var description: String {
        switch self {
        case .invalidHexagon: return "Der Hexagon-Name darf nur 0–9 und a–z enthalten."
        case .hexagonOutOfRange: return "Dieses Hexagon liegt außerhalb der Bibliothek."
        case let .outOfRange(name, range): return "\(name) muss zwischen \(range.lowerBound) und \(range.upperBound) liegen."
        case let .textTooLong(maximum): return "Der Text ist zu lang (höchstens \(maximum) Zeichen)."
        case .titleNotFound: return "Für diesen Titel wurde in vertretbarer Zeit kein Band gefunden."
        }
    }
}
