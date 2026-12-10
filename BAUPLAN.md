# Bauplan Babel-Suite

Arbeitsstand und Spezifikation, damit die Arbeit in Xcode nahtlos weitergehen kann.

## Ziel

macOS-Suite zu *Bibliothek von Babel* und *Galerie von Babel*, alles in Swift:

| Teil | Bibliothek | Galerie |
|---|---|---|
| SwiftUI-App | `Apps/Bibliothek` | `Apps/Galerie` |
| TUI (eine CLI für beides) | `babel bibliothek …` | `babel galerie …` |
| Bildschirmschoner (.saver) | `Savers/BibliothekSaver` | `Savers/GalerieSaver` |

Gemeinsamer Kern: Swift Package `Packages/BabelCore` (Bibliothek `BabelCore`, ausführbares Ziel `babel` für die TUI, Tests).
Xcode-Projekt: `project.yml` für XcodeGen im Wurzelverzeichnis (Apps + Saver binden `BabelCore` als lokales Paket ein). Deployment-Ziel macOS 13. Bundle-ID-Präfix `de.babelsuite`. Ad-hoc-Signatur (`CODE_SIGN_IDENTITY = "-"`). Saver: Ziel-Typ `bundle`, `WRAPPER_EXTENSION = saver`, `NSPrincipalClass` = `@objc`-Name der `ScreenSaverView`-Unterklasse, Framework `ScreenSaver`.

Sprache der Oberfläche und Kommentare: Deutsch.

## Bibliothek: Stand der Recherche

libraryofbabel.info rechnet serverseitig. Basile hat nur ein Beispiel veröffentlicht (github.com/librarianofbabel/libraryofbabel.info-algo, ohne die echten Konstanten). **Exakt gleiche Adressen sind offline unmöglich.** Wir bauen ein gleich aufgebautes, umkehrbares Verfahren (bereits implementiert in `Packages/BabelCore/Sources/BabelCore/Library`):

- Alphabet `abcdefghijklmnopqrstuvwxyz ,.` (29), Seite 40 × 80 = 3200 Zeichen, 4 Wände, 5 Regale, 32 Bände, 410 Seiten, Titel 25 Zeichen.
- Hexagon-Name Basis 36 (`0-9a-z`). Adresse als Text: `<hex>-w<1-4>-s<1-5>-v<1-32>:<1-410>`.
- Ortsnummer N = Hexagon · 262 400 + Seitenindex. Seite = P(N) in ℤ/29^3200.
- P: `rounds` Runden x ↦ a·x + c, dazwischen Ziffern umdrehen. Schlüssel aus `SplitMix64(seed)`. Standard-Seed `0x42_41_42_45_4C` ("BABEL"), 3 Runden. Nutzer kann Seed und Runden ändern.
- `BabelNumber`: 640 Limbs zur Basis 29^5; Multiplikation abgeschnitten; Inverse per Newton/Hensel.
- Suche: exakte Seite (Rest Leerzeichen) oder Text an zufälliger Stelle. Titelsuche per Wiederholung (~205 Versuche im Mittel).
- Texte werden normalisiert (Kleinbuchstaben, ä→ae, ö→oe, ü→ue, ß→ss, Akzente weg, Rest fällt weg).

## Galerie: Algorithmus von galleryofbabel.com (Shawn Pereira)

Läuft dort vollständig im Browser und wurde ausgelesen und geprüft. **Entscheidung (Christian):** Im Repo nur eigene, aus einem Seed erzeugte Tabellen. Die Original-Tabellen werden ausschließlich lokal per Import-Befehl auf dem Mac geholt und nie eingecheckt.

Formate:
- Low-Res: 52 × 52 Pixel, 3 Kanäle, 8 Stufen (3 Bit). Anzeige: Wert << 5. Exhibit-ID = 4056 Zeichen, Alphabet `-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz`, ein Zeichen = zwei Werte (`hoch << 3 | tief`), Werte in Reihenfolge. URL `https://galleryofbabel.com/s/<id>`.
- High-Res: 512 × 512, 3 Kanäle, 256 Stufen. ID = Hex (2 Zeichen pro Wert, klein).
- Pixelreihenfolge flach: Zeile, Spalte, Kanal (RGB).

