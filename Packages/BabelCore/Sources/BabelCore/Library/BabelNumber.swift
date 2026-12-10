/// Eine Zahl im Ring ℤ / 29^3200 ℤ, also genau ein möglicher Seiteninhalt.
///
/// Jede Seite der Bibliothek hat 3200 Zeichen aus einem Alphabet mit 29 Zeichen.
/// Damit gibt es exakt 29^3200 Seiten, und jede Seite ist eine Zahl in diesem Ring.
///
/// Intern wird die Zahl in 640 „Limbs“ zur Basis 29^5 gespeichert (Little Endian).
/// Weil der Modul eine Potenz der Limb-Basis ist, sind Addition und Multiplikation
/// modulo 29^3200 einfach abgeschnittene Langzahl-Operationen. Division durch große
/// Zahlen wird nie gebraucht; Inverse werden per Hensel-/Newton-Iteration berechnet.
public struct BabelNumber: Hashable, Sendable {
    public static let digitsPerLimb = 5
    public static let limbBase: UInt64 = 20_511_149 // 29^5
    public static let digitCount = LibraryGeometry.pageLength // 3200
    public static let limbCount = digitCount / digitsPerLimb // 640

    private static let powersOf29: [UInt32] = [1, 29, 841, 24_389, 707_281]

    /// Limbs zur Basis 29^5, Index 0 ist der niederwertigste.
    public internal(set) var limbs: [UInt32]

    public init() {
        limbs = Array(repeating: 0, count: Self.limbCount)
    }

    public static let zero = BabelNumber()
    public static let one = BabelNumber(small: 1)

    /// Kleine Zahl (< 29^5).
    public init(small value: UInt32) {
        precondition(UInt64(value) < Self.limbBase)
        self.init()
        limbs[0] = value
    }

    /// Aus 3200 Ziffern zur Basis 29, Index 0 ist die niederwertigste Ziffer.
    public init(digits: [UInt8]) {
        precondition(digits.count == Self.digitCount, "Es werden genau \(Self.digitCount) Ziffern erwartet.")
        self.init()
        for limbIndex in 0..<Self.limbCount {
            var value: UInt32 = 0
            for k in stride(from: Self.digitsPerLimb - 1, through: 0, by: -1) {
                let digit = digits[limbIndex * Self.digitsPerLimb + k]
                precondition(digit < 29)
                value = value * 29 + UInt32(digit)
            }
            limbs[limbIndex] = value
        }
    }

    /// Die 3200 Ziffern zur Basis 29, Index 0 ist die niederwertigste Ziffer.
    public var digits: [UInt8] {
        var result = [UInt8](repeating: 0, count: Self.digitCount)
        for limbIndex in 0..<Self.limbCount {
            var value = limbs[limbIndex]
            for k in 0..<Self.digitsPerLimb {
                result[limbIndex * Self.digitsPerLimb + k] = UInt8(value % 29)
                value /= 29
            }
        }
        return result
    }

    /// Einzelne Ziffer zur Basis 29.
    public func digit(at index: Int) -> UInt8 {
        let limb = limbs[index / Self.digitsPerLimb]
        return UInt8((limb / Self.powersOf29[index % Self.digitsPerLimb]) % 29)
    }

    public var isZero: Bool { limbs.allSatisfy { $0 == 0 } }

    /// Zufällige Zahl, gleichverteilt über den ganzen Ring.
    public static func random<G: RandomNumberGenerator>(using generator: inout G) -> BabelNumber {
        var number = BabelNumber()
        for i in 0..<limbCount {
            number.limbs[i] = UInt32(UInt64.random(in: 0..<limbBase, using: &generator))
        }
        return number
    }

    // MARK: - Ringoperationen modulo 29^3200

    public static func + (lhs: BabelNumber, rhs: BabelNumber) -> BabelNumber {
        var result = BabelNumber()
        var carry: UInt64 = 0
        for i in 0..<limbCount {
            let sum = UInt64(lhs.limbs[i]) + UInt64(rhs.limbs[i]) + carry
            result.limbs[i] = UInt32(sum % limbBase)
            carry = sum / limbBase
        }
        return result // Übertrag über den höchsten Limb hinaus fällt mod 29^3200 weg.
    }

