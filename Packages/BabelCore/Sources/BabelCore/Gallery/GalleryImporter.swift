import Foundation
import CryptoKit

/// Holt die Original-Tabellen von galleryofbabel.com und legt sie lokal ab.
///
/// Das Skript der Seite wird nur als Text gelesen und nach Objektliteralen der Form
/// `{0:[…],1:[…],…,"-1":[…]}` durchsucht, nie ausgeführt.
public enum GalleryImporter {
    public static let siteURL = URL(string: "https://galleryofbabel.com/")!

    /// SHA-256 der Testvektoren aus dem Bauplan (Index ganz 0 → Bild).
    public static let zeroIndexImageSHA: [GalleryFormat: String] = [
        .lowRes: "760969e79bb8263b42e0f57577ebf401a368740239c15e610dd31ac1be9ac0e6",
        .highRes: "ee157274d0475b6353bd03453bc295b63f5ba492aeb2e81f55e2dcc5cf590fb5",
    ]

    public static func sha256(_ values: [UInt8]) -> String {
        SHA256.hash(data: Data(values)).map { String(format: "%02x", $0) }.joined()
    }

    /// Lädt die Seite, findet das Skript, liest die Tabellen, prüft sie per
    /// Testvektor und speichert sie in Application Support.
    @discardableResult
    public static func importOriginalTables(
        session: URLSession = .shared,
        progress: (@Sendable (String) -> Void)? = nil
    ) async throws -> URL {
        progress?("Lade \(siteURL.absoluteString) …")
        let html = try await text(at: siteURL, session: session)
        guard let path = scriptPath(inHTML: html), let scriptURL = URL(string: path, relativeTo: siteURL) else {
            throw GalleryError.importFailed("Kein Skript /assets/index-*.js auf der Seite gefunden.")
        }
        progress?("Lade Skript \(scriptURL.absoluteURL.lastPathComponent) …")
        let script = try await text(at: scriptURL.absoluteURL, session: session)
        progress?("Suche Tabellen im Skript (\(script.utf8.count / 1024) KB) …")
        let set = try tableSet(fromScript: script)
        try GalleryTableStore.saveOriginal(set, sourceDescription: scriptURL.absoluteString)
        progress?("Gespeichert unter \(GalleryTableStore.originalTablesURL.path)")
        return GalleryTableStore.originalTablesURL
    }

