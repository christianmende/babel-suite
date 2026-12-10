import SwiftUI
import BabelCore

struct ContentView: View {
    @EnvironmentObject private var model: LibraryModel
    @AppStorage(LibrarySettings.seedKey) private var seedText = LibrarySettings.defaultSeedText
    @AppStorage(LibrarySettings.roundsKey) private var rounds = LibrarySettings.defaultRounds

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView([.vertical, .horizontal]) {
                PageText(page: model.page, highlight: model.highlight)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .background(Color(nsColor: .textBackgroundColor))
            Divider()
            LocationBar()
        }
        .overlay {
            if let message = model.busyMessage {
                ProgressView(message)
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .toolbar { toolbar }
        .sheet(isPresented: $model.showGoTo) { GoToSheet() }
        .sheet(isPresented: $model.showSearch) { SearchSheet() }
        .alert("Fehler", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onAppear { applySettings() }
        .onChange(of: seedText) { _ in applySettings() }
        .onChange(of: rounds) { _ in applySettings() }
    }

    private func applySettings() {
        model.reconfigure(LibrarySettings.configuration(seedText: seedText, rounds: rounds))
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text(model.title.isEmpty ? " " : model.title)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 6)
                .background(model.titleHighlighted ? Color.yellow.opacity(0.6) : Color.clear)
                .textSelection(.enabled)
                .help("Bandtitel")
            if let address = model.address {
                Text(address.shortDescription())
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
                    .help("Adresse (gekürzt). Volle Adresse über „Adresse kopieren“.")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.previous() } label: { Label("Zurück", systemImage: "chevron.left") }
                .help("Vorherige Seite (⌘←)")
            Button { model.next() } label: { Label("Vor", systemImage: "chevron.right") }
                .help("Nächste Seite (⌘→)")
        }
        ToolbarItemGroup {
            Button { model.random() } label: { Label("Zufall", systemImage: "dice") }
                .help("Zufällige Seite (⌘R)")
            Button { model.showGoTo = true } label: { Label("Gehe zu", systemImage: "signpost.right") }
                .help("Adresse eingeben (⌘L)")
            Button { model.showSearch = true } label: { Label("Suchen", systemImage: "magnifyingglass") }
                .help("Text oder Titel suchen (⌘F)")
            Button { model.copyAddress() } label: { Label("Adresse kopieren", systemImage: "doc.on.doc") }
                .help("Volle Adresse kopieren (⇧⌘C)")
        }
    }
}

/// Die Seite: 40 Zeilen zu 80 Zeichen, Fundstelle gelb hinterlegt.
struct PageText: View {
    let page: String
    let highlight: Range<Int>?

    var body: some View {
        Text(attributed)
            .font(.system(size: 13, design: .monospaced))
            .lineSpacing(2)
            .textSelection(.enabled)
            .fixedSize()
    }

    private var attributed: AttributedString {
        let characters = Array(page)
        let width = LibraryGeometry.charactersPerLine
        var result = AttributedString()
        var start = 0
        while start < characters.count {
            let end = min(start + width, characters.count)
            var parts: [(Range<Int>, Bool)] = [(start..<end, false)]
            if let h = highlight, h.overlaps(start..<end) {
                let a = max(h.lowerBound, start), b = min(h.upperBound, end)
                parts = [(start..<a, false), (a..<b, true), (b..<end, false)]
            }
            for (range, marked) in parts where !range.isEmpty {
                var piece = AttributedString(String(characters[range]))
                if marked {
                    piece.backgroundColor = .yellow
                    piece.foregroundColor = .black
                }
                result += piece
            }
            if end < characters.count { result += AttributedString("\n") }
            start = end
        }
        return result
    }
}

/// Untere Leiste: Wand, Regal, Band und Seite direkt wählen.
struct LocationBar: View {
    @EnvironmentObject private var model: LibraryModel

    var body: some View {
        HStack(spacing: 16) {
            if let address = model.address {
                picker("Wand", \.wall, 1...LibraryGeometry.walls)
                picker("Regal", \.shelf, 1...LibraryGeometry.shelvesPerWall)
                picker("Band", \.volume, 1...LibraryGeometry.volumesPerShelf)
                Stepper("Seite \(address.page) von \(LibraryGeometry.pagesPerVolume)",
                        value: binding(\.page), in: 1...LibraryGeometry.pagesPerVolume)
                Spacer()
                Text("Hexagon: \(address.hexagon.count) Stellen")
                    .foregroundColor(.secondary)
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func picker(_ label: String, _ keyPath: WritableKeyPath<LibraryAddress, Int>, _ range: ClosedRange<Int>) -> some View {
        Picker(label, selection: binding(keyPath)) {
            ForEach(Array(range), id: \.self) { Text("\($0)").tag($0) }
        }
        .fixedSize()
    }

    private func binding(_ keyPath: WritableKeyPath<LibraryAddress, Int>) -> Binding<Int> {
        Binding(
            get: { model.address?[keyPath: keyPath] ?? 1 },
            set: { value in
                guard var address = model.address else { return }
                address[keyPath: keyPath] = value
                model.go(to: address)
            }
        )
    }
}
