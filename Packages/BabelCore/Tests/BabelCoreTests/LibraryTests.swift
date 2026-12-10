import XCTest
@testable import BabelCore

final class LibraryTests: XCTestCase {
    let library = LibraryGenerator()

    // MARK: - BabelNumber

    func testZiffernRundreise() {
        var rng = SplitMix64(seed: 1)
        let number = BabelNumber.random(using: &rng)
        XCTAssertEqual(BabelNumber(digits: number.digits), number)
        XCTAssertEqual(number.digit(at: 1234), number.digits[1234])
    }

    func testRingarithmetik() {
        var rng = SplitMix64(seed: 2)
        let a = BabelNumber.random(using: &rng)
        let b = BabelNumber.random(using: &rng)
        XCTAssertEqual(a + b - b, a)
        XCTAssertEqual(-BabelNumber.zero, .zero)
        XCTAssertEqual(a * .one, a)
        XCTAssertEqual(a * b, b * a)
    }

    func testInverses() throws {
        var rng = SplitMix64(seed: 3)
        var a = BabelNumber.random(using: &rng)
        if a.limbs[0] % 29 == 0 { a.limbs[0] += 1 }
        let inverse = try XCTUnwrap(a.multiplicativeInverse)
        XCTAssertEqual(a * inverse, .one)
        XCTAssertNil(BabelNumber(small: 29).multiplicativeInverse)
    }

    func testKleineDivision() {
        var n = BabelNumber(small: 1_000_000)
        n.multiply(bySmall: 262_400)
        n.add(small: 17)
        XCTAssertEqual(n.divide(bySmall: 262_400), 17)
        XCTAssertEqual(n, BabelNumber(small: 1_000_000))
    }

    // MARK: - Permutation

    func testPermutationIstUmkehrbar() {
        var rng = SplitMix64(seed: 4)
        for _ in 0..<5 {
            let x = BabelNumber.random(using: &rng)
            let y = LibraryGenerator.permute(x, keys: library.pageKeys)
            XCTAssertNotEqual(x, y)
            XCTAssertEqual(LibraryGenerator.unpermute(y, keys: library.pageKeys), x)
        }
    }

    // MARK: - Adressen und Hexagone

    func testAdressTextform() throws {
        let address = try XCTUnwrap(LibraryAddress("1a2b3c-w2-s4-v17:203"))
        XCTAssertEqual(address, LibraryAddress(hexagon: "1a2b3c", wall: 2, shelf: 4, volume: 17, page: 203))
        XCTAssertEqual(address.description, "1a2b3c-w2-s4-v17:203")
        XCTAssertEqual(LibraryAddress("  ABC-w1-s1-v01:1\n")?.hexagon, "abc")
        XCTAssertNil(LibraryAddress("abc-w5-s1-v1:1"))
        XCTAssertNil(LibraryAddress("abc-w1-s6-v1:1"))
        XCTAssertNil(LibraryAddress("abc-w1-s1-v33:1"))
        XCTAssertNil(LibraryAddress("abc-w1-s1-v1:411"))
        XCTAssertNil(LibraryAddress("ab!-w1-s1-v1:1"))
    }

    func testHexagonUmrechnung() throws {
        for name in ["0", "z", "10", "babel", "zzzzzzzzzzzz", "1a2b3c4d5e6f7g8h9i0j"] {
            let number = try LibraryGenerator.hexagonNumber(name)
            XCTAssertEqual(LibraryGenerator.hexagonName(number), name)
        }
        XCTAssertEqual(LibraryGenerator.hexagonName(BabelNumber(small: 36)), "10")
        XCTAssertEqual(LibraryGenerator.hexagonName(BabelNumber(small: 35)), "z")
        // 36^3000 < 29^3200 passt noch, 3200 Stellen sind zu viel.
        XCTAssertNoThrow(try LibraryGenerator.hexagonNumber(String(repeating: "z", count: 3000)))
        XCTAssertThrowsError(try LibraryGenerator.hexagonNumber(String(repeating: "z", count: 3200)))
    }

    func testOrtsnummerRundreise() throws {
        var rng = SplitMix64(seed: 5)
        for _ in 0..<5 {
            let address = library.randomAddress(using: &rng)
            XCTAssertNil(address.validate())
            XCTAssertEqual(library.address(ofLocation: try library.locationNumber(of: address)), address)
        }
    }

    // MARK: - Seiten