    private static func text(at url: URL, session: URLSession) async throws -> String {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw GalleryError.importFailed("HTTP \(http.statusCode) für \(url.absoluteString)")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw GalleryError.importFailed("Antwort ist kein UTF-8-Text.")
        }
        return text
    }

    /// Pfad des Haupt-Skripts im HTML, z. B. `/assets/index-AbC123.js`.
    public static func scriptPath(inHTML html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"/assets/index-[A-Za-z0-9_\-]+\.js"#) else { return nil }
        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: range), let r = Range(match.range, in: html) else { return nil }
        return String(html[r])
    }

    /// Baut aus dem Skripttext die Tabellen beider Formate und entscheidet per
    /// Testvektor, welches Objekt die Vorwärts-Tabelle ist.
    public static func tableSet(fromScript script: String) throws -> GalleryTableSet {
        let objects = tableObjects(in: script)
        func tables(for format: GalleryFormat) throws -> GalleryTables {
            let candidates = objects.filter { $0.first?.value.count == format.levels }
            guard candidates.count >= 2 else {
                throw GalleryError.importFailed("Für \(format.levels) Stufen \(candidates.count) statt 2 Tabellen gefunden.")
            }
            let object = candidates[0]
            let minKey = object.keys.min()!
            let maxKey = object.keys.max()!
            guard object.count == maxKey - minKey + 1 else {
                throw GalleryError.importFailed("Schlüssel nicht lückenlos.")
            }
            let permutations = (minKey...maxKey).map { key in object[key]!.map { UInt8($0) } }
            let first = try GalleryTables(levels: format.levels, minKey: minKey, forward: permutations)
            // Das zweite Objekt muss die Inverse des ersten sein.
            let second = candidates[1]
            for (key, permutation) in second {
                guard let forward = object[key] else { continue }
                for (v, image) in permutation.enumerated() where forward[image] != v {
                    throw GalleryError.importFailed("Zweite Tabelle ist nicht die Inverse der ersten.")
                }
            }
            let expected = zeroIndexImageSHA[format]!
            let zero = [UInt8](repeating: 0, count: format.valueCount)
            for candidate in [first, first.swapped] {
                let image = try GalleryGenerator(format: format, tables: candidate).decode(index: zero)
                if sha256(image) == expected { return candidate }
            }
            throw GalleryError.importFailed("Testvektor für \(format.displayName) passt nicht.")
        }
        return GalleryTableSet(lowRes: try tables(for: .lowRes), highRes: try tables(for: .highRes))
    }

    /// Alle Objektliterale `{schlüssel:[zahlen],…}` mit ganzzahligen Schlüsseln,
    /// in der Reihenfolge, in der sie im Skript stehen.
    public static func tableObjects(in script: String) -> [[Int: [Int]]] {
        let bytes = Array(script.utf8)
        var result: [[Int: [Int]]] = []
        var i = 0
        while i < bytes.count {
            if bytes[i] == UInt8(ascii: "{"), let (object, end) = parseObject(bytes, at: i), object.count >= 8 {
                result.append(object)
                i = end
            } else {
                i += 1
            }
        }
        return result
    }

    private static func parseObject(_ b: [UInt8], at start: Int) -> ([Int: [Int]], Int)? {
        var i = start + 1
        var object: [Int: [Int]] = [:]
        var length: Int?
        func skipSpace() { while i < b.count, b[i] == 32 || b[i] == 10 || b[i] == 13 || b[i] == 9 { i += 1 } }
        func parseInt() -> Int? {
            var negative = false
            if i < b.count, b[i] == UInt8(ascii: "-") { negative = true; i += 1 }
            var value = 0
            var digits = 0
            while i < b.count, b[i] >= 48, b[i] <= 57 {
                value = value * 10 + Int(b[i] - 48)
                digits += 1
                i += 1
                if digits > 9 { return nil }
            }
            guard digits > 0 else { return nil }
            // Der Minifier schreibt z. B. den Schlüssel 1000 als 1e3.
            if i + 1 < b.count, b[i] == UInt8(ascii: "e"), b[i + 1] >= 48, b[i + 1] <= 57 {
                i += 1
                var exponent = 0
                while i < b.count, b[i] >= 48, b[i] <= 57, exponent < 9 {
                    exponent = exponent * 10 + Int(b[i] - 48)
                    i += 1
                }
                for _ in 0..<exponent { value *= 10 }
            }
            return negative ? -value : value
        }
        while true {
            skipSpace()
            guard i < b.count else { return nil }
            if b[i] == UInt8(ascii: "}") { return object.isEmpty ? nil : (object, i + 1) }
            // Schlüssel: Zahl oder "Zahl"
            let quoted = b[i] == UInt8(ascii: "\"") || b[i] == UInt8(ascii: "'")
            if quoted { i += 1 }
            guard let key = parseInt() else { return nil }
            if quoted {
                guard i < b.count, b[i] == UInt8(ascii: "\"") || b[i] == UInt8(ascii: "'") else { return nil }
                i += 1
            }
            skipSpace()
            guard i < b.count, b[i] == UInt8(ascii: ":") else { return nil }
            i += 1
            skipSpace()
            guard i < b.count, b[i] == UInt8(ascii: "[") else { return nil }
            i += 1
            var values: [Int] = []
            while true {
                skipSpace()
                guard i < b.count else { return nil }
                if b[i] == UInt8(ascii: "]") { i += 1; break }
                guard let value = parseInt() else { return nil }
                values.append(value)
                skipSpace()
                if i < b.count, b[i] == UInt8(ascii: ",") { i += 1 }
            }
            if let length, length != values.count { return nil }
            length = values.count
            object[key] = values
            skipSpace()
            if i < b.count, b[i] == UInt8(ascii: ",") { i += 1 }
        }
    }
}
