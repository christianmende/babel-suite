import SwiftUI
import BabelCore

@main
struct BibliothekApp: App {
    @StateObject private var model = LibraryModel()

    var body: some Scene {
        Window("Bibliothek von Babel", id: "bibliothek") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 820, minHeight: 640)
        }
        .commands {
            CommandMenu("Navigation") {
                Button("Vorherige Seite") { model.previous() }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Nächste Seite") { model.next() }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                Divider()
                Button("Zufällige Seite") { model.random() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Gehe zu Adresse …") { model.showGoTo = true }
                    .keyboardShortcut("l", modifiers: .command)
                Button("Suchen …") { model.showSearch = true }
                    .keyboardShortcut("f", modifiers: .command)
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Adresse kopieren") { model.copyAddress() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Seite kopieren") { model.copyPage() }
                    .keyboardShortcut("c", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView()
        }
    }
}