Die ID kodiert den *Index* (Zustand). Bild = decode(Index), Index = encode(Bild). Nächstes/vorheriges Exponat = Index ± 1, wobei das **letzte** Element die niederwertigste Stelle ist (Überlauf läuft nach vorne, am Ende Umlauf).

Hilfszufall pro Position s (xorshift32, nur erster Aufruf):
```
e = Int32(truncating: s*10); e ^= e << 13; e ^= Int32(bitPattern: UInt32(bitPattern: e) >> 17); e ^= e << 5
rnd = Double(UInt32(bitPattern: e)) / 4294967296
off[s] = s % Int(ceil(rnd * n + 1))          // n = Stufen (8 oder 256)
```
Tabellen: für jeden Schlüssel k in −1…4n eine Permutation `F[k]` von 0..<n und ihre Inverse `I[k]`.

encode (Bild → Index), läuft von hinten:
```
r = -1; i = 0
for s in (0..<count).reversed():
    u = s >= 1 ? o[s-1] : 0          // noch unveränderter Bildwert
    r = r + u + i + off[s]
    o[s] = F[r][o[s]]; r = o[s]
    if s == count-1 { i = o[s] }
```
decode (Index → Bild), läuft von vorne:
```
last = o[count-1]                      // Indexwert, vor der Schleife gemerkt
for s in 0..<count:
    u = s >= 1 ? o[s-1] : 0           // schon umgewandelter Bildwert
    r = (s+1 == count) ? -1 : o[s+1]  // noch Indexwert
    r = r + u + (s == count-1 ? 0 : last) + off[s]
    o[s] = I[r][o[s]]
```
Größter Schlüssel: 3(n−1) + n = 4n − 3, also reichen −1…4n.

Eigene Tabellen: Fisher-Yates mit `SplitMix64(seed ^ n)` je Schlüssel, Inverse dazu.

Import der Originaltabellen (`babel galerie import-tabellen` und Knopf in der Galerie-App): `https://galleryofbabel.com/` laden, Skript `/assets/index-*.js` finden, alle Objektliterale der Form `{0:[…],1:[…],…,"-1":[…]}` parsen, nach Array-Länge (8 bzw. 256) gruppieren. Je Länge gibt es zwei Objekte (Vorwärts und Invers, in dieser Reihenfolge im Bundle, Variablennamen sind minifiziert und ändern sich). Welches Vorwärts ist, per Testvektor entscheiden. Speichern unter `~/Library/Application Support/BabelSuite/gallery-original-tables.json`.

Testvektoren mit Original-Tabellen (SHA-256 über die flachen Werte als Bytes):
- Low-Res, Index ganz 0 → Bild-SHA `760969e79bb8263b42e0f57577ebf401a368740239c15e610dd31ac1be9ac0e6`; erste Werte `6,7,7,0,6,7,7,0,6,7,…`; letzte 12 `4,5,1,0,6,7,5,0,4,5,1,7`.
- Low-Res, Index 0 bis auf letztes Element = 1 → Bild beginnt `6,0,6,0,6,0,…`, letzte 12 `6,6,5,5,6,0,6,1,6,6,3,7`.
- Low-Res, schwarzes Bild → ID beginnt `uIuIuIuI…`, endet `…IvfPIvfPIuqpjTt7uMKz`.
- High-Res, Index ganz 0 → Bild-SHA `ee157274d0475b6353bd03453bc295b63f5ba492aeb2e81f55e2dcc5cf590fb5`; erste Werte `255,28,255,28,255,28,255,28,255,204,67,16,…`.
- High-Res, schwarzes Bild → Index-SHA `8ffcf377dfd97b7ec91ecee7ec08922a1ea3d16e84f10bedc841bdeebbaba5d5`; erste Werte `26,182,206,9,65,84,199,26,45,215,180,101`.

