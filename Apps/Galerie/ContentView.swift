import SwiftUI
import UniformTypeIdentifiers
import BabelCore

struct ContentView: View {
    @EnvironmentObject private var model: GalleryModel
    @State private var isDropTarget = false

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            PixelImage(image: model.image, side: model.format.side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .overlay {
                    if isDropTarget {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.accentColor, lineWidth: 4)
                            .padding(6)
                    }
                }
                .onDrop(of: [.fileURL, .image], isTargeted: $isDropTarget) { model.handleDrop($0) }
            Divider()
            idBar
        }
        .overlay {
            if let message = model.busyMessage {
                ProgressView(message)
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .toolbar { toolbar }
        .sheet(isPresented: $model.showPasteID) { PasteIDSheet() }
        .alert("Fehler", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onAppear { model.loadStoredSource() }
    }

    /// Format und Tabellenquelle.
    private var controls: some View {
        HStack(spacing: 16) {
            Picker("Format", selection: Binding(get: { model.format }, set: { model.setFormat($0) })) {
                ForEach(GalleryFormat.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()

            Picker("Tabellen", selection: Binding(
                get: { model.source == .original ? "original" : "eigene" },
                set: { $0 == "original" ? model.setSource(.original) : model.setSource(GallerySettings.storedSeededSource) }
            )) {
                Text("Eigene (Seed)").tag("eigene")
                Text("Original").tag("original").disabled(!model.hasOriginalTables)
            }
            .fixedSize()
            .help(model.source?.displayName ?? "")

            Button {
                model.importOriginalTables()
            } label: {
                Label("Original importieren", systemImage: "arrow.down.circle")
            }
            .disabled(model.isImporting)
            .help("Lädt die Tabellen von galleryofbabel.com und legt sie nur lokal in Application Support ab.")

            if let status = model.importStatus {
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// Gekürzte ID mit Kopieren und Einfügen.
    private var idBar: some View {
        HStack(spacing: 12) {
            Text("ID").foregroundColor(.secondary)
            Text(model.shortID)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .help("\(model.idString.count) Zeichen")
            Button { model.copyID() } label: { Label("Kopieren", systemImage: "doc.on.doc") }
            Button { model.showPasteID = true } label: { Label("Einfügen …", systemImage: "doc.on.clipboard") }
            if model.originalURL != nil {
                Button { model.copyLink() } label: { Label("Link kopieren", systemImage: "link") }
                    .help("Link zu diesem Exponat auf galleryofbabel.com")
            }
            Spacer()
            Text("Bild hierher ziehen, um es zu suchen")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.previous() } label: { Label("Zurück", systemImage: "chevron.left") }
                .help("Vorheriges Exponat, Index − 1 (⌘←)")
            Button { model.next() } label: { Label("Vor", systemImage: "chevron.right") }
                .help("Nächstes Exponat, Index + 1 (⌘→)")
        }
        ToolbarItemGroup {
            Button { model.random() } label: { Label("Zufall", systemImage: "dice") }
                .help("Zufälliges Exponat (⌘R)")
            Button { model.toggleTour() } label: {
                Label(model.isTouring ? "Tour anhalten" : "Tour", systemImage: model.isTouring ? "pause.fill" : "play.fill")
            }
            .help("Tour: Index + 1 im Takt (⌘T)")
            Button { model.chooseImageForSearch() } label: { Label("Bild suchen", systemImage: "photo.badge.magnifyingglass") }
                .help("Exponat zu einem Bild suchen (⌘O)")
            Button { model.exportPNG() } label: { Label("PNG exportieren", systemImage: "square.and.arrow.up") }
                .help("Als PNG speichern (⌘E)")
        }
    }
}

/// Zeigt das Bild ohne Glättung, möglichst in ganzzahliger Vergrößerung.
struct PixelImage: View {
    let image: CGImage?
    let side: Int

    var body: some View {
        GeometryReader { geometry in
            if let image {
                let available = min(geometry.size.width, geometry.size.height) - 16
                let factor = floor(available / CGFloat(side))
                let edge = factor >= 1 ? factor * CGFloat(side) : max(available, 1)
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: edge, height: edge)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
        }
    }
}

/// ID oder Link eingeben bzw. aus der Zwischenablage holen.
struct PasteIDSheet: View {
    @EnvironmentObject private var model: GalleryModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ID einfügen").font(.title2.bold())
            Text("Low-Res: \(GalleryID.length(for: .lowRes)) Zeichen oder Link …/s/<id>. High-Res: \(GalleryID.length(for: .highRes)) Hex-Zeichen.")
                .font(.caption)
                .foregroundColor(.secondary)
            TextEditor(text: $text)
                .font(.system(size: 11, design: .monospaced))
                .frame(height: 160)
                .border(Color.secondary.opacity(0.4))
            Text("\(text.trimmingCharacters(in: .whitespacesAndNewlines).count) Zeichen")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack {
                Button("Aus Zwischenablage") {
                    text = NSPasteboard.general.string(forType: .string) ?? ""
                }
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Öffnen") {
                    model.open(id: text)
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}

/// Einstellungen: Seed der eigenen Tabellen und Takt der Tour.
struct SettingsView: View {
    @EnvironmentObject private var model: GalleryModel
    @AppStorage(GallerySettings.seedKey) private var seedText = GallerySettings.defaultSeedText
    @AppStorage(GallerySettings.tourIntervalKey) private var tourInterval = GallerySettings.defaultTourInterval
    @State private var draftSeed = ""

    private var seedValid: Bool { GallerySettings.seed(from: draftSeed) != nil }

    var body: some View {
        Form {
            Section("Eigene Tabellen") {
                TextField("Seed", text: $draftSeed)
                    .font(.system(.body, design: .monospaced))
                Text(seedValid
                     ? String(format: "= 0x%llX", GallerySettings.seed(from: draftSeed)!)
                     : "Text mit 1–8 Zeichen oder hexadezimal mit 0x …")
                    .font(.caption)
                    .foregroundColor(seedValid ? .secondary : .red)
                HStack {
                    Button("Standard") { draftSeed = GallerySettings.defaultSeedText }
                    Spacer()
                    Button("Anwenden") {
                        seedText = draftSeed
                        if model.source != .original { model.setSource(GallerySettings.storedSeededSource) }
                    }
                    .disabled(!seedValid || draftSeed == seedText)
                }
            }
            Section("Tour") {
                Slider(value: $tourInterval, in: 0.05...3) {
                    Text("Takt: \(tourInterval, specifier: "%.2f") s")
                }
            }
            Section("Original-Tabellen") {
                Text(GalleryTableStore.hasOriginalTables
                     ? "Importiert, liegen in \(GalleryTableStore.originalTablesURL.path)"
                     : "Nicht importiert. Knopf „Original importieren“ im Fenster.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear { draftSeed = seedText }
    }
}

extension GallerySettings {
    static var storedSeededSource: GalleryTableSource {
        let text = UserDefaults.standard.string(forKey: seedKey) ?? defaultSeedText
        return .seeded(seed(from: text) ?? GalleryTableSource.standardSeed)
    }
}
