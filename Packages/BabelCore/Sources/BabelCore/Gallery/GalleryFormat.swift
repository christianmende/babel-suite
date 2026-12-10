import Foundation

/// Die beiden Bildformate der Galerie von Babel.
public enum GalleryFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    /// 52 × 52 Pixel, 8 Stufen je Kanal (3 Bit). Exhibit-ID mit 4056 Zeichen.
    case lowRes
    /// 512 × 512 Pixel, 256 Stufen je Kanal. Exhibit-ID als Hex-Text.
    case highRes

    public var id: String { rawValue }

    /// Kantenlänge in Pixeln.
    public var side: Int {
        switch self {
        case .lowRes: return 52
        case .highRes: return 512
        }
    }

    /// Stufen je Kanal.
    public var levels: Int {
        switch self {
        case .lowRes: return 8
        case .highRes: return 256
        }
    }

    public static let channels = 3

    /// Anzahl der Werte (Zeile, Spalte, Kanal).
    public var valueCount: Int { side * side * Self.channels }

    /// Verschiebung von Stufe auf 8-Bit-Anzeigewert.
    public var displayShift: Int { self == .lowRes ? 5 : 0 }

    public var displayName: String {
        switch self {
        case .lowRes: return "Low-Res 52 × 52"
        case .highRes: return "High-Res 512 × 512"
        }
    }
}

public enum GalleryError: Error, Equatable, CustomStringConvertible {
    case invalidID
    case wrongLength(expected: Int, actual: Int)
    case valueOutOfRange
    case tablesMissing
    case importFailed(String)
    case imageUnreadable

    public var description: String {
        switch self {
        case .invalidID: return "Diese Exhibit-ID enthält ungültige Zeichen."
        case let .wrongLength(expected, actual): return "Falsche Länge: erwartet \(expected), erhalten \(actual)."
        case .valueOutOfRange: return "Ein Wert liegt außerhalb der erlaubten Stufen."
        case .tablesMissing: return "Die Original-Tabellen sind noch nicht importiert."
        case let .importFailed(reason): return "Import fehlgeschlagen: \(reason)"
        case .imageUnreadable: return "Das Bild konnte nicht gelesen werden."
        }
    }
}

/// Umwandlung zwischen Index-Werten und Exhibit-IDs (Text).
public enum GalleryID {
    /// Alphabet der Low-Res-IDs, ein Zeichen kodiert zwei 3-Bit-Werte.
    public static let lowResAlphabet: [Character] =
        Array("-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz")

    private static let lowResLookup: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for (index, character) in lowResAlphabet.enumerated() { map[character] = UInt8(index) }
        return map
    }()

    private static let hexDigits: [Character] = Array("0123456789abcdef")

    /// Länge der ID in Zeichen.
    public static func length(for format: GalleryFormat) -> Int {
        format == .lowRes ? format.valueCount / 2 : format.valueCount * 2
    }

    public static func string(from index: [UInt8], format: GalleryFormat) -> String {
        precondition(index.count == format.valueCount)
        var result = ""
        switch format {
        case .lowRes:
            result.reserveCapacity(index.count / 2)
            for i in stride(from: 0, to: index.count, by: 2) {
                result.append(lowResAlphabet[Int(index[i] << 3 | index[i + 1])])
            }
        case .highRes:
            result.reserveCapacity(index.count * 2)
            for value in index {
                result.append(hexDigits[Int(value >> 4)])
                result.append(hexDigits[Int(value & 15)])
            }
        }
        return result
    }

    /// Liest eine ID. Akzeptiert auch eine komplette URL `…/s/<id>`.
    public static func index(from text: String, format: GalleryFormat) throws -> [UInt8] {
        var id = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = id.range(of: "/s/") { id = String(id[range.upperBound...]) }
        if let query = id.firstIndex(where: { $0 == "?" || $0 == "#" }) { id = String(id[..<query]) }
        let expected = length(for: format)
        guard id.count == expected else { throw GalleryError.wrongLength(expected: expected, actual: id.count) }

        var result = [UInt8]()
        result.reserveCapacity(format.valueCount)
        switch format {
        case .lowRes:
            for character in id {
                guard let code = lowResLookup[character] else { throw GalleryError.invalidID }
                result.append(code >> 3)
                result.append(code & 7)
            }
        case .highRes:
            var high: UInt8?
            for character in id.lowercased() {
                guard let digit = character.hexDigitValue else { throw GalleryError.invalidID }
                if let h = high {
                    result.append(h << 4 | UInt8(digit))
                    high = nil
                } else {
                    high = UInt8(digit)
                }
            }
        }
        return result
    }

    /// Erkennt das Format an der Länge der ID (oder URL).
    public static func detectFormat(of text: String) -> GalleryFormat? {
        var id = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = id.range(of: "/s/") { id = String(id[range.upperBound...]) }
        return GalleryFormat.allCases.first { length(for: $0) == id.count }
    }

    public static func url(for index: [UInt8]) -> URL? {
        guard index.count == GalleryFormat.lowRes.valueCount else { return nil }
        return URL(string: "https://galleryofbabel.com/s/" + string(from: index, format: .lowRes))
    }
}
