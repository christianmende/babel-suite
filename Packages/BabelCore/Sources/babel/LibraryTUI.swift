import Foundation
import BabelCore

/// Interaktive Bibliothek im Terminal.
final class LibraryTUI {
    let library: LibraryGenerator
    let terminal = Terminal()
    var address: LibraryAddress
    var highlight: Range<Int>?
    var message = ""

    init(library: LibraryGenerator, start: LibraryAddress?) {
        self.library = library
        address = start ?? library.randomAddress()
    }

    func run() {
        terminal.enterRawMode()
        defer { terminal.leaveRawMode() }
        draw()
        while true {
            let key = terminal.readKey()
            if key == .none { continue }
            message = ""
            switch key {
            case .character("q"), .escape: return
            case .character("n"), .right, .character(" "):
                move { try library.address(after: $0) }
            case .character("p"), .left:
                move { try library.address(before: $0) }
            case .down:
                move { a in self.nextVolume(a) }
            case .up:
                move { a in self.previousVolume(a) }
            case .character("r"):
                address = library.randomAddress(); highlight = nil
            case .character("/"), .character("s"):
                if let text = terminal.prompt("Suche (Text inmitten von Zufall):"), !text.isEmpty { search(text, mode: .randomSurrounding) }
            case .character("e"):
                if let text = terminal.prompt("Exakte Seite:"), !text.isEmpty { search(text, mode: .exactPage) }
            case .character("t"):
                if let text = terminal.prompt("Titel:"), !text.isEmpty {
                    message = "Suche Titel …"; draw()
                    do { address = try library.searchTitle(text); highlight = nil; message = "Band mit diesem Titel gefunden." }
                    catch { message = "\(error)" }
                }
            case .character("g"):
                if let text = terminal.prompt("Adresse (hex-w1-s1-v1:1):") {
                    if let a = LibraryAddress(text) { address = a; highlight = nil } else { message = "Ungültige Adresse." }
                }
            case .character("c"):
                copyToPasteboard(address.description); message = "Adresse kopiert."
            default: continue
            }
            draw()
        }
    }

    private func nextVolume(_ a: LibraryAddress) -> LibraryAddress {
        var last = a; last.page = 410
        return (try? library.address(after: last)) ?? a
    }

    private func previousVolume(_ a: LibraryAddress) -> LibraryAddress {
        var first = a; first.page = 1
        guard var b = try? library.address(before: first) else { return a }
        b.page = 1
        return b
    }

    private func move(_ step: (LibraryAddress) throws -> LibraryAddress) {
        do { address = try step(address); highlight = nil } catch { message = "\(error)" }
    }

    private func search(_ text: String, mode: LibrarySearchMode) {
        do {
            let result = try library.search(text, mode: mode)
            address = result.address
            highlight = result.matchRange
            message = "Gefunden: „\(result.normalizedQuery)“"
        } catch { message = "\(error)" }
    }

    func draw() {
        let (columns, rows) = terminal.size
        var out = ANSI.clear
        let title = (try? library.title(at: address)) ?? ""
        let addr = address.shortDescription(keep: max(4, (columns - 40) / 2))
        out += ANSI.inverse + " Bibliothek von Babel " + ANSI.reset + " " + ANSI.bold + addr + ANSI.reset + "\r\n"
        out += ANSI.dim + " Titel: " + ANSI.reset + title + "\r\n\r\n"
        let page = Array((try? library.page(at: address)) ?? "")
        let availableLines = max(1, rows - 5)
        let width = min(LibraryGeometry.charactersPerLine, columns - 2)
        for line in 0..<min(LibraryGeometry.linesPerPage, availableLines) {
            out += " "
            for column in 0..<width {
                let i = line * LibraryGeometry.charactersPerLine + column
                guard i < page.count else { break }
                if let h = highlight, h.contains(i) {
                    out += ANSI.highlight + String(page[i]) + ANSI.reset
                } else {
                    out.append(page[i])
                }
            }
            out += "\r\n"
        }
        out += ANSI.move(rows - 1, 1) + ANSI.dim + " " + message + ANSI.reset
        out += ANSI.move(rows, 1) + ANSI.inverse
            + " ←/→ Seite  ↑/↓ Band  r Zufall  / Suche  e exakt  t Titel  g Adresse  c kopieren  q Ende "
            .prefix(columns) + ANSI.reset
        terminal.write(out)
    }
}

func copyToPasteboard(_ text: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pbcopy")
    let pipe = Pipe()
    process.standardInput = pipe
    try? process.run()
    pipe.fileHandleForWriting.write(text.data(using: .utf8)!)
    try? pipe.fileHandleForWriting.close()
    process.waitUntilExit()
}
