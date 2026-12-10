import Foundation

/// Rohmodus-Terminal: Tasten einzeln lesen, alternativer Bildschirm, ANSI-Ausgabe.
final class Terminal {
    enum Key: Equatable {
        case character(Character)
        case left, right, up, down, enter, escape, backspace
        case none
    }

    private var original = termios()
    private(set) var isRaw = false

    var size: (columns: Int, rows: Int) {
        var w = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &w) == 0, w.ws_col > 0 {
            return (Int(w.ws_col), Int(w.ws_row))
        }
        return (80, 24)
    }

    static var isInteractive: Bool { isatty(STDIN_FILENO) != 0 && isatty(STDOUT_FILENO) != 0 }

    func enterRawMode() {
        tcgetattr(STDIN_FILENO, &original)
        var raw = original
        raw.c_lflag &= ~tcflag_t(ECHO | ICANON | ISIG | IEXTEN)
        raw.c_iflag &= ~tcflag_t(IXON | ICRNL)
        // Lesen kehrt nach 100 ms ohne Taste zurück (für Tour und Animation).
        withUnsafeMutableBytes(of: &raw.c_cc) { cc in
            cc[Int(VMIN)] = 0
            cc[Int(VTIME)] = 1
        }
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)
        isRaw = true
        write("\u{1B}[?1049h\u{1B}[?25l")
    }

    func leaveRawMode() {
        guard isRaw else { return }
        write("\u{1B}[0m\u{1B}[?25h\u{1B}[?1049l")
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &original)
        isRaw = false
    }

    func write(_ text: String) {
        FileHandle.standardOutput.write(text.data(using: .utf8)!)
    }

    private func readByte() -> UInt8? {
        var byte: UInt8 = 0
        return read(STDIN_FILENO, &byte, 1) == 1 ? byte : nil
    }

    /// Liest eine Taste oder `.none` nach etwa 100 ms.
    func readKey() -> Key {
        guard let byte = readByte() else { return .none }
        switch byte {
        case 27:
            guard let next = readByte() else { return .escape }
            if next == UInt8(ascii: "[") || next == UInt8(ascii: "O") {
                switch readByte() {
                case UInt8(ascii: "A"): return .up
                case UInt8(ascii: "B"): return .down
                case UInt8(ascii: "C"): return .right
                case UInt8(ascii: "D"): return .left
                default: return .none
                }
            }
            return .escape
        case 13, 10: return .enter
        case 127, 8: return .backspace
        case 3: return .character("q") // Ctrl-C beendet
        default:
            // UTF-8 vollständig lesen
            var bytes = [byte]
            let extra = byte >= 0xF0 ? 3 : byte >= 0xE0 ? 2 : byte >= 0xC0 ? 1 : 0
            for _ in 0..<extra { if let b = readByte() { bytes.append(b) } }
            if let s = String(bytes: bytes, encoding: .utf8), let c = s.first { return .character(c) }
            return .none
        }
    }

    /// Einfache Eingabezeile in der untersten Zeile. `nil` bei Escape.
    func prompt(_ label: String) -> String? {
        var text = ""
        let row = size.rows
        while true {
            let visible = String(text.suffix(max(10, size.columns - label.count - 2)))
            write("\u{1B}[\(row);1H\u{1B}[2K\u{1B}[7m \(label) \u{1B}[0m \(visible)\u{1B}[?25h")
            switch readKey() {
            case .enter: write("\u{1B}[?25l"); return text
            case .escape: write("\u{1B}[?25l"); return nil
            case .backspace: if !text.isEmpty { text.removeLast() }
            case let .character(c): text.append(c)
            default: break
            }
        }
    }
}

enum ANSI {
    static let clear = "\u{1B}[2J\u{1B}[H"
    static let reset = "\u{1B}[0m"
    static let bold = "\u{1B}[1m"
    static let dim = "\u{1B}[2m"
    static let inverse = "\u{1B}[7m"
    static let highlight = "\u{1B}[30;43m"
    static func move(_ row: Int, _ column: Int) -> String { "\u{1B}[\(row);\(column)H" }
    static func fg(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> String { "\u{1B}[38;2;\(r);\(g);\(b)m" }
    static func bg(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> String { "\u{1B}[48;2;\(r);\(g);\(b)m" }
}
