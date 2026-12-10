import SwiftUI
import BabelCore

@main
struct GalerieApp: App {
    @StateObject private var model = GalleryModel()

    var body: some Scene {
        Window("Galerie von Babel", id: "galerie") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 640, minHeight: 640)
        }
        .commands {
            CommandMenu("Exponat") {
                Button("Vorheriges") { model.previous() }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Nächstes") { model.next() }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                Button("Zufällig") { model.random() }
                    .keyboardShortcut("r", modifiers: .command)
                Button(model.isTouring ? "Tour anhalten" : "Tour starten") { model.toggleTour() }
                    .keyboardShortcut("t", modifiers: .command)
                Divider()
                Button("Low-Res (52 × 52)") { model.setFormat(.lowRes) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("High-Res (512 × 512)") { model.setFormat(.highRes) }
                    .keyboardShortcut("2", modifiers: .command)
                Divider()
                Button("Bild suchen …") { model.chooseImageForSearch() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("Als PNG exportieren …") { model.exportPNG() }
                    .keyboardShortcut("e", modifiers: .command)
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("ID kopieren") { model.copyID() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                Button("ID aus Zwischenablage öffnen") { model.pasteID() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                Button("ID eingeben …") { model.showPasteID = true }
                    .keyboardShortcut("l", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}