Bild-Upload-Suche wie im Original: Bild auf w × h mit schwarzem Rand einpassen (aspect fit, zentriert), RGB nehmen, für Low-Res `>> 5`, dann encode → ID.

## Frontends (geplant)

- **Bibliothek-App:** Adresse eingeben (Hexagon + Wand/Regal/Band/Seite), Seite 40 × 80 monospaced, Bandtitel, vor/zurück, Zufall, Suche (Text, Modus, Titel) mit Hervorhebung, Adresse kopieren, Einstellungen (Seed, Runden).
- **Galerie-App:** Low-/High-Res umschalten, Bild pixelgenau skaliert, ID (gekürzt) kopieren, ID einfügen, vor/zurück, Zufall, Tour (Index +1 im Takt), Bild per Drag & Drop suchen, PNG exportieren, Tabellenquelle (eigene mit Seed / Original importiert) und Import-Knopf.
- **TUI `babel`:** interaktiv mit Rohmodus-Terminal (Pfeile/n/p blättern, r Zufall, / Suche, g Adresse, q Ende). Galerie mit Halbblöcken `▀` in Truecolor. Nicht-interaktive Unterbefehle: `bibliothek seite <adresse>`, `bibliothek suche "<text>" [--exakt]`, `bibliothek titel "<titel>"`, `galerie zeige <id>`, `galerie suche <bilddatei>`, `galerie import-tabellen`.
- **Bildschirmschoner:** Bibliothek tippt zufällige Seiten Zeichen für Zeichen mit Adresse als Kopfzeile. Galerie zeigt zufällige Low-Res-Exponate mit Überblendung oder läuft als Tour.

## Arbeitsweise

Bauen und Testen über den Xcode-MCP auf Christians Mac, damit er in Xcode zusehen kann.

## Stand (10.12.2026)

