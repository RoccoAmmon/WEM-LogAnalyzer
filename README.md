# 📊 WEM-LogAnalyzer v1.0.0

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue.svg)](https://docs.microsoft.com/en-us/powershell/)
[![Platform](https://img.shields.io/badge/Platform-Windows%20%2B%20Citrix%20WEM-lightgrey.svg)](https://docs.citrix.com/)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Version](https://img.shields.io/badge/Version-1.0.0-brightgreen.svg)](CHANGELOG.md)
[![Releases](https://img.shields.io/github/v/release/RoccoAmmon/WEM-LogAnalyzer)](https://github.com/RoccoAmmon/WEM-LogAnalyzer/releases)

<a href="https://www.buymeacoffee.com/roccoammon"><img src="https://img.buymeacoffee.com/button-api/?text=Buy%20me%20a%20coffee&emoji=%E2%98%95&slug=roccoammon&button_colour=FFDD00&font_colour=000000&font_family=Cookie&outline_colour=000000&coffee_colour=ffffff" alt="Buy me a coffee" /></a>

> 🇩🇪 [Deutsch](#-deutsch) | 🇬🇧 [English](#-english)

> PowerShell-GUI zur Auswertung von Citrix WEM Agent-Logs: Zeigt pro WEM-Funktion, welche Aktionen angewendet oder ausgeschlossen werden, und wo Fehler und Warnungen auftreten. Mit Suche, Detailansicht, Vergleich zweier Logs und HTML-/CSV-Export.

---

## 🇩🇪 Deutsch

### 📑 Inhaltsverzeichnis

- [Features](#-features)
- [Bereiche der GUI](#-bereiche-der-gui)
- [Systemanforderungen](#-systemanforderungen)
- [Installation](#-installation)
- [Verwendung](#-verwendung)
- [Sprache / Language](#-sprache--language)
- [Konfiguration](#-konfiguration)
- [Export](#-export)
- [Architektur](#-architektur)
- [Troubleshooting](#-troubleshooting)
- [Contributing](#-contributing)
- [Changelog](#-changelog)
- [License](#-license)

---

### ✨ Features

- 🧭 **Ansicht je WEM-Funktion** – eigene Registerkarten für Anwendungen, Netzlaufwerke, Dateisystem, Externe Aufgaben, Angewendete Aktionen, Ausgeschlossene Aktionen, Filter, Event-Trigger und Agent-Einstellungen
- ❌ **Fehler und Warnungen** – alle Auffälligkeiten an einer Stelle, mit Fehler-Ursachen-Übersicht
- 🔍 **Suche und Schnellfilter** – Volltextsuche, Filter nach Status (Fehler, Warnung, Gefiltert, Übersprungen, Bereits ausgeführt, OK) und dynamische Token-Filter
- 🪟 **Detailfenster** – Doppelklick auf einen Eintrag zeigt die vollständige Meldung
- 🕒 **Zeitleiste** – Verarbeitungsphasen und Bereiche in zeitlicher Reihenfolge
- 🔁 **Refresh-Läufe** – einzelne Aktualisierungsläufe im Log auswählen
- ⚖️ **Vergleich** – zwei WEM-Logs gegenüberstellen
- ⚙️ **Agent-Einstellungen** – Agent-Optionen, Erweiterte Optionen, Spezialordner und Startup-Werte, nach Kategorien gruppiert
- 📁 **Log-Auswahl** – Log per Dialog öffnen oder ein `*_wem.log` aus einer Freigabe per Auswahlfeld laden
- 🤖 **Automatisches Laden** – eigenes Log des angemeldeten Benutzers aus einem festen Pfad
- 📤 **Export** – HTML-Bericht und CSV (Semikolon getrennt)

---

### 🧭 Bereiche der GUI

| Registerkarte | Inhalt |
|---|---|
| Übersicht | Kennzahlen, Status des Laufs, Schwerpunkte |
| Fehler und Warnungen | Alle Einträge mit Status Fehler oder Warnung |
| Fehler-Ursachen | Gruppierung der Fehler nach wahrscheinlicher Ursache |
| Anwendungen / Netzlaufwerke / Dateisystem / Externe Aufgaben | Angelegte, geänderte und fehlgeschlagene Elemente je WEM-Funktion |
| Angewendete Aktionen | Aktionen, die der Agent ausgeführt hat |
| Ausgeschlossene Aktionen | Aktionen, die durch Filter oder Bedingungen übersprungen wurden |
| Filter | Filter-Einträge aus dem Log |
| Event-Trigger | Ausgelöste Trigger |
| Agent-Einstellungen | Konfigurationswerte des Agents, nach Kategorien |
| Bereiche und Zeitleiste | Verarbeitungsphasen in zeitlicher Reihenfolge |
| Alle Einträge | Vollständige Logliste mit Suche und Filter |
| Vergleich | Gegenüberstellung zweier Logs |

---

### 💻 Systemanforderungen

- Windows 10/11 oder Windows Server mit PowerShell 5.1 oder neuer
- Zugriff auf die WEM-Agent-Logdatei (`*.log`), z. B. aus `%ProgramData%\Citrix\WEM`
- Für die Auswahl aus einer Freigabe: Lesezugriff auf den Ordner mit den `*_wem.log`-Dateien
- Keine zusätzlichen Module, keine Installation von Abhängigkeiten

---

### 🚀 Installation

Das Skript ist eine einzelne Datei. Es muss nicht installiert werden.

```powershell
# Repository klonen
git clone https://github.com/RoccoAmmon/WEM-LogAnalyzer.git
cd WEM-LogAnalyzer

# Oder nur die Datei herunterladen und lokal ablegen
```

> ⚠️ **Netzlaufwerk / UNC:** Liegt das Skript auf einem Netzlaufwerk oder in einer UNC-Freigabe, blockiert die Ausführungsrichtlinie das Skript häufig (Meldung „ist nicht digital signiert“). Lokal kopieren und die Sperre entfernen:
>
> ```powershell
> Copy-Item '\\server\share\WEM-LogAnalyzer.ps1' 'C:\Tools\WEM-LogAnalyzer.ps1'
> Unblock-File 'C:\Tools\WEM-LogAnalyzer.ps1'
> ```
>
> Eine per GPO gesetzte Richtlinie (`MachinePolicy`) lässt sich nicht pro Sitzung überschreiben. In diesem Fall muss das Skript lokal liegen oder von einer signierten Quelle kommen.

---

### ⚙️ Verwendung

```powershell
# GUI starten (Log wird über Dialog oder Auswahlfeld geladen)
.\WEM-LogAnalyzer.ps1

# GUI mit direkt geöffnetem Log
.\WEM-LogAnalyzer.ps1 -LogPath 'C:\Logs\Max.Mustermann_wem.log'

# Mit Ausführungsrichtlinie für einen einzelnen Aufruf
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\WEM-LogAnalyzer.ps1 -LogPath 'C:\Logs\Max.Mustermann_wem.log'
```

Das Skript startet sich bei Bedarf selbst im STA-Modus neu, das ist für WinForms nötig.

---

### 🗣️ Sprache / Language

Die Oberfläche ist auf Deutsch. Die Bereichsnamen der WEM-Funktionen werden aus dem Log übernommen.

---

### 🛠️ Konfiguration

Die Einstellungen stehen am Anfang des Skripts:

```powershell
# Automatisch zu ladendes Log. %username% wird durch den Windows-Benutzernamen ersetzt.
$script:AutoLogPath = 'D:\WEMLog\%username%.log'

# Freigabe mit den Logs als <username>_wem.log. Dort werden die Dateien für die Auswahl gelesen.
$script:WemLogShare = '\\FILESERVER\WEMLog$'
```

- Ist die Datei unter `$script:AutoLogPath` nicht vorhanden, erscheint ein Hinweis und ein Dateidialog öffnet sich.
- Die Freigabe muss gesetzt sein, sonst bleibt das Auswahlfeld leer.

Ein Skript zum Einsammeln der Logs pro Benutzer (Kopie der Datei `%username%.log` in die Freigabe als `<username>_wem.log`) ist nicht Teil dieses Repositories.

---

### 📤 Export

- **HTML-Bericht** (`WEM-Bericht.html`): farbcodierte Übersicht, wird nach dem Speichern im Standardbrowser geöffnet
- **CSV** (`WEM-Eintraege.csv`): alle Einträge, Semikolon getrennt, UTF-8

Der Speicherdialog schlägt den Ordner des geladenen Logs vor.

---

### 🏗️ Architektur

```
WEM-LogAnalyzer.ps1
├── Parser            Liest das WEM-Log zeilenweise und erkennt Einträge, Status und Bereiche
├── Get-WemAnalysis   Bildet aus den Einträgen Übersicht, Funktionsbereiche, Aktionen und Einstellungen
├── WinForms-GUI      Registerkarten, Suche, Filter, Detailfenster, Vergleich
└── Export            HTML-Bericht (Export-WemHtml) und CSV (Invoke-WemExport)
```

Alle Funktionen liegen in einer Datei, es gibt keine externen Module.

---

### 🔧 Troubleshooting

| Problem | Ursache | Lösung |
|---|---|---|
| „ist nicht digital signiert“ | Ausführungsrichtlinie, Skript aus Netzlaufwerk | Skript lokal kopieren, `Unblock-File` ausführen (siehe Installation) |
| Auswahlfeld zeigt keine Dateien | `$script:WemLogShare` falsch oder keine Leserechte | Pfad prüfen, Zugriff auf die Freigabe testen |
| Automatisch zu ladende Datei nicht gefunden | `$script:AutoLogPath` passt nicht | Pfad anpassen oder Datei im Dialog wählen |
| Einzelne Einträge fehlen | Log wurde gekürzt oder ist unvollständig | Vollständiges Log des Zeitraums verwenden |
| GUI reagiert beim Laden länger | Sehr große Logs | Log kürzen oder den Refresh-Lauf im Log eingrenzen |

Bei Fehlern bitte den Fehlertext und die Version (Kopfzeile des Skripts) im [Issue](https://github.com/RoccoAmmon/WEM-LogAnalyzer/issues) angeben. Keine Logs mit echten Benutzer- oder Netzwerkdaten anhängen.

---

### 🤝 Contributing

Beiträge sind willkommen:

1. Issue anlegen oder bestehendes Issue kommentieren
2. Branch erstellen (`feature/...` oder `fix/...`)
3. Änderungen mit einem Testlog prüfen
4. Pull Request mit kurzer Beschreibung erstellen

Bitte keine echten Logs, Hostnamen, Benutzernamen oder IP-Adressen in Issues, Pull Requests oder Commits veröffentlichen.

---

### 📋 Changelog

Siehe [CHANGELOG.md](CHANGELOG.md).

#### v1.0.0 (aktuell)
- Erste Veröffentlichung mit Funktionsbereichen, Fehleransicht, Agent-Einstellungen, Vergleich und Export

---

### 📜 License

Dieses Projekt steht unter der [MIT-Lizenz](LICENSE).

---

## 🇬🇧 English

### 📑 Table of Contents

- [Features](#-features-1)
- [GUI Areas](#-gui-areas)
- [System Requirements](#-system-requirements)
- [Installation](#-installation-1)
- [Usage](#-usage)
- [Language / Sprache](#-language--sprache)
- [Configuration](#-configuration)
- [Export](#-export-1)
- [Architecture](#-architecture)
- [Troubleshooting](#-troubleshooting-1)
- [Contributing](#-contributing-1)
- [Changelog](#-changelog-1)
- [License](#-license-1)

---

### ✨ Features

- 🧭 **View per WEM function** – dedicated tabs for applications, network drives, file system, external tasks, applied actions, excluded actions, filters, event triggers and agent settings
- ❌ **Errors and warnings** – all findings in one place, with an error cause overview
- 🔍 **Search and quick filter** – full-text search, filter by status (error, warning, filtered, skipped, already run, OK) and dynamic token filter
- 🪟 **Detail window** – double-click an entry to see the full message
- 🕒 **Timeline** – processing phases and areas in chronological order
- 🔁 **Refresh runs** – select individual refresh runs within a log
- ⚖️ **Comparison** – compare two WEM logs side by side
- ⚙️ **Agent settings** – agent options, advanced options, special folders and startup values, grouped by category
- 📁 **Log selection** – open a log via dialog or load a `*_wem.log` from a share via drop-down
- 🤖 **Automatic loading** – the logged-on user's own log from a fixed path
- 📤 **Export** – HTML report and CSV (semicolon separated)

---

### 🧭 GUI Areas

| Tab | Content |
|---|---|
| Übersicht (Overview) | Key figures, run status, focus areas |
| Fehler und Warnungen (Errors and warnings) | All entries with status error or warning |
| Fehler-Ursachen (Error causes) | Errors grouped by likely cause |
| Anwendungen / Netzlaufwerke / Dateisystem / Externe Aufgaben | Created, changed and failed items per WEM function |
| Angewendete Aktionen (Applied actions) | Actions the agent executed |
| Ausgeschlossene Aktionen (Excluded actions) | Actions skipped by filters or conditions |
| Filter | Filter entries from the log |
| Event-Trigger (Event triggers) | Triggers that fired |
| Agent-Einstellungen (Agent settings) | Agent configuration values, grouped by category |
| Bereiche und Zeitleiste (Areas and timeline) | Processing phases in chronological order |
| Alle Einträge (All entries) | Complete log list with search and filter |
| Vergleich (Comparison) | Side-by-side comparison of two logs |

---

### 💻 System Requirements

- Windows 10/11 or Windows Server with PowerShell 5.1 or newer
- Access to the WEM agent log file (`*.log`), e.g. from `%ProgramData%\Citrix\WEM`
- For selection from a share: read access to the folder containing the `*_wem.log` files
- No additional modules, no dependencies to install

---

### 🚀 Installation

The script is a single file. It does not need to be installed.

```powershell
# Clone the repository
git clone https://github.com/RoccoAmmon/WEM-LogAnalyzer.git
cd WEM-LogAnalyzer

# Or just download the file and store it locally
```

> ⚠️ **Network drive / UNC:** If the script lives on a network drive or UNC share, the execution policy often blocks it ("not digitally signed"). Copy it locally and remove the block:
>
> ```powershell
> Copy-Item '\\server\share\WEM-LogAnalyzer.ps1' 'C:\Tools\WEM-LogAnalyzer.ps1'
> Unblock-File 'C:\Tools\WEM-LogAnalyzer.ps1'
> ```
>
> A policy set by GPO (`MachinePolicy`) cannot be overridden per session. In that case the script must be stored locally or come from a signed source.

---

### ⚙️ Usage

```powershell
# Start the GUI (log is loaded via dialog or drop-down)
.\WEM-LogAnalyzer.ps1

# GUI with a log opened directly
.\WEM-LogAnalyzer.ps1 -LogPath 'C:\Logs\Max.Mustermann_wem.log'

# With execution policy override for a single call
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\WEM-LogAnalyzer.ps1 -LogPath 'C:\Logs\Max.Mustermann_wem.log'
```

The script restarts itself in STA mode when needed, which WinForms requires.

---

### 🗣️ Language / Sprache

The interface is in German. Names of the WEM functions are taken from the log.

---

### 🛠️ Configuration

Settings are at the top of the script:

```powershell
# Log to load automatically. %username% is replaced by the Windows user name.
$script:AutoLogPath = 'D:\WEMLog\%username%.log'

# Share with the logs as <username>_wem.log. The files for selection are read from here.
$script:WemLogShare = '\\FILESERVER\WEMLog$'
```

- If the file at `$script:AutoLogPath` does not exist, a notice appears and a file dialog opens.
- If the share is not set, the drop-down stays empty.

A script that collects the logs per user (copying `%username%.log` to the share as `<username>_wem.log`) is not part of this repository.

---

### 📤 Export

- **HTML report** (`WEM-Bericht.html`): colour-coded overview, opened in the default browser after saving
- **CSV** (`WEM-Eintraege.csv`): all entries, semicolon separated, UTF-8

The save dialog suggests the folder of the loaded log.

---

### 🏗️ Architecture

```
WEM-LogAnalyzer.ps1
├── Parser            Reads the WEM log line by line and detects entries, status and areas
├── Get-WemAnalysis   Builds overview, function areas, actions and settings from the entries
├── WinForms GUI      Tabs, search, filter, detail window, comparison
└── Export            HTML report (Export-WemHtml) and CSV (Invoke-WemExport)
```

All functions are in one file, there are no external modules.

---

### 🔧 Troubleshooting

| Problem | Cause | Solution |
|---|---|---|
| "is not digitally signed" | Execution policy, script on a network drive | Copy script locally, run `Unblock-File` (see Installation) |
| Drop-down shows no files | `$script:WemLogShare` wrong or no read rights | Check the path, test access to the share |
| Automatic file not found | `$script:AutoLogPath` does not match | Adjust the path or pick the file in the dialog |
| Single entries missing | Log was truncated or is incomplete | Use the complete log for the period |
| GUI slow when loading | Very large logs | Shorten the log or limit to one refresh run |

For bugs, please open an [issue](https://github.com/RoccoAmmon/WEM-LogAnalyzer/issues) with the error text and version (script header). Do not attach logs containing real user or network data.

---

### 🤝 Contributing

Contributions are welcome:

1. Open an issue or comment on an existing one
2. Create a branch (`feature/...` or `fix/...`)
3. Test your changes with a test log
4. Open a pull request with a short description

Please do not publish real logs, host names, user names or IP addresses in issues, pull requests or commits.

---

### 📋 Changelog

See [CHANGELOG.md](CHANGELOG.md).

#### v1.0.0 (current)
- First release with function areas, error view, agent settings, comparison and export

---

### 📜 License

This project is licensed under the [MIT License](LICENSE).
