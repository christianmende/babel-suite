import Foundation
import BabelCore

/// Interaktive Galerie im Terminal: Halbblöcke ▀ in Truecolor.
final class GalleryTUI {
    let tableSet: GalleryTableSet
    let terminal = Terminal()
    var format: GalleryFormat
    var gallery: GalleryGenerator
    var index: [UInt8]
    var image: [UInt8] = []
    var touring = false
    var message = ""

    init(tableSet: GalleryTableSet, format: GalleryFormat, startID: String?) throws {
        self.tableSet = tableSet
        self.format = format
        gallery = GalleryGenerator(format: format, tableSet: tableSet)
        index = try startID.map { try GalleryID.index(from: $0, format: format) } ?? gallery.randomIndex()
        try refresh()
    }

    private func refresh() throws {
        image = try gallery.decode(index: index)
    }

    func run() {
        terminal.enterRawMode()
        defer { terminal.leaveRawMode() }
        draw()
        while true {
            let key = terminal.readKey()
            if key == .none {
                if touring { index = gallery.index(after: index); try? refresh(); draw() }
                continue
            }
            message = ""
            switch key {
            case .character("q"), .escape: return
            case .character("n"), .right, .character(" "): index = gallery.index(after: index)
            case .character("p"), .left: index = gallery.index(before: index)
            case .character("r"): index = gallery.randomIndex()
            case .character("t"):
                touring.toggle(); message = touring ? "Tour läuft (Index + 1 alle 100 ms)." : "Tour angehalten."
            case .character("h"):
                format = format == .lowRes ? .highRes : .lowRes
                gallery = GalleryGenerator(format: format, tableSet: tableSet)
                index = gallery.randomIndex()
                message = format.displayName
            case .character("/"), .character("g"):
                if let text = terminal.prompt("Exhibit-ID oder URL:") {
                    do {
                        let detected = GalleryID.detectFormat(of: text) ?? format
                        if detected != format { format = detected; gallery = GalleryGenerator(format: format, tableSet: tableSet) }
                        index = try GalleryID.index(from: text, format: format)
                    } catch { message = "\(error)" }
                }
            case .character("i"):
                if let path = terminal.prompt("Bilddatei:") {
                    do {
                        let url = URL(fileURLWithPath: (path.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath)
                        index = try gallery.encode(image: try GalleryImage.levels(fromImageAt: url, format: format))
                        message = "Bild gefunden."
                    } catch { message = "\(error)" }
                }
            case .character("c"):
                copyToPasteboard(GalleryID.string(from: index, format: format)); message = "ID kopiert."
            default: continue
            }
            do { try refresh() } catch { message = "\(error)" }
            draw()
        }
    }

    func draw() {
        let (columns, rows) = terminal.size
        let side = format.side
        // Zielgröße in Zellen: Breite = Pixel, Höhe = Pixel / 2.
        let maxWidth = max(8, columns - 2)
        let maxHeight = max(4, (rows - 4) * 2)
        let target = min(side, maxWidth, maxHeight)
        let rgb = gallery.displayRGB(image)
        func pixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
            let sx = x * side / target, sy = y * side / target
            let i = (sy * side + sx) * 3
            return (rgb[i], rgb[i + 1], rgb[i + 2])
        }
        var out = ANSI.clear
        let id = GalleryID.string(from: index, format: format)
        out += ANSI.inverse + " Galerie von Babel " + ANSI.reset + " " + format.displayName
            + ANSI.dim + "  ID " + id.prefix(12) + "…" + id.suffix(12) + ANSI.reset + "\r\n"
        for y in stride(from: 0, to: target, by: 2) {
            out += " "
            for x in 0..<target {
                let top = pixel(x, y)
                let bottom = y + 1 < target ? pixel(x, y + 1) : (0, 0, 0)
                out += ANSI.fg(top.0, top.1, top.2) + ANSI.bg(bottom.0, bottom.1, bottom.2) + "▀"
            }
            out += ANSI.reset + "\r\n"
        }
        out += ANSI.move(rows - 1, 1) + ANSI.dim + " " + message + ANSI.reset
        out += ANSI.move(rows, 1) + ANSI.inverse
            + " ←/→ blättern  r Zufall  t Tour  h Format  / ID  i Bild suchen  c kopieren  q Ende "
            .prefix(columns) + ANSI.reset
        terminal.write(out)
    }
}

/// Gibt ein Bild nicht-interaktiv als Halbblöcke aus.
func printHalfBlocks(_ rgb: [UInt8], side: Int, maxWidth: Int) {
    let target = min(side, maxWidth)
    var out = ""
    func pixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
        let i = ((y * side / target) * side + x * side / target) * 3
        return (rgb[i], rgb[i + 1], rgb[i + 2])
    }
    for y in stride(from: 0, to: target, by: 2) {
        for x in 0..<target {
            let t = pixel(x, y)
            let b = y + 1 < target ? pixel(x, y + 1) : (0, 0, 0)
            out += ANSI.fg(t.0, t.1, t.2) + ANSI.bg(b.0, b.1, b.2) + "▀"
        }
        out += ANSI.reset + "\n"
    }
    print(out, terminator: "")
}
