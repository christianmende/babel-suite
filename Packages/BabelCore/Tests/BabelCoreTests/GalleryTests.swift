import XCTest
@testable import BabelCore

final class GalleryTests: XCTestCase {
    let seeded = GalleryTableSet.seeded(GalleryTableSource.standardSeed)

    // MARK: - Eigene Tabellen

    func testEigeneTabellenSindPermutationen() {
        for format in GalleryFormat.allCases {
            let tables = seeded.tables(for: format)
            XCTAssertEqual(tables.minKey, -1)
            XCTAssertGreaterThanOrEqual(tables.maxKey, GalleryTables.requiredMaxKey(levels: format.levels))
            for k in 0..<tables.keyCount {
                for v in 0..<format.levels {
                    let image = Int(tables.forward[k * format.levels + v])
                    XCTAssertEqual(Int(tables.inverse[k * format.levels + image]), v)
                }
            }
        }
        XCTAssertEqual(GalleryTableSet.seeded(1), GalleryTableSet.seeded(1))
        XCTAssertNotEqual(GalleryTableSet.seeded(1).lowRes, GalleryTableSet.seeded(2).lowRes)
    }

    func testRundreiseBildIndexBild() throws {
        var rng = SplitMix64(seed: 11)
        for format in GalleryFormat.allCases {
            let gallery = GalleryGenerator(format: format, tableSet: seeded)
            let image = gallery.randomIndex(using: &rng)
            let index = try gallery.encode(image: image)
            XCTAssertNotEqual(index, image)
            XCTAssertEqual(try gallery.decode(index: index), image)

            let index2 = gallery.randomIndex(using: &rng)
            XCTAssertEqual(try gallery.encode(image: try gallery.decode(index: index2)), index2)
        }
    }

    func testIDRundreise() throws {
        var rng = SplitMix64(seed: 12)
        for format in GalleryFormat.allCases {
            let gallery = GalleryGenerator(format: format, tableSet: seeded)
            let index = gallery.randomIndex(using: &rng)
            let id = GalleryID.string(from: index, format: format)
            XCTAssertEqual(id.count, GalleryID.length(for: format))
            XCTAssertEqual(try GalleryID.index(from: id, format: format), index)
            XCTAssertEqual(GalleryID.detectFormat(of: id), format)
            let image = try gallery.image(forID: id)
            XCTAssertEqual(try gallery.id(forImage: image), id)
        }
        XCTAssertEqual(GalleryID.length(for: .lowRes), 4056)
        let zero = [UInt8](repeating: 0, count: GalleryFormat.lowRes.valueCount)
        XCTAssertEqual(GalleryID.string(from: zero, format: .lowRes), String(repeating: "-", count: 4056))
        let url = try XCTUnwrap(GalleryID.url(for: zero))
        XCTAssertEqual(try GalleryID.index(from: url.absoluteString, format: .lowRes), zero)
        XCTAssertThrowsError(try GalleryID.index(from: "!!", format: .lowRes))
    }

    func testBlaettern() {
        let gallery = GalleryGenerator(format: .lowRes, tableSet: seeded)
        var index = [UInt8](repeating: 0, count: GalleryFormat.lowRes.valueCount)
        index[index.count - 1] = 7
        let next = gallery.index(after: index)
        XCTAssertEqual(next.suffix(2), [1, 0])
        XCTAssertEqual(gallery.index(before: next), index)

        let zero = [UInt8](repeating: 0, count: index.count)
        let last = gallery.index(before: zero)
        XCTAssertTrue(last.allSatisfy { $0 == 7 })
        XCTAssertEqual(gallery.index(after: last), zero)
    }

    func testVersatzIstDeterministisch() {
        let offsets = GalleryGenerator.offsets(count: 100, levels: 8)
        XCTAssertEqual(offsets[0], 0)
        XCTAssertTrue(offsets.enumerated().allSatisfy { Int($0.element) <= $0.offset })
        XCTAssertEqual(offsets, GalleryGenerator.offsets(count: 100, levels: 8))
    }

    func testBildEinpassen() throws {
        // 2 × 1 weißes Bild: oben und unten schwarzer Rand.
        let white = try XCTUnwrap(GalleryImage.cgImage(rgb: [UInt8](repeating: 255, count: 52 * 52 * 3), side: 52))
        let levels = try GalleryImage.levels(from: white, format: .lowRes)
        XCTAssertEqual(levels.count, GalleryFormat.lowRes.valueCount)
        XCTAssertTrue(levels.allSatisfy { $0 == 7 })
    }

