import Foundation

/// Der Aufbau der Bibliothek, wie bei libraryofbabel.info.
public enum LibraryGeometry {
    public static let walls = 4
    public static let shelvesPerWall = 5
    public static let volumesPerShelf = 32
    public static let pagesPerVolume = 410
    public static let linesPerPage = 40
    public static let charactersPerLine = 80
    public static let pageLength = linesPerPage * charactersPerLine // 3200
    public static let titleLength = 25

    /// Seiten pro Hexagon: 4 × 5 × 32 × 410 = 262 400.
    public static let pagesPerHexagon = walls * shelvesPerWall * volumesPerShelf * pagesPerVolume
    /// Bände pro Hexagon: 4 × 5 × 32 = 640.
    public static let volumesPerHexagon = walls * shelvesPerWall * volumesPerShelf

    /// Die 29 Zeichen: 26 Kleinbuchstaben, Leerzeichen, Komma, Punkt.
    public static let alphabet: [Character] = Array("abcdefghijklmnopqrstuvwxyz ,.")
    /// Ziffern der Hexagon-Namen (Basis 36).
    public static let hexagonAlphabet: [Character] = Array("0123456789abcdefghijklmnopqrstuvwxyz")

    static let alphabetIndex: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for (index, character) in alphabet.enumerated() { map[character] = UInt8(index) }
        return map
    }()

    static let hexagonIndex: [Character: UInt64] = {
        var map: [Character: UInt64] = [:]
        for (index, character) in hexagonAlphabet.enumerated() { map[character] = UInt64(index) }
        return map
    }()
}

/// Bringt beliebigen Text in das 29-Zeichen-Alphabet der Bibliothek.
public enum LibraryText {
    /// Kleinbuchstaben, Umlaute werden ausgeschrieben (ä → ae, ß → ss),
    /// Zeilenumbrüche und Tabs werden zu Leerzeichen, alles andere fällt weg.
    public static func normalize(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text.lowercased() {
            switch character {
            case "ä": result += "ae"
            case "ö": result += "oe"
            case "ü": result += "ue"
            case "ß": result += "ss"
            case "\n", "\r", "\t", "\r\n": result.append(" ")
            default:
                if LibraryGeometry.alphabetIndex[character] != nil {
                    result.append(character)
                } else if let folded = character.unicodeScalars.first.map({ String($0) })?
                    .applyingTransform(.stripDiacritics, reverse: false)?.first,
                    LibraryGeometry.alphabetIndex[folded] != nil {
                    result.append(folded) // é → e, ç → c usw.
                }
            }
        }
        return result
    }

    /// Ziffern zur Basis 29 für bereits normalisierten Text.
    static func digits(of normalized: String) -> [UInt8] {
        normalized.map { LibraryGeometry.alphabetIndex[$0]! }
    }

    static func string(from digits: some Sequence<UInt8>) -> String {
        String(digits.map { LibraryGeometry.alphabet[Int($0)] })
    }

    /// Teilt eine Seite in ihre 40 Zeilen zu je 80 Zeichen.
    public static func lines(of page: String) -> [String] {
        let characters = Array(page)
        return stride(from: 0, to: characters.count, by: LibraryGeometry.charactersPerLine).map {
            String(characters[$0..<min($0 + LibraryGeometry.charactersPerLine, characters.count)])
        }
    }
}
