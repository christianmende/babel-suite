import ScreenSaver
import AppKit
import BabelCore

/// Bildschirmschoner „Galerie von Babel“: zeigt zufällige Low-Res-Exponate
/// und blendet weich von einem zum nächsten über.
@objc(GalerieSaverView)
final class GalerieSaverView: ScreenSaverView {
    private static let showDuration: TimeInterval = 6
    private static let fadeDuration: TimeInterval = 1.5

    private var generator: GalleryGenerator?
    private var tablesName = ""
    private var previous: CGImage?
    private var current: CGImage?
    private var upcoming: CGImage?
    private var shownAt = Date.distantPast
    private var isPreparing = false
    private var stopObserver: NSObjectProtocol?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 30.0
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let (set, name) = Self.loadTables()
            let made = GalleryGenerator(format: .lowRes, tableSet: set)
            DispatchQueue.main.async {
                self?.generator = made
                self?.tablesName = name
                self?.prepareNext()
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

    /// Original-Tabellen, falls importiert und lesbar (der Schoner läuft je nach
    /// macOS-Version in einem Container), sonst die eigenen Seed-Tabellen.
    private static func loadTables() -> (GalleryTableSet, String) {
        var candidates = [GalleryTableStore.originalTablesURL]
        if let home = getpwuid(getuid())?.pointee.pw_dir {
            let real = URL(fileURLWithPath: String(cString: home))
                .appendingPathComponent("Library/Application Support/BabelSuite/gallery-original-tables.json")
            candidates.append(real)
        }
        for url in candidates {
            if let set = try? GalleryTableStore.loadOriginal(from: url) { return (set, "Original") }
        }
        return (GalleryTableSet.seeded(GalleryTableSource.standardSeed), "Eigene Tabellen")
    }

    // MARK: - Ablauf

    private func prepareNext() {
        guard let generator, !isPreparing, upcoming == nil else { return }
        isPreparing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let index = generator.randomIndex()
            let image = (try? generator.decode(index: index)).flatMap { GalleryImage.cgImage(levels: $0, format: .lowRes) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isPreparing = false
                self.upcoming = image
                if self.current == nil { self.advance() }
            }
        }
    }

    private func advance() {
        guard let next = upcoming else { return }
        previous = current
        current = next
        upcoming = nil
        shownAt = Date()
        prepareNext()
    }

    override func animateOneFrame() {
        if current != nil, Date().timeIntervalSince(shownAt) > Self.showDuration {
            advance()
        }
        setNeedsDisplay(bounds)
    }

    // MARK: - Zeichnen

    override func draw(_ rect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext, let current else { return }

        let side = CGFloat(GalleryFormat.lowRes.side)
        let available = min(bounds.width, bounds.height) * 0.86
        let factor = max(floor(available / side), 1)
        let edge = side * factor
        let target = CGRect(x: (bounds.width - edge) / 2, y: (bounds.height - edge) / 2, width: edge, height: edge)

        context.interpolationQuality = .none
        let progress = min(Date().timeIntervalSince(shownAt) / Self.fadeDuration, 1)
        if let previous, progress < 1 {
            context.setAlpha(1)
            context.draw(previous, in: target)
        }
        context.setAlpha(CGFloat(progress))
        context.draw(current, in: target)
        context.setAlpha(1)

        if !isPreview {
            let font = NSFont.systemFont(ofSize: max(bounds.height / 90, 10))
            let caption = "Galerie von Babel · \(tablesName)" as NSString
            caption.draw(
                at: NSPoint(x: target.minX, y: target.minY - font.pointSize * 2),
                withAttributes: [.font: font, .foregroundColor: NSColor(white: 0.45, alpha: 1)]
            )
        }
    }
}