    // MARK: - Importer

    func testParserFindetTabellen() throws {
        let script = #"var a=1;const Xy={0:[1,0],1:[0,1],2:[1,0],3:[0,1],4:[1,0],5:[0,1],6:[1,0],1e1:[0,1],"-1":[0,1]},b={x:[1]};"#
        let objects = GalleryImporter.tableObjects(in: script)
        XCTAssertEqual(objects.count, 1)
        XCTAssertEqual(objects[0][-1], [0, 1])
        XCTAssertEqual(objects[0][6], [1, 0])
        XCTAssertEqual(objects[0][10], [0, 1])
        XCTAssertEqual(GalleryImporter.scriptPath(inHTML: #"<script src="/assets/index-AbC_12-3.js"></script>"#),
                       "/assets/index-AbC_12-3.js")
    }

    func testSpeichernUndLaden() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("babel-test-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try GalleryTableStore.saveOriginal(seeded, sourceDescription: "Test", to: url)
        XCTAssertEqual(try GalleryTableStore.loadOriginal(from: url), seeded)
    }

    // MARK: - Testvektoren mit Original-Tabellen (nur nach lokalem Import)

    private func originalTables() throws -> GalleryTableSet {
        guard GalleryTableStore.hasOriginalTables else {
            throw XCTSkip("Original-Tabellen nicht importiert (babel galerie import-tabellen).")
        }
        return try GalleryTableStore.loadOriginal()
    }

    func testOriginalLowResIndexNull() throws {
        let gallery = GalleryGenerator(format: .lowRes, tableSet: try originalTables())
        let zero = [UInt8](repeating: 0, count: GalleryFormat.lowRes.valueCount)
        let image = try gallery.decode(index: zero)
        XCTAssertEqual(GalleryImporter.sha256(image), "760969e79bb8263b42e0f57577ebf401a368740239c15e610dd31ac1be9ac0e6")
        XCTAssertEqual(Array(image.prefix(10)), [6, 7, 7, 0, 6, 7, 7, 0, 6, 7])
        XCTAssertEqual(Array(image.suffix(12)), [4, 5, 1, 0, 6, 7, 5, 0, 4, 5, 1, 7])

        var one = zero
        one[one.count - 1] = 1
        let image1 = try gallery.decode(index: one)
        XCTAssertEqual(Array(image1.prefix(6)), [6, 0, 6, 0, 6, 0])
        XCTAssertEqual(Array(image1.suffix(12)), [6, 6, 5, 5, 6, 0, 6, 1, 6, 6, 3, 7])
    }

    func testOriginalLowResSchwarz() throws {
        let gallery = GalleryGenerator(format: .lowRes, tableSet: try originalTables())
        let black = [UInt8](repeating: 0, count: GalleryFormat.lowRes.valueCount)
        let id = try gallery.id(forImage: black)
        XCTAssertTrue(id.hasPrefix("uIuIuIuI"), String(id.prefix(16)))
        XCTAssertTrue(id.hasSuffix("IvfPIvfPIuqpjTt7uMKz"), String(id.suffix(24)))
    }

    func testOriginalHighRes() throws {
        let gallery = GalleryGenerator(format: .highRes, tableSet: try originalTables())
        let zero = [UInt8](repeating: 0, count: GalleryFormat.highRes.valueCount)
        let image = try gallery.decode(index: zero)
        XCTAssertEqual(GalleryImporter.sha256(image), "ee157274d0475b6353bd03453bc295b63f5ba492aeb2e81f55e2dcc5cf590fb5")
        XCTAssertEqual(Array(image.prefix(12)), [255, 28, 255, 28, 255, 28, 255, 28, 255, 204, 67, 16])

        let index = try gallery.encode(image: zero)
        XCTAssertEqual(GalleryImporter.sha256(index), "8ffcf377dfd97b7ec91ecee7ec08922a1ea3d16e84f10bedc841bdeebbaba5d5")
        XCTAssertEqual(Array(index.prefix(12)), [26, 182, 206, 9, 65, 84, 199, 26, 45, 215, 180, 101])
    }
}
