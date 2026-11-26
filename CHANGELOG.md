# Changelog

> 🇩🇪 [Deutsch](#-deutsch) | 🇬🇧 [English](#-english)

Alle wesentlichen Änderungen an diesem Projekt werden hier dokumentiert.
All notable changes to this project are documented here.

---

## 🇩🇪 Deutsch

### [1.0.0] - 2026-11-26

#### Hinzugefügt
- Erste Veröffentlichung des WEM-LogAnalyzer als PowerShell-WinForms-GUI
- Übersicht mit Kennzahlen, Fehler- und Warnungsliste sowie Fehler-Ursachen
- Eigene Bereiche je WEM-Funktion: Anwendungen, Netzlaufwerke, Dateisystem, Externe Aufgaben
- Registerkarten für Angewendete Aktionen und Ausgeschlossene Aktionen
- Filter-Ansicht für Filter-Einträge und Event-Trigger
- Agent-Einstellungen: Agent-Optionen, Erweiterte Optionen, Spezialordner und Startup-Werte mit Kategorien
- Bereiche und Zeitleiste der Verarbeitungsphasen
- Alle Einträge mit Suche, Schnellfilter nach Status und Detailfenster per Doppelklick
- Auswahl einzelner Aktualisierungsläufe (Refresh-Runs) im Log
- Vergleich zweier WEM-Logs
- Export als HTML-Bericht und CSV (Semikolon getrennt)
- Automatisches Laden eines Logs aus `D:\WEMLog\%username%.log` (Pfad anpassbar)
- Auswahlfeld für `*_wem.log`-Dateien aus einer Freigabe; Pfad per Variable `$script:WemLogShare` festlegbar
- Parameter `-LogPath` zum direkten Öffnen einer Datei
- Schnelles Laden: Parsen rund 3,3 s und Analyse rund 4,8 s bei einem Testlog (ca. 6,2 s bzw. 21,5 s in der Entwicklungsfassung)

### Hinweis

Projekt ist Vorabversion auf Basis eigener Tests mit einem Testlog. Die GUI wurde nicht in allen Registerkarten manuell durchklickt. Bitte vor dem produktiven Einsatz mit eigenen Logs prüfen.

---

## 🇬🇧 English

### [1.0.0] - 2026-11-26

#### Added
- First release of the WEM-LogAnalyzer as a PowerShell WinForms GUI
- Overview with key figures, error and warning list, and error causes
- Dedicated areas per WEM function: Applications, Network drives, File system, External tasks
- Tabs for applied actions and excluded actions
- Filter view for filter entries and event triggers
- Agent settings: agent options, advanced options, special folders and startup values, grouped by category
- Areas and timeline of the processing phases
- All entries with search, quick filter by status and detail window on double-click
- Selection of individual refresh runs within a log
- Comparison of two WEM logs
- Export as HTML report and CSV (semicolon separated)
- Automatic loading of a log from `D:\WEMLog\%username%.log` (path adjustable)
- Drop-down for `*_wem.log` files from a share; path configurable via the variable `$script:WemLogShare`
- Parameter `-LogPath` to open a file directly
- Fast loading: parsing about 3.3 s and analysis about 4.8 s on a test log (about 6.2 s and 21.5 s in the development version)

### Note

This is an early release, based on own tests with a test log. Not every tab of the GUI has been clicked through manually. Please verify with your own logs before using it in production.