    func testSeiteIstDeterministischUndGueltig() throws {
        let address = LibraryAddress(hexagon: "babel", wall: 1, shelf: 2, volume: 3, page: 4)
        let page = try library.page(at: address)
        XCTAssertEqual(page.count, 3200)
        XCTAssertTrue(page.allSatisfy { LibraryGeometry.alphabet.contains($0) })
        XCTAssertEqual(try library.page(at: address), page)
        XCTAssertEqual(LibraryText.lines(of: page).count, 40)

        let other = LibraryGenerator(configuration: LibraryConfiguration(seed: 99))
        XCTAssertNotEqual(try other.page(at: address), page)
    }

    func testNachbarseitenUnterscheidenSichStark() throws {
        let a = try library.page(at: LibraryAddress(hexagon: "babel", wall: 1, shelf: 1, volume: 1, page: 1))
        let b = try library.page(at: LibraryAddress(hexagon: "babel", wall: 1, shelf: 1, volume: 1, page: 2))
        let same = zip(a, b).filter { $0 == $1 }.count
        XCTAssertLessThan(same, 250) // zufällig wären es etwa 3200 / 29 ≈ 110
    }

    // MARK: - Suche

    func testRundreiseExakteSuche() throws {
        let text = "Die Bibliothek von Babel enthält alle Bücher, Größe egal."
        let result = try library.search(text, mode: .exactPage)
        XCTAssertEqual(result.normalizedQuery, "die bibliothek von babel enthaelt alle buecher, groesse egal.")
        XCTAssertEqual(result.matchRange, 0..<result.normalizedQuery.count)
        let page = try library.page(at: result.address)
        XCTAssertEqual(page, result.page)
        XCTAssertTrue(page.hasPrefix(result.normalizedQuery))
        XCTAssertTrue(page.dropFirst(result.normalizedQuery.count).allSatisfy { $0 == " " })
        // Gleicher Text ⇒ gleiche Adresse (im Modus exakte Seite eindeutig).
        XCTAssertEqual(try library.address(ofPage: text), result.address)
        // Adresse als Text und zurück.
        XCTAssertEqual(LibraryAddress(result.address.description), result.address)
    }

    func testRundreiseSucheMitZufall() throws {
        var rng = SplitMix64(seed: 6)
        let result = try library.search("hallo welt", mode: .randomSurrounding, using: &rng)
        let page = Array(try library.page(at: result.address))
        XCTAssertEqual(String(page[result.matchRange]), "hallo welt")
        XCTAssertEqual(String(page), result.page)
    }

    func testZuLangerText() {
        XCTAssertThrowsError(try library.search(String(repeating: "a", count: 3201), mode: .exactPage))
    }

    func testTitelsuche() throws {
        var rng = SplitMix64(seed: 7)
        let address = try library.searchTitle("Der Garten der Pfade", using: &rng)
        XCTAssertEqual(address.page, 1)
        XCTAssertEqual(try library.title(at: address), "der garten der pfade     ")
        XCTAssertEqual(try library.title(at: address).count, 25)
    }

    // MARK: - Blättern

    func testNachbarseiten() throws {
        let address = LibraryAddress(hexagon: "abc", wall: 2, shelf: 3, volume: 4, page: 410)
        let next = try library.address(after: address)
        XCTAssertEqual(next, LibraryAddress(hexagon: "abc", wall: 2, shelf: 3, volume: 5, page: 1))
        XCTAssertEqual(try library.address(before: next), address)

        let lastInHexagon = LibraryAddress(hexagon: "abc", wall: 4, shelf: 5, volume: 32, page: 410)
        XCTAssertEqual(try library.address(after: lastInHexagon), LibraryAddress(hexagon: "abd", wall: 1, shelf: 1, volume: 1, page: 1))

        // Ganz am Anfang läuft es ans Ende der Bibliothek und wieder zurück.
        // Das letzte Hexagon ist unvollständig, weil 29^3200 kein Vielfaches von 262 400 ist.
        let first = LibraryAddress(hexagon: "0", wall: 1, shelf: 1, volume: 1, page: 1)
        let last = try library.address(before: first)
        XCTAssertGreaterThan(last.hexagon.count, 3000)
        XCTAssertEqual(try library.address(after: last), first)
        var beyond = last
        beyond.wall = 4; beyond.shelf = 5; beyond.volume = 32; beyond.page = 410
        if beyond != last {
            XCTAssertThrowsError(try library.page(at: beyond))
        }
    }

    // MARK: - Normalisierung

    func testNormalisierung() {
        XCTAssertEqual(LibraryText.normalize("Größe, Élan!\nÇa va?"), "groesse, elan ca va")
        XCTAssertEqual(LibraryText.normalize("ÄÖÜ"), "aeoeue")
    }
}
