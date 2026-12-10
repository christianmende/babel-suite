import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BabelCore

/// Gespeicherte Einstellungen der Galerie.
enum GallerySettings {
    static let seedKey = "seed"
    static let sourceKey = "tableSource"       // "eigene" oder "original"
    static let formatKey = "format"
    static let tourIntervalKey = "tourInterval"
    static let defaultSeedText = "GALERIE"
    static let defaultTourInterval = 0.5

    /// Seed aus Text: `0x…` ist hexadezimal, sonst bis zu 8 Zeichen als ASCII-Bytes
    /// („GALERIE“ ergibt genau den Standard-Seed der Suite).
    static func seed(from text: String) -> UInt64? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix("0x") {
            return UInt64(trimmed.dropFirst(2).replacingOccurrences(of: "_", with: ""), radix: 16)
        }
        let bytes = Array(trimmed.utf8)
        guard !bytes.isEmpty, bytes.count <= 8 else { return nil }
        return bytes.reduce(0) { $0 << 8 | UInt64($1) }
    }

    static var storedSource: GalleryTableSource {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: sourceKey) == "original", GalleryTableStore.hasOriginalTables {
            return .original
        }
        let text = defaults.string(forKey: seedKey) ?? defaultSeedText
        return .seeded(seed(from: text) ?? GalleryTableSource.standardSeed)
    }
}

/// Zustand des Galeriefensters. Tabellen, Kodieren und Dekodieren laufen im Hintergrund.
@MainActor
final class GalleryModel: ObservableObject {
    @Published private(set) var format: GalleryFormat = .lowRes
    @Published private(set) var source: GalleryTableSource?
    @Published private(set) var image: CGImage?
    @Published private(set) var idString = ""
    @Published private(set) var busyMessage: String?
    @Published private(set) var importStatus: String?
    @Published private(set) var isImporting = false
    @Published private(set) var hasOriginalTables = GalleryTableStore.hasOriginalTables
    @Published private(set) var isTouring = false
    @Published var errorMessage: String?
    @Published var showPasteID = false

    private var generators: [GalleryFormat: GalleryGenerator] = [:]
    private var indices: [GalleryFormat: [UInt8]] = [:]
    private var task: Task<Void, Never>?
    private var tourTask: Task<Void, Never>?

    private struct Shown: @unchecked Sendable {
        var index: [UInt8]
        var id: String
        var image: CGImage
    }

    init() {
        if UserDefaults.standard.string(forKey: GallerySettings.formatKey) == GalleryFormat.highRes.rawValue {
            format = .highRes
        }
    }

    var shortID: String {
        guard idString.count > 24 else { return idString }
        return "\(idString.prefix(10))…\(idString.suffix(10))"
    }

    /// Link zu galleryofbabel.com, nur sinnvoll mit den Original-Tabellen und Low-Res.
    var originalURL: URL? {
        guard source == .original, format == .lowRes, let index = indices[.lowRes] else { return nil }
        return GalleryID.url(for: index)
    }

    // MARK: - Tabellen

    func loadStoredSource() {
        setSource(GallerySettings.storedSource)
    }