    public static prefix func - (value: BabelNumber) -> BabelNumber {
        // Komplement zur Basis 29^5, dann +1. Für 0 ergibt das wieder 0.
        var result = BabelNumber()
        for i in 0..<limbCount {
            result.limbs[i] = UInt32(limbBase - 1) - value.limbs[i]
        }
        return result + .one
    }

    public static func - (lhs: BabelNumber, rhs: BabelNumber) -> BabelNumber {
        lhs + (-rhs)
    }

    /// Abgeschnittene Multiplikation, also Produkt modulo 29^3200.
    public static func * (lhs: BabelNumber, rhs: BabelNumber) -> BabelNumber {
        let n = limbCount
        var accumulator = [UInt64](repeating: 0, count: n)
        lhs.limbs.withUnsafeBufferPointer { a in
            rhs.limbs.withUnsafeBufferPointer { b in
                accumulator.withUnsafeMutableBufferPointer { acc in
                    for i in 0..<n {
                        let ai = UInt64(a[i])
                        if ai == 0 { continue }
                        // Jedes Teilprodukt < 2^49, höchstens 640 Summanden pro Stelle: < 2^59.
                        for j in 0..<(n - i) {
                            acc[i + j] &+= ai &* UInt64(b[j])
                        }
                    }
                }
            }
        }
        var result = BabelNumber()
        var carry: UInt64 = 0
        for i in 0..<n {
            let value = accumulator[i] + carry
            result.limbs[i] = UInt32(value % limbBase)
            carry = value / limbBase
        }
        return result
    }

    /// Multiplikatives Inverses modulo 29^3200. Existiert genau dann, wenn die
    /// niederwertigste Ziffer nicht 0 ist (die Zahl also nicht durch 29 teilbar ist).
    public var multiplicativeInverse: BabelNumber? {
        let lowest = Int(digit(at: 0))
        guard lowest != 0 else { return nil }
        guard let seed = (1..<29).first(where: { ($0 * lowest) % 29 == 1 }) else { return nil }
        var x = BabelNumber(small: UInt32(seed))
        let two = BabelNumber(small: 2)
        // Jede Newton-Iteration verdoppelt die Anzahl korrekter Ziffern: 1, 2, 4, … ≥ 3200.
        for _ in 0..<13 {
            x = x * (two - self * x)
        }
        return self * x == .one ? x : nil
    }

    /// Ziffern in umgekehrter Reihenfolge. Eine Bijektion, die hohe und niedrige
    /// Stellen vertauscht und so für Durchmischung sorgt.
    public func reversingDigits() -> BabelNumber {
        BabelNumber(digits: digits.reversed())
    }

    // MARK: - Hilfsoperationen mit kleinen Zahlen (für Adressumrechnung)

    /// Multipliziert mit einer kleinen Zahl. Gibt `false` zurück, wenn das Ergebnis
    /// nicht mehr in den Ring passt (also ≥ 29^3200 wäre).
    @discardableResult
    mutating func multiply(bySmall factor: UInt64) -> Bool {
        precondition(factor < 1 << 24)
        var carry: UInt64 = 0
        for i in 0..<Self.limbCount {
            let value = UInt64(limbs[i]) * factor + carry
            limbs[i] = UInt32(value % Self.limbBase)
            carry = value / Self.limbBase
        }
        return carry == 0
    }

    /// Addiert eine kleine Zahl. Gibt `false` bei Überlauf zurück.
    @discardableResult
    mutating func add(small value: UInt64) -> Bool {
        var carry = value
        var i = 0
        while carry > 0 && i < Self.limbCount {
            let sum = UInt64(limbs[i]) + carry
            limbs[i] = UInt32(sum % Self.limbBase)
            carry = sum / Self.limbBase
            i += 1
        }
        return carry == 0
    }

    /// Teilt durch eine kleine Zahl und gibt den Rest zurück.
    mutating func divide(bySmall divisor: UInt64) -> UInt64 {
        precondition(divisor > 0 && divisor < 1 << 32)
        var remainder: UInt64 = 0
        for i in stride(from: Self.limbCount - 1, through: 0, by: -1) {
            let value = remainder * Self.limbBase + UInt64(limbs[i])
            limbs[i] = UInt32(value / divisor)
            remainder = value % divisor
        }
        return remainder
    }
}
