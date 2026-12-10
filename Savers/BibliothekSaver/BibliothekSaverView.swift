import ScreenSaver
import AppKit
import BabelCore

/// Bildschirmschoner „Bibliothek von Babel“: tippt zufällige Seiten Zeichen für Zeichen,
/// mit Adresse und Bandtitel als Kopfzeile.
@objc(BibliothekSaverView)
final class BibliothekSaverView: ScreenSaverView {
    private struct Sheet {
        var header: String
        var lines: [String]
    }

    private static let charactersPerSecond = 260.0
    private static let pauseAfterPage: TimeInterval = 4

    private var generator: LibraryGenerator?
    private var current: Sheet?
    private var upcoming: Sheet?
    private var typed = 0
    private var pageFinishedAt: Date?
    private var isPreparing = false
    private var lastFrame = Date()
    private var stopObserver: NSObjectProtocol?

    private let paperColor = NSColor(calibratedRed: 0.93, green: 0.88, blue: 0.74, alpha: 1)
    private let headerColor = NSColor(calibratedRed: 0.62, green: 0.56, blue: 0.44, alpha: 1)

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 30.0
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let made = LibraryGenerator(configuration: .standard)
            DispatchQueue.main.async {
                self?.generator = made
                self?.prepareNextPage()
            }
        }
        // Seit macOS 14 ruft legacyScreenSaver stopAnimation nicht immer auf.
        stopObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screensaver.willstop"), object: nil, queue: .main
        ) { [weak self] _ in self?.stopAnimation() }
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    deinit {
        if let stopObserver { DistributedNotificationCenter.default().removeObserver(stopObserver) }
    }

    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }

    override func startAnimation() {
        super.startAnimation()
        lastFrame = Date()
    }

    // MARK: - Ablauf

    /// Berechnet die nächste zufällige Seite im Hintergrund.
    private func prepareNextPage() {
        guard let generator, !isPreparing, upcoming == nil else { return }
        isPreparing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let address = generator.randomAddress()
            let page = (try? generator.page(at: address)) ?? ""
            let title = (try? generator.title(at: address)) ?? ""
            let sheet = Sheet(
                header: "\(address.shortDescription(keep: 6))   „\(title.trimmingCharacters(in: .whitespaces))“",
                lines: LibraryText.lines(of: page)
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.isPreparing = false
                self.upcoming = sheet
                if self.current == nil { self.turnPage() }
            }
        }
    }

    private func turnPage() {
        guard let next = upcoming else { return }
        current = next
        upcoming = nil
        typed = 0
        pageFinishedAt = nil
        prepareNextPage()
    }

    override func animateOneFrame() {
        let now = Date()
        let elapsed = min(now.timeIntervalSince(lastFrame), 0.25)
        lastFrame = now

        if current != nil {
            let total = LibraryGeometry.pageLength
            if typed < total {
                typed = min(total, typed + max(1, Int((elapsed * Self.charactersPerSecond).rounded())))
                if typed == total { pageFinishedAt = now }
            } else if let finished = pageFinishedAt, now.timeIntervalSince(finished) > Self.pauseAfterPage {
                turnPage()
            }
        }
        setNeedsDisplay(bounds)
    }

    // MARK: - Zeichnen

    override func draw(_ rect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let sheet = current else { return }

        let columns = CGFloat(LibraryGeometry.charactersPerLine)
        let rows = CGFloat(LibraryGeometry.linesPerPage + 2) // Kopfzeile und Abstand
        // Schriftgröße so wählen, dass 80 × 42 Zeichen mit Rand hineinpassen.
        let probe = NSFont.monospacedSystemFont(ofSize: 100, weight: .regular)
        let advance = ("M" as NSString).size(withAttributes: [.font: probe]).width / 100
        let lineFactor: CGFloat = 1.25
        let size = floor(min(bounds.width * 0.9 / (columns * advance), bounds.height * 0.9 / (rows * lineFactor)) * 10) / 10
        let font = NSFont.monospacedSystemFont(ofSize: max(size, 2), weight: .regular)
        let lineHeight = font.pointSize * lineFactor
        let blockWidth = columns * advance * font.pointSize
        let blockHeight = rows * lineHeight
        let left = (bounds.width - blockWidth) / 2
        var y = (bounds.height + blockHeight) / 2 - lineHeight

        let headerAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: headerColor]
        let header = sheet.header.count > LibraryGeometry.charactersPerLine
            ? String(sheet.header.prefix(LibraryGeometry.charactersPerLine - 1)) + "…"
            : sheet.header
        (header as NSString).draw(at: NSPoint(x: left, y: y), withAttributes: headerAttributes)
        y -= lineHeight * 2

        let textAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: paperColor]
        var remaining = typed
        var cursor: NSPoint?
        for line in sheet.lines {
            guard remaining > 0 else {
                cursor = cursor ?? NSPoint(x: left, y: y)
                break
            }
            let visible = String(line.prefix(remaining))
            (visible as NSString).draw(at: NSPoint(x: left, y: y), withAttributes: textAttributes)
            if remaining < line.count {
                cursor = NSPoint(x: left + CGFloat(visible.count) * advance * font.pointSize, y: y)
            }
            remaining -= line.count
            y -= lineHeight
        }

        // Blinkende Schreibmarke an der aktuellen Stelle.
        if let cursor, Int(Date().timeIntervalSinceReferenceDate * 2) % 2 == 0 {
            paperColor.withAlphaComponent(0.8).setFill()
            NSRect(x: cursor.x, y: cursor.y + font.descender, width: advance * font.pointSize, height: font.pointSize).fill()
        }
    }
}
