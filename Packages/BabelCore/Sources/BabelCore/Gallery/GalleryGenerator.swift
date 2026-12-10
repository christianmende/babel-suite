import Foundation

/// Die Galerie von Babel: umkehrbare Abbildung zwischen Index (Exhibit-ID) und Bild.
///
/// Verfahren wie auf galleryofbabel.com: Jede Position s mischt ihren Wert mit einer
/// Permutation, deren Schlüssel vom Nachbarwert, vom letzten Indexwert und einem
/// festen Versatz abhängt. Mit den Original-Tabellen ergibt sich exakt dieselbe
/// Galerie, mit eigenen Tabellen eine andere, aber genauso vollständige.
public final class GalleryGenerator: Sendable {
    public let format: GalleryFormat
    public let tables: GalleryTables
    let offsets: [Int32]

    public init(format: GalleryFormat, tables: GalleryTables) {
        precondition(tables.levels == format.levels, "Tabellen passen nicht zum Format.")
        self.format = format
        self.tables = tables
        offsets = Self.offsets(count: format.valueCount, levels: format.levels)
    }

    public convenience init(format: GalleryFormat, tableSet: GalleryTableSet) {
        self.init(format: format, tables: tableSet.tables(for: format))
    }

    /// Fester Versatz je Position (xorshift32, nur erster Schritt).
    static func offsets(count: Int, levels n: Int) -> [Int32] {
        (0..<count).map { s in
            var e = Int32(truncatingIfNeeded: s * 10)
            e ^= e << 13
            e ^= Int32(bitPattern: UInt32(bitPattern: e) >> 17)
            e ^= e << 5
            let rnd = Double(UInt32(bitPattern: e)) / 4_294_967_296
            return Int32(s % Int((rnd * Double(n) + 1).rounded(.up)))
        }
    }

    // MARK: - Bild ↔ Index

    /// Bild (Stufen 0..<n, Zeile/Spalte/Kanal) → Index.
    public func encode(image: [UInt8]) throws -> [UInt8] {
        try check(image)
        var o = image
        let n = Int32(format.levels)
        let minKey = Int32(tables.minKey)
        let count = o.count
        tables.forward.withUnsafeBufferPointer { f in
            offsets.withUnsafeBufferPointer { off in
                o.withUnsafeMutableBufferPointer { o in
                    var r: Int32 = -1
                    var i: Int32 = 0
                    for s in stride(from: count - 1, through: 0, by: -1) {
                        let u: Int32 = s >= 1 ? Int32(o[s - 1]) : 0
                        r = r + u + i + off[s]
                        let value = f[Int((r - minKey) * n) + Int(o[s])]
                        o[s] = value
                        r = Int32(value)
                        if s == count - 1 { i = r }
                    }
                }
            }
        }
        return o
    }

    /// Index → Bild (Stufen 0..<n, Zeile/Spalte/Kanal).
    public func decode(index: [UInt8]) throws -> [UInt8] {
        try check(index)
        var o = index
        let n = Int32(format.levels)
        let minKey = Int32(tables.minKey)
        let count = o.count
        tables.inverse.withUnsafeBufferPointer { inv in
            offsets.withUnsafeBufferPointer { off in
                o.withUnsafeMutableBufferPointer { o in
                    let last = Int32(o[count - 1])
                    for s in 0..<count {
                        let u: Int32 = s >= 1 ? Int32(o[s - 1]) : 0
                        var r: Int32 = s + 1 == count ? -1 : Int32(o[s + 1])
                        r = r + u + (s == count - 1 ? 0 : last) + off[s]
                        o[s] = inv[Int((r - minKey) * n) + Int(o[s])]
                    }
                }
            }
        }
        return o
    }

    private func check(_ values: [UInt8]) throws {
        guard values.count == format.valueCount else {
            throw GalleryError.wrongLength(expected: format.valueCount, actual: values.count)
        }
        if format.levels < 256, values.contains(where: { Int($0) >= format.levels }) {
            throw GalleryError.valueOutOfRange
        }
    }

    // MARK: - IDs

    public func image(forID id: String) throws -> [UInt8] {
        try decode(index: GalleryID.index(from: id, format: format))
    }

    public func id(forImage image: [UInt8]) throws -> String {
        GalleryID.string(from: try encode(image: image), format: format)
    }

    // MARK: - Navigieren

    /// Index + 1. Das letzte Element ist die niederwertigste Stelle, am Ende Umlauf.
    public func index(after index: [UInt8]) -> [UInt8] {
        step(index, by: 1)
    }

    public func index(before index: [UInt8]) -> [UInt8] {
        step(index, by: -1)
    }

    private func step(_ index: [UInt8], by delta: Int) -> [UInt8] {
        var result = index
        let n = format.levels
        var position = result.count - 1
        while position >= 0 {
            let value = Int(result[position]) + delta
            if value >= 0 && value < n {
                result[position] = UInt8(value)
                break
            }
            result[position] = UInt8(delta > 0 ? 0 : n - 1)
            position -= 1
        }
        return result
    }

    public func randomIndex<G: RandomNumberGenerator>(using generator: inout G) -> [UInt8] {
        let n = format.levels
        if n == 256 {
            var result = [UInt8](repeating: 0, count: format.valueCount)
            var i = 0
            while i < result.count {
                var word = generator.next()
                for _ in 0..<8 where i < result.count {
                    result[i] = UInt8(truncatingIfNeeded: word)
                    word >>= 8
                    i += 1
                }
            }
            return result
        }
        return (0..<format.valueCount).map { _ in UInt8(generator.next() % UInt64(n)) }
    }

    public func randomIndex() -> [UInt8] {
        var rng = SystemRandomNumberGenerator()
        return randomIndex(using: &rng)
    }

    /// Wandelt Stufen in 8-Bit-RGB für die Anzeige.
    public func displayRGB(_ image: [UInt8]) -> [UInt8] {
        let shift = UInt8(format.displayShift)
        return shift == 0 ? image : image.map { $0 << shift }
    }
}
