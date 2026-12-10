import SwiftUI
import AppKit
import BabelCore

/// Gespeicherte Einstellungen der Bibliothek (Seed und Runden).
enum LibrarySettings {
    static let seedKey = "seed"
    static let roundsKey = "rounds"
    static let lastAddressKey = "lastAddress"
    static let defaultSeedText = "BABEL"
    static let defaultRounds = LibraryConfiguration.standard.rounds

    /// Seed aus Text: `0x…` ist hexadezimal, sonst bis zu 8 Zeichen als ASCII-Bytes
    /// („BABEL“ ergibt genau den Standard-Seed 0x424142454C).
    static func seed(from text: String) -> UInt64? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix("0x") {
            return UInt64(trimmed.dropFirst(2).replacingOccurrences(of: "_", with: ""), radix: 16)
        }
        let bytes = Array(trimmed.utf8)
        guard !bytes.isEmpty, bytes.count <= 8 else { return nil }
        return bytes.reduce(0) { $0 << 8 | UInt64($1) }
    }

    static func configuration(seedText: String, rounds: Int) -> LibraryConfiguration {
        LibraryConfiguration(
            seed: seed(from: seedText) ?? LibraryConfiguration.standard.seed,
            rounds: min(max(rounds, 1), 10)
        )
    }
}

/// Art der Suche in der App.
enum LibrarySearchKind: String, CaseIterable, Identifiable {
    case textRandom, textExact, title
    var id: Self { self }

    var label: String {
        switch self {
        case .textRandom: return "Text inmitten zufälliger Zeichen"
        case .textExact: return "Seite enthält nur diesen Text"
        case .title: return "Bandtitel"
        }
    }

    var limit: Int { self == .title ? LibraryGeometry.titleLength : LibraryGeometry.pageLength }
}

/// Zustand des Bibliotheksfensters. Rechnet im Hintergrund, zeigt auf dem Main-Thread.
@MainActor
final class LibraryModel: ObservableObject {
    @Published private(set) var address: LibraryAddress?
    @Published private(set) var page = ""
    @Published private(set) var title = ""
    @Published private(set) var highlight: Range<Int>?
    @Published private(set) var titleHighlighted = false
    @Published private(set) var busyMessage: String?
    @Published var errorMessage: String?
    @Published var showGoTo = false
    @Published var showSearch = false

    private var generator: LibraryGenerator?
    private var task: Task<Void, Never>?

    private struct Target: Sendable {
        var address: LibraryAddress
        var highlight: Range<Int>? = nil
        var titleHit = false
    }

    private struct Loaded: Sendable {
        var target: Target
        var page: String
        var title: String
    }

    // MARK: - Einstellungen

    /// Baut den Generator neu (Schlüssel brauchen etwas Rechenzeit) und lädt die Seite neu.
    func reconfigure(_ configuration: LibraryConfiguration) {
        if generator?.configuration == configuration { return }
        task?.cancel()
        busyMessage = "Baue Bibliothek …"
        let start = address ?? UserDefaults.standard.string(forKey: LibrarySettings.lastAddressKey).flatMap(LibraryAddress.init)
        task = Task {
            let made = await Task.detached(priority: .userInitiated) { LibraryGenerator(configuration: configuration) }.value
            guard !Task.isCancelled else { return }
            generator = made
            busyMessage = nil
            if let start { go(to: start) } else { random() }
        }
    }

    // MARK: - Navigation

    func go(to address: LibraryAddress) {
        load("Berechne Seite …") { _ in Target(address: address) }
    }

    func next() {
        guard let current = address else { return }
        load("Blättere …") { Target(address: try $0.address(after: current)) }
    }

    func previous() {
        guard let current = address else { return }
        load("Blättere …") { Target(address: try $0.address(before: current)) }
    }

    func random() {
        load("Ziehe zufällige Seite …") { Target(address: $0.randomAddress()) }
    }

    func search(_ text: String, kind: LibrarySearchKind) {
        switch kind {
        case .title:
            load("Suche Band mit diesem Titel …") { Target(address: try $0.searchTitle(text), titleHit: true) }
        case .textExact, .textRandom:
            let mode: LibrarySearchMode = kind == .textExact ? .exactPage : .randomSurrounding
            load("Suche Seite …") {
                let result = try $0.search(text, mode: mode)
                return Target(address: result.address, highlight: result.matchRange)
            }
        }
    }

    func copyAddress() {
        guard let address else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address.description, forType: .string)
    }

    func copyPage() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(LibraryText.lines(of: page).joined(separator: "\n"), forType: .string)
    }

    // MARK: - Hintergrundarbeit

    private func load(_ message: String, _ resolve: @escaping @Sendable (LibraryGenerator) throws -> Target) {
        guard let generator else { return }
        task?.cancel()
        busyMessage = message
        task = Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result<Loaded, Error> {
                    let target = try resolve(generator)
                    return Loaded(
                        target: target,
                        page: try generator.page(at: target.address),
                        title: try generator.title(at: target.address)
                    )
                }
            }.value
            guard !Task.isCancelled else { return }
            busyMessage = nil
            switch result {
            case let .success(loaded):
                address = loaded.target.address
                highlight = loaded.target.highlight
                titleHighlighted = loaded.target.titleHit
                page = loaded.page
                title = loaded.title
                UserDefaults.standard.set(loaded.target.address.description, forKey: LibrarySettings.lastAddressKey)
            case let .failure(error):
                errorMessage = String(describing: error)
            }
        }
    }
}