Fertig und getestet:
- Xcode-Projekt per XcodeGen (`project.yml`), Schemata je Ziel; alle Ziele bauen. Tests laufen über das Schema `BabelCoreTests` mit dem Testplan `BabelSuite.xctestplan` (XcodeGen übernimmt Paket-Testziele nicht direkt in `testTargets`, deshalb der Testplan). 27 Tests grün.
- Bibliotheks-Kern: kompiliert, 16 Tests grün (BabelNumber, Permutation, Adressen, Hexagon-Umrechnung, Suche exakt/mit Zufall, Titelsuche, Blättern). Erkenntnis: Das letzte Hexagon der Bibliothek ist unvollständig, weil 29^3200 kein Vielfaches von 262 400 ist.
- Galerie-Kern (`Sources/BabelCore/Gallery`): Formate, IDs, encode/decode, Blättern, eigene Seed-Tabellen (Seed "GALERIE"), Importer, Bild einpassen, PNG. 11 Tests grün, inklusive aller Original-Testvektoren nach Import.
- Importer: Der Minifier schreibt Schlüssel wie 1000 als `1e3`; der Parser versteht das. `babel galerie import-tabellen` legt `~/Library/Application Support/BabelSuite/gallery-original-tables.json` an (nie ins Repo).
- Bibliothek-App (`Apps/Bibliothek`): Fenster mit Bandtitel, gekürzter Adresse und Seite 40 × 80 in Monospace (Text auswählbar), untere Leiste mit Wand/Regal/Band/Seite, Werkzeugleiste und Menü „Navigation“ (⌘← ⌘→ blättern, ⌘R Zufall, ⌘L Gehe zu, ⌘F Suchen), Adresse kopieren (⇧⌘C), Seite kopieren (⌥⌘C). Gehe-zu-Blatt: ganze Adresse einfügen oder Hexagon und Ort einzeln. Suche: Text inmitten von Zufall, Seite nur mit diesem Text, Bandtitel; Fundstelle bzw. Titel gelb hervorgehoben; Zeichenzähler nach Normalisierung. Einstellungen (⌘,): Seed als Text bis 8 Zeichen oder `0x…`, Runden 1–10. Alle Rechnungen laufen in `Task.detached`, die letzte Adresse wird gemerkt.
- Galerie-App (`Apps/Galerie`): Low-/High-Res umschalten (⌘1/⌘2), Bild ohne Glättung in ganzzahliger Vergrößerung, gekürzte ID mit Kopieren (⇧⌘C), Einfügen-Blatt (⌘L, auch Links `…/s/<id>`, Format aus der Länge) und Öffnen direkt aus der Zwischenablage (⇧⌘V), vor/zurück (⌘←/⌘→), Zufall (⌘R), Tour (⌘T, Takt in den Einstellungen), Bild per Drag & Drop oder ⌘O suchen, PNG-Export (⌘E; Low-Res zehnfach, High-Res 1:1). Tabellenquelle „Eigene (Seed)“ oder „Original“ (nur wählbar, wenn importiert) mit Knopf „Original importieren“; bei Original + Low-Res zusätzlich „Link kopieren“ zu galleryofbabel.com. Seed in den Einstellungen. Index je Format gemerkt; Rechnen im Hintergrund.
- Bildschirmschoner: `BibliothekSaver` („Bibliothek von Babel.saver“) tippt zufällige Seiten (Standard-Seed) mit etwa 260 Zeichen/s, Kopfzeile mit gekürzter Adresse und Bandtitel, blinkende Schreibmarke, 4 s Pause, dann die nächste Seite (im Hintergrund vorberechnet). `GalerieSaver` („Galerie von Babel.saver“) zeigt alle 6 s ein zufälliges Low-Res-Exponat pixelscharf mit 1,5 s Überblendung; nimmt die Original-Tabellen, wenn sie lesbar sind, sonst die eigenen. Beide hören auf `com.apple.screensaver.willstop`, weil macOS seit 14 `stopAnimation` nicht immer aufruft. Offscreen gerendert und geprüft.
- Installation der Saver: In Xcode das Schema `BibliothekSaver` bzw. `GalerieSaver` bauen, dann im Projektnavigator unter Products die `.saver`-Datei per Rechtsklick „Show in Finder“ und doppelklicken (macOS fragt „für diesen Benutzer installieren“) oder nach `~/Library/Screen Savers/` kopieren. Danach in Systemeinstellungen → Bildschirmschoner auswählen. Nach einem Neubau `legacyScreenSaver` beenden (`killall legacyScreenSaver`), sonst bleibt die alte Version geladen. Ad-hoc-signiert, daher beim ersten Mal ggf. unter Datenschutz & Sicherheit erlauben.
- TUI `babel`: alle Unterbefehle aus dem Plan plus `zufall` und `galerie png`; interaktive Modi für Bibliothek und Galerie (Rohmodus, Halbblöcke in Truecolor). Nicht-interaktive Befehle geprüft. Interaktive Modi am 10.12. in einem Pseudo-Terminal (120 × 50) durchgespielt: Bibliothek blättern (n/p/Pfeile), Zufall, Suche „hallo welt“ (steht danach auf der Seite), q; Galerie mit Original-Tabellen Zufall, vor/zurück, h (High-Res), Tour t an und aus, q. Terminal wird sauber zurückgesetzt (alternativer Bildschirm, Cursor).

Als Nächstes (offen):
- Galerie-App und Bibliothek-App: Bedienung der Blätter (Suche, ID einfügen) und Drag & Drop von Hand prüfen; im Hintergrund per Bedienungshilfen nicht erreichbar.
- Bildschirmschoner einmal installieren und in den Systemeinstellungen ansehen.
- Optional: Bildschirmschoner mit Optionen (Seed, Tempo, Original/Eigene) über `configureSheet`.