    func setSource(_ newSource: GalleryTableSource) {
        if newSource == source { return }
        stopTour()
        task?.cancel()
        busyMessage = "Lade Tabellen …"
        task = Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result<[GalleryFormat: GalleryGenerator], Error> {
                    let set = try GalleryTableSet.load(newSource)
                    var made: [GalleryFormat: GalleryGenerator] = [:]
                    for format in GalleryFormat.allCases {
                        made[format] = GalleryGenerator(format: format, tableSet: set)
                    }
                    return made
                }
            }.value
            guard !Task.isCancelled else { return }
            busyMessage = nil
            switch result {
            case let .success(made):
                generators = made
                source = newSource
                UserDefaults.standard.set(newSource == .original ? "original" : "eigene", forKey: GallerySettings.sourceKey)
                if let index = indices[format] { show(index) } else { random() }
            case let .failure(error):
                errorMessage = String(describing: error)
            }
        }
    }

    func importOriginalTables() {
        guard !isImporting else { return }
        isImporting = true
        importStatus = "Starte Import …"
        Task {
            do {
                try await GalleryImporter.importOriginalTables { message in
                    Task { @MainActor in self.importStatus = message }
                }
                hasOriginalTables = GalleryTableStore.hasOriginalTables
                importStatus = "Import fertig."
                source = nil // erzwingt Neuladen
                setSource(.original)
            } catch {
                importStatus = "Import fehlgeschlagen."
                errorMessage = String(describing: error)
            }
            isImporting = false
        }
    }

    // MARK: - Format und Navigation

    func setFormat(_ newFormat: GalleryFormat) {
        guard newFormat != format else { return }
        stopTour()
        format = newFormat
        UserDefaults.standard.set(newFormat.rawValue, forKey: GallerySettings.formatKey)
        if let index = indices[newFormat] { show(index) } else { random() }
    }

    func random() {
        compute("Ziehe zufälliges Exponat …") { $0.randomIndex() }
    }

    func next() { step(forward: true) }

    func previous() { step(forward: false) }

    /// Der neue Index wird sofort gemerkt, damit schnelles Klicken nichts verschluckt.
    private func step(forward: Bool) {
        guard let generator = generators[format], let current = indices[format] else { return }
        let index = forward ? generator.index(after: current) : generator.index(before: current)
        indices[format] = index
        compute(nil) { _ in index }
    }

    func show(_ index: [UInt8]) {
        compute("Berechne Bild …") { _ in index }
    }

    /// Öffnet eine ID oder einen Link. Das Format ergibt sich aus der Länge.
    func open(id text: String) {
        guard let detected = GalleryID.detectFormat(of: text) else {
            errorMessage = "Das ist keine gültige ID: Low-Res hat \(GalleryID.length(for: .lowRes)) Zeichen, High-Res \(GalleryID.length(for: .highRes))."
            return
        }
        do {
            let index = try GalleryID.index(from: text, format: detected)
            stopTour()
            if detected != format {
                format = detected
                UserDefaults.standard.set(detected.rawValue, forKey: GallerySettings.formatKey)
            }
            show(index)
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func pasteID() {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            errorMessage = "In der Zwischenablage ist kein Text."
            return
        }
        open(id: text)
    }

    // MARK: - Bildsuche

    /// Sucht das Exponat zu einem Bild: einpassen mit schwarzem Rand, dann kodieren.
    func search(imageAt url: URL) {
        stopTour()
        compute("Suche Exponat zum Bild …") { generator in
            try generator.encode(image: GalleryImage.levels(fromImageAt: url, format: generator.format))
        }
    }

    func search(image cgImage: CGImage) {
        stopTour()
        let box = UncheckedBox(cgImage)
        compute("Suche Exponat zum Bild …") { generator in
            try generator.encode(image: GalleryImage.levels(from: box.value, format: generator.format))
        }
    }

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in self.search(imageAt: url) }
            }
            return true
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data, let image = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                else { return }
                let box = UncheckedBox(image)
                Task { @MainActor in self.search(image: box.value) }
            }
            return true
        }
        return false
    }

    func chooseImageForSearch() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Bild wählen: Die Galerie sucht das Exponat, das genau dieses Bild zeigt."
        if panel.runModal() == .OK, let url = panel.url { search(imageAt: url) }
    }

    // MARK: - Kopieren und Export

    func copyID() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(idString, forType: .string)
    }

    func copyLink() {
        guard let url = originalURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }

    func exportPNG() {
        guard let image else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Exponat-\(idString.prefix(12)).png"
        let factor = format == .lowRes ? 10 : 1
        panel.message = format == .lowRes
            ? "Low-Res wird pixelgenau auf das Zehnfache vergrößert (520 × 520)."
            : "High-Res wird in Originalgröße gespeichert (512 × 512)."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let output = factor == 1 ? image : (GalleryImage.scaled(image, factor: factor) ?? image)
            try GalleryImage.writePNG(output, to: url)
        } catch {
            errorMessage = String(describing: error)
        }
    }

    // MARK: - Tour

    func toggleTour() {
        isTouring ? stopTour() : startTour()
    }

    func startTour() {
        guard !isTouring else { return }
        isTouring = true
        tourTask = Task {
            while !Task.isCancelled {
                let stored = UserDefaults.standard.double(forKey: GallerySettings.tourIntervalKey)
                let interval = stored > 0 ? stored : GallerySettings.defaultTourInterval
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled else { break }
                next()
            }
        }
    }

    func stopTour() {
        tourTask?.cancel()
        tourTask = nil
        isTouring = false
    }

    // MARK: - Hintergrundarbeit

    private func compute(_ message: String?, _ makeIndex: @escaping @Sendable (GalleryGenerator) throws -> [UInt8]) {
        guard let generator = generators[format] else { return }
        task?.cancel()
        busyMessage = message
        task = Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result<Shown, Error> {
                    let index = try makeIndex(generator)
                    let levels = try generator.decode(index: index)
                    guard let image = GalleryImage.cgImage(levels: levels, format: generator.format) else {
                        throw GalleryError.imageUnreadable
                    }
                    return Shown(index: index, id: GalleryID.string(from: index, format: generator.format), image: image)
                }
            }.value
            guard !Task.isCancelled else { return }
            busyMessage = nil
            switch result {
            case let .success(shown):
                guard generator.format == format else { return }
                indices[format] = shown.index
                idString = shown.id
                image = shown.image
            case let .failure(error):
                stopTour()
                errorMessage = String(describing: error)
            }
        }
    }
}

/// Reicht ein CGImage über Thread-Grenzen (CGImage ist unveränderlich).
struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}
