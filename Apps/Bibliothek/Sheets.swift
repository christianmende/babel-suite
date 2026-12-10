import SwiftUI
import BabelCore

/// Adresse eingeben: ganze Adresse einfügen oder Hexagon und Ort einzeln.
struct GoToSheet: View {
    @EnvironmentObject private var model: LibraryModel
    @Environment(\.dismiss) private var dismiss

    @State private var pasted = ""
    @State private var hexagon = ""
    @State private var wall = 1
    @State private var shelf = 1
    @State private var volume = 1
    @State private var page = 1
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Gehe zu Adresse").font(.title2.bold())

            HStack {
                TextField("Adresse einfügen, z. B. 3f9a…-w1-s2-v3:4", text: $pasted)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit(takePasted)
                Button("Übernehmen", action: takePasted)
            }

            Text("Hexagon (Ziffern 0–9 und a–z)").font(.headline)
            TextEditor(text: $hexagon)
                .font(.system(size: 11, design: .monospaced))
                .frame(height: 140)
                .border(Color.secondary.opacity(0.4))

            HStack(spacing: 16) {
                Picker("Wand", selection: $wall) { ForEach(1...LibraryGeometry.walls, id: \.self) { Text("\($0)").tag($0) } }
                Picker("Regal", selection: $shelf) { ForEach(1...LibraryGeometry.shelvesPerWall, id: \.self) { Text("\($0)").tag($0) } }
                Picker("Band", selection: $volume) { ForEach(1...LibraryGeometry.volumesPerShelf, id: \.self) { Text("\($0)").tag($0) } }
                Stepper("Seite \(page)", value: $page, in: 1...LibraryGeometry.pagesPerVolume)
            }
            .fixedSize()

            if let problem {
                Text(problem).foregroundColor(.red)
            }

            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Öffnen", action: open).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620)
        .onAppear {
            guard let a = model.address else { return }
            hexagon = a.hexagon; wall = a.wall; shelf = a.shelf; volume = a.volume; page = a.page
        }
    }

    private func takePasted() {
        guard let a = LibraryAddress(pasted) else {
            problem = "Das ist keine gültige Adresse (Form: hexagon-w1-s1-v1:1)."
            return
        }
        hexagon = a.hexagon; wall = a.wall; shelf = a.shelf; volume = a.volume; page = a.page
        problem = nil
    }

    private func open() {
        let clean = hexagon.lowercased().filter { !$0.isWhitespace }
        let address = LibraryAddress(hexagon: clean, wall: wall, shelf: shelf, volume: volume, page: page)
        if let error = address.validate() {
            problem = error.description
            return
        }
        model.go(to: address)
        dismiss()
    }
}

/// Suche nach Text (zwei Modi) oder nach einem Bandtitel.
struct SearchSheet: View {
    @EnvironmentObject private var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("searchKind") private var kind = LibrarySearchKind.textRandom
    @State private var text = ""

    private var normalizedCount: Int { LibraryText.normalize(text).count }
    private var tooLong: Bool { normalizedCount > kind.limit }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Suchen").font(.title2.bold())
            Picker("Art", selection: $kind) {
                ForEach(LibrarySearchKind.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.radioGroup)

            TextEditor(text: $text)
                .font(.system(size: 13, design: .monospaced))
                .frame(height: kind == .title ? 50 : 160)
                .border(Color.secondary.opacity(0.4))

            Text("\(normalizedCount) / \(kind.limit) Zeichen nach Normalisierung (a–z, Leerzeichen, Komma, Punkt; ä → ae, ß → ss)")
                .font(.caption)
                .foregroundColor(tooLong ? .red : .secondary)

            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Suchen") {
                    model.search(text, kind: kind)
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(normalizedCount == 0 || tooLong)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}

/// Einstellungen: Seed und Runden. Andere Werte ergeben eine andere Bibliothek.
struct SettingsView: View {
    @AppStorage(LibrarySettings.seedKey) private var seedText = LibrarySettings.defaultSeedText
    @AppStorage(LibrarySettings.roundsKey) private var rounds = LibrarySettings.defaultRounds
    @State private var draftSeed = ""
    @State private var draftRounds = LibrarySettings.defaultRounds

    private var seedValid: Bool { LibrarySettings.seed(from: draftSeed) != nil }

    var body: some View {
        Form {
            TextField("Seed", text: $draftSeed)
                .font(.system(.body, design: .monospaced))
            Text(seedValid
                 ? String(format: "= 0x%llX", LibrarySettings.seed(from: draftSeed)!)
                 : "Text mit 1–8 Zeichen oder hexadezimal mit 0x …")
                .font(.caption)
                .foregroundColor(seedValid ? .secondary : .red)
            Stepper("Runden: \(draftRounds)", value: $draftRounds, in: 1...10)
            Text("Anderer Seed oder andere Runden ergeben eine völlig andere Bibliothek. Gespeicherte Adressen zeigen dann andere Seiten.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Standard") {
                    draftSeed = LibrarySettings.defaultSeedText
                    draftRounds = LibrarySettings.defaultRounds
                }
                Spacer()
                Button("Anwenden") {
                    seedText = draftSeed
                    rounds = draftRounds
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!seedValid || (draftSeed == seedText && draftRounds == rounds))
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            draftSeed = seedText
            draftRounds = rounds
        }
    }
}
