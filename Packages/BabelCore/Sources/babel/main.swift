import Foundation
import BabelCore

// babel – Bibliothek und Galerie von Babel im Terminal.

let usage = """
babel – Bibliothek und Galerie von Babel

Interaktiv:
  babel bibliothek [<adresse>]          Bibliothek blättern
  babel galerie [<id>] [--high]         Galerie ansehen

Bibliothek:
  babel bibliothek seite <adresse>      Seite ausgeben (hex-w1-s1-v1:1)
  babel bibliothek suche "<text>" [--exakt]
  babel bibliothek titel "<titel>"
  babel bibliothek zufall
  Optionen: --seed <hex>  --runden <n>

Galerie:
  babel galerie zeige <id|url>          Bild als Halbblöcke ausgeben
  babel galerie suche <bilddatei> [--high]
  babel galerie zufall [--high]
  babel galerie png <id|url> <datei.png>
  babel galerie import-tabellen         Original-Tabellen lokal holen
  Optionen: --original (importierte Tabellen)  --seed <hex>
"""

struct Options {
    var positional: [String] = []
    var flags: Set<String> = []
    var values: [String: String] = [:]

    init(_ arguments: ArraySlice<String>) {
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--seed", "--runden":
                values[argument] = iterator.next()
            case let flag where flag.hasPrefix("--"):
                flags.insert(flag)
            default:
                positional.append(argument)
            }
        }
    }

    var seed: UInt64? { values["--seed"].flatMap { UInt64($0.replacingOccurrences(of: "0x", with: ""), radix: 16) } }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("Fehler: \(message)\n".data(using: .utf8)!)
    exit(1)
}

func printPage(_ library: LibraryGenerator, _ address: LibraryAddress, highlight: Range<Int>? = nil) throws {
    let color = isatty(STDOUT_FILENO) != 0
    print((color ? ANSI.bold : "") + address.description + (color ? ANSI.reset : ""))
    print("Titel: \(try library.title(at: address))\n")
    let page = Array(try library.page(at: address))
    for line in 0..<LibraryGeometry.linesPerPage {
        var text = ""
        for column in 0..<LibraryGeometry.charactersPerLine {
            let i = line * LibraryGeometry.charactersPerLine + column
            if color, let h = highlight, h.contains(i) {
                text += ANSI.highlight + String(page[i]) + ANSI.reset
            } else {
                text.append(page[i])
            }
        }
        print(text)
    }
}

func runLibrary(_ options: Options) throws {
    var configuration = LibraryConfiguration.standard
    if let seed = options.seed { configuration.seed = seed }
    if let rounds = options.values["--runden"].flatMap(Int.init) { configuration.rounds = max(1, rounds) }
    let library = LibraryGenerator(configuration: configuration)
    let args = options.positional

    switch args.first {
    case nil:
        guard Terminal.isInteractive else { fail("Interaktiver Modus braucht ein Terminal.") }
        LibraryTUI(library: library, start: nil).run()
    case "seite":
        guard args.count >= 2, let address = LibraryAddress(args[1]) else { fail("Ungültige Adresse.") }
        try printPage(library, address)
    case "suche":
        guard args.count >= 2 else { fail("Text fehlt.") }
        let result = try library.search(args[1...].joined(separator: " "), mode: options.flags.contains("--exakt") ? .exactPage : .randomSurrounding)
        try printPage(library, result.address, highlight: result.matchRange)
    case "titel":
        guard args.count >= 2 else { fail("Titel fehlt.") }
        let address = try library.searchTitle(args[1...].joined(separator: " "))
        try printPage(library, address)
    case "zufall":
        try printPage(library, library.randomAddress())
    case let text?:
        guard let address = LibraryAddress(text) else { fail("Unbekannter Befehl „\(text)“.\n\n\(usage)") }
        if Terminal.isInteractive { LibraryTUI(library: library, start: address).run() } else { try printPage(library, address) }
    }
}

func loadTables(_ options: Options) throws -> GalleryTableSet {
    if options.flags.contains("--original") { return try GalleryTableStore.loadOriginal() }
    return .seeded(options.seed ?? GalleryTableSource.standardSeed)
}

func runGallery(_ options: Options) throws {
    let args = options.positional
    let format: GalleryFormat = options.flags.contains("--high") ? .highRes : .lowRes
    let width = max(20, Terminal().size.columns - 2)

    switch args.first {
    case "import-tabellen":
        let semaphore = DispatchSemaphore(value: 0)
        let errorBox = ErrorBox()
        Task {
            do {
                try await GalleryImporter.importOriginalTables { print($0) }
            } catch { errorBox.error = error }
            semaphore.signal()
        }
        semaphore.wait()
        if let error = errorBox.error { throw error }
        print("Fertig. Mit --original nutzen.")
    case "zeige":
        guard args.count >= 2 else { fail("ID fehlt.") }
        let detected = GalleryID.detectFormat(of: args[1]) ?? format
        let gallery = GalleryGenerator(format: detected, tableSet: try loadTables(options))
        printHalfBlocks(gallery.displayRGB(try gallery.image(forID: args[1])), side: detected.side, maxWidth: width)
    case "png":
        guard args.count >= 3 else { fail("ID und Zieldatei nötig.") }
        let detected = GalleryID.detectFormat(of: args[1]) ?? format
        let gallery = GalleryGenerator(format: detected, tableSet: try loadTables(options))
        guard let image = GalleryImage.cgImage(levels: try gallery.image(forID: args[1]), format: detected) else { fail("Bild fehlgeschlagen.") }
        try GalleryImage.writePNG(image, to: URL(fileURLWithPath: args[2]))
        print("Gespeichert: \(args[2])")
    case "suche":
        guard args.count >= 2 else { fail("Bilddatei fehlt.") }
        let gallery = GalleryGenerator(format: format, tableSet: try loadTables(options))
        let levels = try GalleryImage.levels(fromImageAt: URL(fileURLWithPath: args[1]), format: format)
        let index = try gallery.encode(image: levels)
        printHalfBlocks(gallery.displayRGB(levels), side: format.side, maxWidth: width)
        let id = GalleryID.string(from: index, format: format)
        if format == .lowRes, options.flags.contains("--original"), let url = GalleryID.url(for: index) {
            print(url.absoluteString)
        } else {
            print(id)
        }
    case "zufall":
        let gallery = GalleryGenerator(format: format, tableSet: try loadTables(options))
        let index = gallery.randomIndex()
        printHalfBlocks(gallery.displayRGB(try gallery.decode(index: index)), side: format.side, maxWidth: width)
        print(GalleryID.string(from: index, format: format))
    case let id:
        guard Terminal.isInteractive else { fail("Interaktiver Modus braucht ein Terminal.") }
        let detected = id.flatMap(GalleryID.detectFormat(of:)) ?? format
        if id != nil && GalleryID.detectFormat(of: id!) == nil { fail("Unbekannter Befehl oder ungültige ID.\n\n\(usage)") }
        try GalleryTUI(tableSet: try loadTables(options), format: detected, startID: id).run()
    }
}

final class ErrorBox: @unchecked Sendable { var error: Error? }

let arguments = CommandLine.arguments.dropFirst()
let options = Options(arguments.dropFirst())
do {
    switch arguments.first {
    case "bibliothek", "b", "library": try runLibrary(options)
    case "galerie", "g", "gallery": try runGallery(options)
    case "-h", "--help", "hilfe", nil: print(usage)
    default: fail("Unbekannter Befehl.\n\n\(usage)")
    }
} catch {
    fail("\(error)")
}
