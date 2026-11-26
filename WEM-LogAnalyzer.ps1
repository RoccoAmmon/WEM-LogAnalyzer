param([string]$LogPath)

# Automatisch zu ladendes Log. %username% wird durch den Windows-Benutzernamen ersetzt.
$script:AutoLogPath = 'D:\WEMLog\%username%.log'

# Ablage, in die Copy-WemLogs.ps1 die Logs als <username>_wem.log kopiert. Dort werden die Dateien für die Auswahl gelesen.
$script:WemLogShare = '\\FILESERVER\WEMLog$'

if ($MyInvocation.InvocationName -ne '.' -and [System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    & powershell.exe -NoProfile -STA -File $PSCommandPath -LogPath ([string]$LogPath)
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:Data = $null
$script:Parsed = $null
$script:Compare = $null
$script:Quick = 'Alle'
$script:Ui = @{ Entity = @{}; Splits = @(); RunLoading = $false }
$script:EntityAreas = @('Anwendungen', 'Netzlaufwerke', 'Dateisystem', 'Externe Aufgaben')
$script:EntryColumns = @('Zeile', 'Zeit', 'Ebene', 'Bereich', 'Klasse', 'Methode', 'Meldung')
$script:StatusRank = @{ 'Fehler' = 5; 'Warnung' = 4; 'Gefiltert' = 3; 'Übersprungen' = 2; 'OK' = 1 }
$script:AreaCache = @{}
$script:StatusColors = @{
    'Fehler'       = [System.Drawing.Color]::FromArgb(255, 204, 204)
    'Exception'    = [System.Drawing.Color]::FromArgb(255, 204, 204)
    'Warnung'      = [System.Drawing.Color]::FromArgb(255, 240, 190)
    'Warning'      = [System.Drawing.Color]::FromArgb(255, 240, 190)
    'Gefiltert'    = [System.Drawing.Color]::FromArgb(230, 230, 230)
    'deaktiviert'  = [System.Drawing.Color]::FromArgb(230, 230, 230)
    'Übersprungen' = [System.Drawing.Color]::FromArgb(225, 238, 255)
    'geändert'     = [System.Drawing.Color]::FromArgb(255, 240, 190)
    'nur in A'     = [System.Drawing.Color]::FromArgb(225, 238, 255)
    'nur in B'     = [System.Drawing.Color]::FromArgb(225, 238, 255)
}
$script:CauseShortcut = 'Verknüpfungsziel nicht gefunden'
$script:CauseFilter = 'Filterregel verhindert Ausführung'
$script:CauseException = 'Ausnahme bei der Verarbeitung'
$script:CauseTexts = @{
    'Verknüpfungsziel nicht gefunden'   = 'Ziel-Programm bzw. Pfad der Anwendung existiert nicht. Die nicht aufgelösten Pfade stehen in den Dynamic-Token-Zeilen vor dem Fehler (siehe Kontext).'
    'Filterregel verhindert Ausführung' = 'Gewollte Filterentscheidung, keine technische Störung. Nur prüfen, falls das Element erscheinen soll.'
    'Ausnahme bei der Verarbeitung'     = 'Unerwarteter Fehler. Kontext-Zeile und die Zeilen davor prüfen.'
}
$script:PhaseDefs = @(
    @('Filter und Konfiguration laden', 'Starting Filters Rules Retrieval'),
    @('Event-Trigger laden', 'Retrieve Event Triggers\.\.\.'),
    @('Umgebung und AppLocker', 'Initial Environment CleanUp|Environmental Settings Processing'),
    @('Standardaktionen', 'Processing Standard Actions'),
    @('Registry', 'Registry Values Processing'),
    @('Netzlaufwerke', 'Starting Network Drives Processing'),
    @('Virtuelle Laufwerke', 'Virtual Drives Processing'),
    @('Drucker', 'Printers Processing'),
    @('Ports', 'Ports Processing'),
    @('Dateisystem-Operationen', 'Starting FileSystem Operations Processing'),
    @('INI-Dateien', 'Ini Files Operations Processing'),
    @('User DSNs', 'User DSNs Processing'),
    @('Dateizuordnungen', 'Files Associations Processing'),
    @('Externe Aufgaben', 'Starting External Tasks Processing'),
    @('Verknüpfungen entfernen', 'Existing Desktop Shortcuts Removal'),
    @('Anwendungen', 'Starting Applications Processing'),
    @('Startmenü aufräumen', 'Starting Orphaned Start Menu'),
    @('Desktop-Aktualisierung', 'Starting Desktop Settings Refresh'),
    @('Erscheinungsbild', 'Starting Appearance Settings Refresh'),
    @('Systemeinstellungen', 'Starting System Settings Refresh'),
    @('Event-Trigger aktualisieren', 'Refresh event triggers')
)

function Get-WemAreaByClass([string]$Class) {
    switch -Wildcard ($Class) {
        'VuemApplication*' { return 'Anwendungen' }
        'VuemNetworkDrive*' { return 'Netzlaufwerke' }
        'VuemFilesystem*' { return 'Dateisystem' }
        'VuemExternalTask*' { return 'Externe Aufgaben' }
        'VuemFilter*' { return 'Filter' }
        'DynamicTokensController' { return 'Dynamic Tokens' }
        'EventTriggerController' { return 'Event-Trigger' }
        'PrintersSelfServiceController' { return 'Drucker' }
        'MainController' { return 'Ablaufsteuerung' }
        default { return 'Allgemein' }
    }
}

function Get-WemArea([string]$Class, [string]$Message) {
    if ($Class -in @('VuemAgentConfigurationHelper', 'MainController', 'EventTriggerController') -and $Message -match 'Event [Tt]rigger') { return 'Event-Trigger' }
    if ($Class -eq 'VuemAgentConfigurationHelper' -and $Message -match 'Filter') { return 'Filter' }
    if (-not $script:AreaCache.ContainsKey($Class)) { $script:AreaCache[$Class] = Get-WemAreaByClass $Class }
    return $script:AreaCache[$Class]
}

function Get-WemRef([string]$Message) {
    $name = ''
    $id = ''
    $ext = [regex]::Match($Message, 'External Task -> (?<n>.+?) found for Item')
    if ($ext.Success) { return [pscustomobject]@{ Name = $ext.Groups['n'].Value; Id = '' } }
    $idx = $Message.IndexOf('(Id:', [StringComparison]::Ordinal)
    if ($idx -gt 0) {
        $id = [regex]::Match($Message, '\(Id:(\d+)\)').Groups[1].Value
        $prefix = $Message.Substring(0, $idx).TrimEnd()
        $sep = $prefix.LastIndexOf(' -> ', [StringComparison]::Ordinal)
        if ($sep -ge 0) { $name = $prefix.Substring($sep + 4).Trim() }
        elseif ($prefix.StartsWith('Processing ', [StringComparison]::Ordinal)) { $name = $prefix.Substring(11).Trim() }
    }
    elseif ($idx -eq 0) {
        $id = [regex]::Match($Message, '\(Id:(\d+)\)').Groups[1].Value
    }
    $m = [regex]::Match($Message, 'Error while processing \w+: (?<n>.+?) for Item')
    if ($m.Success) { $name = $m.Groups['n'].Value }
    return [pscustomobject]@{ Name = $name; Id = $id }
}

function Get-WemSeconds([string]$Time) {
    $p = $Time.Split(':')
    return [int]$p[0] * 3600 + [int]$p[1] * 60 + [int]$p[2]
}

function Read-WemLog {
    param([string]$Path)
    $lines = Get-Content -LiteralPath $Path -Encoding UTF8
    $pattern = '^(?<time>\d{2}:\d{2}:\d{2})\s+(?<level>Event|Warning|Exception)\s+->\s+(?<class>\w+)\.(?<method>[^(]+)\(\)\s*:\s?(?<msg>.*)$'
    $rxEntry = [regex]$pattern
    $refreshPattern = '^Processing .*Refresh\s*:\s*(?<dt>\d{2}\.\d{2}\.\d{4} \d{2}:\d{2}:\d{2})'
    $entries = New-Object System.Collections.Generic.List[object]
    $header = @{}
    $runStarts = @()
    $runNr = 0
    $last = $null
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $m = $rxEntry.Match($line)
        if ($m.Success) {
            $cls = $m.Groups['class'].Value
            $msg = $m.Groups['msg'].Value.Trim()
            $ref = Get-WemRef $msg
            $area = Get-WemArea $cls $msg
            $last = [pscustomobject]@{
                Line      = $i + 1
                Time      = $m.Groups['time'].Value
                Level     = $m.Groups['level'].Value
                Class     = $cls
                Method    = $m.Groups['method'].Value.Trim()
                Message   = $msg
                Area      = $area
                Name      = $ref.Name
                Id        = $ref.Id
                IsDynamic = ($cls -eq 'DynamicTokensController')
                Cause     = ''
                Status    = ''
                Run       = $runNr
            }
            $entries.Add($last)
        }
        elseif ($line -match $refreshPattern) {
            $runNr++
            $runStarts += [pscustomobject]@{ Nr = $runNr; Start = $Matches['dt'] }
            if ($last -and $last.Class -eq 'AgentAutomaticRefresh') { $last.Run = $runNr }
        }
        elseif ($entries.Count -eq 0) {
            if ($line -match 'Log Start\s*:\s*(.+)') { $header['LogStart'] = $Matches[1].Trim() }
            elseif ($line -match 'Agent Version\s*:\s*(.+)') { $header['Version'] = $Matches[1].Trim() }
        }
        elseif ($line.Trim()) {
            $last.Message = "$($last.Message) $($line.Trim())"
        }
    }

    $runCount = @{}
    $runProblems = @{}
    foreach ($en in $entries) {
        $runCount[$en.Run] = 1 + [int]$runCount[$en.Run]
        if ($en.Level -ne 'Event') { $runProblems[$en.Run] = 1 + [int]$runProblems[$en.Run] }
    }

    $runs = @()
    $starts = @($runStarts)
    if ($runCount.ContainsKey(0)) {
        $starts = @([pscustomobject]@{ Nr = 0; Start = 'Log-Beginn (vor erster Aktualisierung)' }) + $starts
    }
    foreach ($r in $starts) {
        if (-not $runCount.ContainsKey($r.Nr)) { continue }
        $members = [int]$runCount[$r.Nr]
        $p = [int]$runProblems[$r.Nr]
        $runs += [pscustomobject]@{
                Nr        = $r.Nr
                Start     = $r.Start
                Eintraege = $members
                Probleme  = $p
                Label     = "$($r.Start)   |   $members Einträge   |   $p Warnungen/Fehler"
            }
    }
    return [pscustomobject]@{ Path = $Path; Entries = $entries.ToArray(); Header = $header; Runs = $runs }
}

function Get-WemCause([string]$Message) {
    if ($Message -match 'Shortcut Target not found') { return $script:CauseShortcut }
    if ($Message -match 'Filter Rule|Filter Condition|returned -> False|Returned False|Processing Stopped') { return $script:CauseFilter }
    if ($Message -match 'Error while processing') { return $script:CauseException }
    $t = $Message -replace '\d+', '#'
    if ($t.Length -gt 120) { $t = $t.Substring(0, 120) + '...' }
    return $t
}

function Get-WemCauseText([string]$Cause) {
    if ($script:CauseTexts.ContainsKey($Cause)) { return $script:CauseTexts[$Cause] }
    return 'Keine Erklärung hinterlegt. Meldung und Kontext prüfen.'
}

function Find-WemContext($Entries, [int]$Index) {
    $p = $Entries[$Index]
    for ($j = $Index - 1; $j -ge [Math]::Max(0, $Index - 80); $j--) {
        $e = $Entries[$j]
        if ($e.IsDynamic -or $e.Level -ne 'Event') { continue }
        $same = ($p.Name -and $e.Name -eq $p.Name) -or ($p.Id -and $e.Id -eq $p.Id)
        if ($same -and $e.Message -match 'Shortcut Target not found|returned -> False|Returned False|Processing Stopped') { return $e }
    }
    return $null
}

function Get-WemEntryStatus($e) {
    if ($e.Level -eq 'Exception' -or $e.Message -match 'Shortcut Target not found') { return 'Fehler' }
    if ($e.Level -eq 'Warning') {
        if ($e.Cause -eq $script:CauseFilter) { return 'Gefiltert' }
        return 'Warnung'
    }
    if ($e.Message -match 'returned -> False|Returned False|Processing Stopped') { return 'Gefiltert' }
    if ($e.Message -match 'Exiting') { return 'Übersprungen' }
    return 'OK'
}

function Get-WemStatusText($items) {
    $parts = foreach ($s in @('Fehler', 'Warnung', 'Gefiltert', 'Übersprungen', 'OK')) {
        $n = @($items | Where-Object { $_.Status -eq $s }).Count
        if ($n) { "$s $n" }
    }
    if ($parts) { return ($parts -join ' | ') }
    return '-'
}

function Get-WemAnalysis {
    param($Parsed, [int]$Run = -1)
    $Path = $Parsed.Path
    $entries = @($Parsed.Entries)
    $runLabel = 'Alle Läufe'
    if ($Run -ne -1) {
        $sub = New-Object System.Collections.Generic.List[object]
        foreach ($en in $entries) { if ($en.Run -eq $Run) { $sub.Add($en) } }
        $entries = $sub.ToArray()
        $runLabel = @($Parsed.Runs | Where-Object { $_.Nr -eq $Run })[0].Start
    }
    if ($entries.Count -eq 0) { throw 'Keine WEM-Einträge in der Datei gefunden.' }

    $problems = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $entries.Count; $i++) {
        $e = $entries[$i]
        if ($e.Level -eq 'Event') { continue }
        $ctx = Find-WemContext $entries $i
        $e.Cause = Get-WemCause $(if ($ctx) { $ctx.Message } else { $e.Message })
        $problems.Add([pscustomobject]@{
                Zeile   = $e.Line
                Zeit    = $e.Time
                Ebene   = $e.Level
                Bereich = $e.Area
                Element = $(if ($e.Name) { $e.Name } else { $e.Class })
                Ursache = $e.Cause
                Meldung = $e.Message
                Kontext = $(if ($ctx) { "Zeile $($ctx.Line): $($ctx.Message)" } else { '' })
            })
    }
    foreach ($e in $entries) { $e.Status = Get-WemEntryStatus $e }

    $itemMap = @{}
    foreach ($e in $entries) {
        if ($e.Message -match '-> (?<n>.+?) found for Item: (?<item>.+?) \(S-') {
            $k = "$($e.Area)|$($Matches['n'])"
            if (-not $itemMap.ContainsKey($k)) { $itemMap[$k] = New-Object System.Collections.Generic.List[string] }
            if (-not $itemMap[$k].Contains($Matches['item'])) { $itemMap[$k].Add($Matches['item']) }
        }
    }

    $groupMap = @{}
    $order = New-Object System.Collections.Generic.List[string]
    foreach ($e in $entries) {
        if (-not $e.Name -or $script:EntityAreas -notcontains $e.Area) { continue }
        $k = "$($e.Area)|$($e.Name)"
        if (-not $groupMap.ContainsKey($k)) {
            $groupMap[$k] = New-Object System.Collections.Generic.List[object]
            $order.Add($k)
        }
        $groupMap[$k].Add($e)
    }
    $entities = @(foreach ($k in $order) {
            $list = $groupMap[$k]
            $worst = 'OK'
            $worstRank = 0
            $cntErr = 0
            $cntWarn = 0
            $cntFilter = 0
            $elemId = ''
            foreach ($x in $list) {
                $rank = [int]$script:StatusRank[$x.Status]
                if ($rank -gt $worstRank) { $worstRank = $rank; $worst = $x.Status }
                switch ($x.Status) {
                    'Fehler' { $cntErr++ }
                    'Warnung' { $cntWarn++ }
                    'Gefiltert' { $cntFilter++ }
                }
                if (-not $elemId -and $x.Id) { $elemId = $x.Id }
            }
            $zuw = ''
            if ($itemMap.ContainsKey($k)) {
                $zuw = (@($itemMap[$k]) | Select-Object -First 3) -join '; '
                if ($itemMap[$k].Count -gt 3) { $zuw += ' ...' }
            }
            [pscustomobject]@{
                Bereich      = $list[0].Area
                Element      = $list[0].Name
                Id           = $elemId
                Status       = $worst
                Fehler       = $cntErr
                Warnungen    = $cntWarn
                Gefiltert    = $cntFilter
                Zugewiesen   = $zuw
                'Einträge'   = $list.Count
            }
        })

    $mainEntries = New-Object System.Collections.Generic.List[object]
    foreach ($en in $entries) { if ($en.Class -eq 'MainController') { $mainEntries.Add($en) } }
    $phaseStarts = @()
    foreach ($def in $script:PhaseDefs) {
        $hit = $null
        foreach ($me in $mainEntries) {
            if ($me.Message -match $def[1]) { $hit = $me; break }
        }
        if ($hit) { $phaseStarts += [pscustomobject]@{ Name = $def[0]; Entry = $hit } }
    }
    $phaseStarts = @($phaseStarts | Sort-Object { $_.Entry.Line })
    $lastEntry = $entries[$entries.Count - 1]
    $phases = @(for ($i = 0; $i -lt $phaseStarts.Count; $i++) {
            $start = $phaseStarts[$i].Entry
            $next = $null
            if ($i + 1 -lt $phaseStarts.Count) { $next = $phaseStarts[$i + 1].Entry }
            $endLine = $lastEntry.Line + 1
            $endTime = $lastEntry.Time
            if ($next) { $endLine = $next.Line; $endTime = $next.Time }
            $inCount = 0
            $inWarn = 0
            $inErr = 0
            foreach ($en in $entries) {
                if ($en.Line -lt $start.Line) { continue }
                if ($en.Line -ge $endLine) { break }
                $inCount++
                if ($en.Level -eq 'Warning') { $inWarn++ }
                elseif ($en.Level -eq 'Exception') { $inErr++ }
            }
            $dur = (Get-WemSeconds $endTime) - (Get-WemSeconds $start.Time)
            if ($dur -lt 0) { $dur += 86400 }
            $phaseStatus = 'aktiv'
            if ($start.Message -match 'Disabled') { $phaseStatus = 'deaktiviert' }
            [pscustomobject]@{
                Nr          = $i + 1
                Phase       = $phaseStarts[$i].Name
                Start       = $start.Time
                'Dauer (s)' = [int]$dur
                Status      = $phaseStatus
                'Einträge'  = $inCount
                Warnungen   = $inWarn
                Fehler      = $inErr
                Zeile       = $start.Line
                EndLine     = $endLine
            }
        })

    $actions = @{}
    $triggerMap = [ordered]@{}
    foreach ($e in $entries) {
        if ($e.Message -match 'Trigger id: (?<id>\d+); Trigger name: (?<n>[^;]+); Action id: (?<a>\d+)') { $actions[$Matches['id']] = $Matches['a'] }
        if ($e.Message -match 'Event trigger found\. Id: (?<id>\d+); Name: (?<n>[^;]+); State: (?<s>\d+)') {
            if (-not $triggerMap.Contains($Matches['id'])) {
                $triggerMap[$Matches['id']] = [pscustomobject]@{ Id = $Matches['id']; Name = $Matches['n'].Trim(); State = $Matches['s']; Aktion = ''; Zeile = $e.Line }
            }
        }
    }
    foreach ($k in @($triggerMap.Keys)) {
        if ($actions.ContainsKey($k)) { $triggerMap[$k].Aktion = $actions[$k] }
    }

    $filterMap = [ordered]@{}
    foreach ($e in $entries) {
        if ($e.Message -match 'Filter Rule Found -> (?<n>.+?) \(Id:(?<id>\d+)\)') {
            $filterMap["Regel|$($Matches['id'])"] = [pscustomobject]@{ Typ = 'Regel'; Id = $Matches['id']; Name = $Matches['n']; 'Letztes Ergebnis' = ''; 'Anzahl True' = 0; 'Anzahl False' = 0; 'Letzte Zeile' = $e.Line }
        }
        elseif ($e.Message -match 'Filter (?<t>Rule|Condition) \(Id:(?<id>\d+)\) returned -> (?<r>True|False)') {
            $typ = 'Bedingung'
            if ($Matches['t'] -eq 'Rule') { $typ = 'Regel' }
            $fk = "$typ|$($Matches['id'])"
            $result = $Matches['r']
            if (-not $filterMap.Contains($fk)) {
                $filterMap[$fk] = [pscustomobject]@{ Typ = $typ; Id = $Matches['id']; Name = ''; 'Letztes Ergebnis' = ''; 'Anzahl True' = 0; 'Anzahl False' = 0; 'Letzte Zeile' = 0 }
            }
            $f = $filterMap[$fk]
            $f.'Letztes Ergebnis' = $result
            $f.'Letzte Zeile' = $e.Line
            if ($result -eq 'True') { $f.'Anzahl True' = $f.'Anzahl True' + 1 } else { $f.'Anzahl False' = $f.'Anzahl False' + 1 }
        }
    }

    $settingCats = @{
        SwitchToMainLog        = 'Agent-Konfiguration'
        LogAgentStartupValues  = 'Start-Information'
        LogOptionState         = 'Agent-Optionen'
        LogAdvancedOptions     = 'Erweiterte Optionen'
        LogAgentSpecialFolders = 'Spezialordner'
    }
    $settingRows = [ordered]@{}
    $map = @{}
    foreach ($e in $entries) {
        if (-not $settingCats.ContainsKey($e.Method)) { continue }
        if ($e.Message -notmatch '->') { continue }
        $parts = ($e.Message -replace '^Detected ', '') -split '\s*->\s*', 2
        $key = $parts[0].Trim()
        if (-not $key) { continue }
        $value = ''
        if ($parts.Count -gt 1) { $value = $parts[1].Trim() }
        $cat = $settingCats[$e.Method]
        $settingRows["$cat|$key"] = [pscustomobject]@{ Zeile = $e.Line; Zeit = $e.Time; Kategorie = $cat; Einstellung = $key; Wert = $value }
        $map[$key] = $value
    }
    $settings = @($settingRows.Values | Sort-Object Zeile)

    $groupRows = @($problems | Group-Object Ursache | Sort-Object Count -Descending | ForEach-Object {
            $names = @($_.Group | ForEach-Object { $_.Element } | Where-Object { $_ } | Select-Object -Unique)
            $elements = '-'
            if ($names.Count) { $elements = $names -join ', ' }
            [pscustomobject]@{
                Ursache       = $_.Name
                Anzahl        = $_.Count
                Bereich       = (@($_.Group | ForEach-Object { $_.Bereich } | Select-Object -Unique) -join ', ')
                Elemente      = $elements
                'Erste Zeile' = $_.Group[0].Zeile
                'Erklärung'   = Get-WemCauseText $_.Name
            }
        })

    $actionTree = Get-WemActionTree $entries
    return [pscustomobject]@{
        Path       = $Path
        RunLabel   = $runLabel
        Header     = $Parsed.Header
        Entries    = $entries
        Problems   = $problems.ToArray()
        Groups     = $groupRows
        Entities   = $entities
        Phases     = $phases
        Triggers   = @($triggerMap.Values)
        Filters    = @($filterMap.Values)
        Settings   = $settings
        SettingMap = $map
        Applied    = $actionTree.Applied
        Excluded   = $actionTree.Excluded
    }
}

function Get-WemCatArea([string]$Type) {
    switch ($Type) {
        'Application' { return 'Anwendungen' }
        'Network Drive' { return 'Netzlaufwerke' }
        'Filesystem Operation' { return 'Dateisystem' }
        default { return 'Externe Aufgaben' }
    }
}

function Get-WemAppActionLabel([string]$Method) {
    switch ($Method) {
        'CreateDesktopShortcut' { return 'Desktop-Verknüpfung erstellen' }
        'CreateStartMenuShortcut' { return 'Startmenü-Verknüpfung erstellen' }
        'CreateStartMenuTree' { return 'Startmenü-Ordner anlegen' }
        'RemoveDesktopShortcut' { return 'Desktop-Verknüpfung entfernen' }
        'RemoveStartMenuShortcut' { return 'Startmenü-Verknüpfung entfernen' }
        'DoPinToTaskBar' { return 'An Taskleiste anheften' }
        'RemovePinnedToTaskBarShortcut' { return 'Von Taskleiste lösen' }
        'ProcessVuemAppAutoLaunch' { return 'Autostart' }
        'ProcessShortcutExistenceTest' { return 'Verknüpfungsziel prüfen' }
        'CheckFilterEnforcement' { return 'Filterprüfung' }
    }
    return $null
}

function Get-WemStepLabel([string]$Msg) {
    if ($Msg -match 'Processing Action Type (?<t>\d+)') { return "Action Type $($Matches['t'])" }
    if ($Msg -match 'already executed') { return 'Bereits ausgeführt' }
    if ($Msg -match 'Configured to be executed not at refresh') { return 'Nur bei Anmeldung (nicht bei Refresh)' }
    if ($Msg -match 'Source Path') { return 'Quelle prüfen' }
    if ($Msg -match 'Creating Destination Directory') { return 'Zielordner anlegen' }
    if ($Msg -match 'Starting File Copy') { return 'Datei kopieren' }
    if ($Msg -match 'Starting Directory Copy') { return 'Ordner kopieren' }
    if ($Msg -match 'Disconnecting existing') { return 'Vorhandene Verbindung trennen' }
    if ($Msg -match 'Connection Test') { return 'Verbindungstest' }
    if ($Msg -match 'Setting Network Drive Name') { return 'Laufwerksname setzen' }
    if ($Msg -match 'Starting Network Drive Connection') { return 'Verbindung herstellen' }
    $t = ($Msg -split ' -> ')[-1].Trim()
    if ($t.Length -gt 90) { $t = $t.Substring(0, 90) + '...' }
    return $t
}

function Get-WemActionState($e) {
    if ($e.Level -eq 'Exception' -or $e.Message -match 'Target not found') { return 'Fehler' }
    if ($e.Level -eq 'Warning') { return 'Warnung' }
    if ($e.Message -match 'already executed') { return 'Bereits ausgeführt' }
    if ($e.Message -match 'Configured to be executed not at refresh|Skipping execution') { return 'Übersprungen' }
    return 'OK'
}

function Get-WemElemState($El) {
    if ($El.Gefiltert) { return 'Gefiltert' }
    if ($El.Entfernt) { return 'Entfernt' }
    $states = @($El.Aktionen.Values | ForEach-Object { $_.Zustand })
    if ($El.Fehler.Count -gt 0 -or $states -contains 'Fehler') { return 'Fehler' }
    if ($states -contains 'OK' -or $states -contains 'Warnung') { return 'Angewendet' }
    if ($states -contains 'Bereits ausgeführt') { return 'Bereits ausgeführt' }
    if ($states -contains 'Übersprungen') { return 'Übersprungen' }
    if ($El.Verarbeitet) { return 'Verarbeitet' }
    return 'Zugewiesen, nicht verarbeitet'
}

function Get-WemActionTree($entries) {
    $catKeys = @('Anwendungen', 'Netzlaufwerke', 'Externe Aufgaben', 'Dateisystem')
    $catDefs = @(
        [pscustomobject]@{ Area = 'Anwendungen'; Name = 'Anwendungen' }
        [pscustomobject]@{ Area = 'Netzlaufwerke'; Name = 'Laufwerke' }
        [pscustomobject]@{ Area = 'Externe Aufgaben'; Name = 'Externe Aufgaben' }
        [pscustomobject]@{ Area = 'Dateisystem'; Name = 'Ordner und Dateien' }
    )
    $rank = @{ 'Fehler' = 4; 'Warnung' = 3; 'Übersprungen' = 2; 'OK' = 1 }
    $ruleNames = @{}
    foreach ($e in $entries) {
        if ($e.Message -match 'Detected Filter Rule -> (?<n>.+?) \(Id:(?<id>\d+)\)') { $ruleNames[$Matches['id']] = $Matches['n'] }
        elseif ($e.Message -match "Default 'Always True' Filter Rule \(Id:(?<id>\d+)\)") { $ruleNames[$Matches['id']] = 'Always True' }
    }

    $elems = @{}
    $byId = @{}
    $order = New-Object System.Collections.Generic.List[string]

    function New-WemElem([string]$Area, [string]$Name, [int]$Line) {
        return [pscustomobject]@{
            Area       = $Area
            Name       = $Name
            Zeile      = $Line
            Items      = New-Object System.Collections.Generic.List[string]
            Regel      = ''
            RegelId    = ''
            RegelZeile = 0
            Geerbt     = $false
            Treffer    = 0
            Gefiltert  = $false
            Entfernt   = $false
            Verarbeitet = $false
            BlockRules = New-Object System.Collections.Generic.List[string]
            Aktionen   = [ordered]@{}
            Fehler     = New-Object System.Collections.Generic.List[object]
            Zustand    = ''
        }
    }

    function Get-WemElem([string]$Area, [string]$Name, [string]$Id, [int]$Line) {
        $key = ''
        if ($Id -and $byId.ContainsKey("$Area|$Id")) { $key = $byId["$Area|$Id"] }
        if (-not $key) {
            $key = "$Area|$Name"
            if ($Area -eq 'Netzlaufwerke' -and $Name -match '^Laufwerk (?<l>[A-Z]):') { $key = "$Area|$($Matches['l'])" }
        }
        if (-not $elems.ContainsKey($key)) {
            $elems[$key] = New-WemElem $Area $Name $Line
            $order.Add($key)
        }
        if ($Id) { $byId["$Area|$Id"] = $key }
        return $elems[$key]
    }

    function Add-WemAction($El, [string]$Label, $E, [string]$State) {
        $prev = $El.Aktionen[$Label]
        if ($null -eq $prev -or $rank[$State] -gt $rank[$prev.Zustand]) {
            $El.Aktionen[$Label] = [pscustomobject]@{ Aktion = $Label; Zustand = $State; Zeile = $E.Line; Meldung = $E.Message }
        }
    }

    $cur = $null
    foreach ($e in $entries) {
        $m = $e.Message
        $ln = [int]$e.Line

        $asg = [regex]::Match($m, '^(?<t>Application|Network Drive|Filesystem Operation|External Task) -> (?<n>.+?) found for Item: (?<item>.+?) \(S-')
        if ($asg.Success) {
            $n = $asg.Groups['n'].Value
            $item = $asg.Groups['item'].Value
            $el = Get-WemElem (Get-WemCatArea $asg.Groups['t'].Value) $n '' $ln
            if (-not $el.Items.Contains($item)) { $el.Items.Add($item) }
            $cur = $null
            continue
        }

        $rm = [regex]::Match($m, '^Processing Unassigned Application -> (?<n>.+?) \(Id:(?<id>\d+)\)')
        if ($rm.Success) {
            $el = Get-WemElem 'Anwendungen' $rm.Groups['n'].Value $rm.Groups['id'].Value $ln
            $el.Entfernt = $true
            $cur = $null
            continue
        }

        $hd = [regex]::Match($m, '^Processing (?<t>Application|Network Drive|Filesystem Operation) -> (?<n>.+?) \(Id:(?<id>\d+)\)')
        if ($hd.Success) {
            $cat = Get-WemCatArea $hd.Groups['t'].Value
            $el = Get-WemElem $cat $hd.Groups['n'].Value $hd.Groups['id'].Value $ln
            $el.Verarbeitet = $true
            $cur = $null
            if ($cat -ne 'Anwendungen') { $cur = $el }
            continue
        }

        $fr = [regex]::Match($m, 'Now Starting Filter Rule Processing -> Filter Rule Id : (?<rid>\d+)')
        if ($fr.Success) {
            $rid = $fr.Groups['rid'].Value
            if ($cur -and -not $cur.BlockRules.Contains($rid)) { $cur.BlockRules.Add($rid) }
            continue
        }

        if ($e.Level -eq 'Warning') {
            $mm = [regex]::Match($m, 'Filter mismatch while processing Application: (?<n>.+?) -> Filter Rule (?<r>.+?) \(Id:(?<rid>\d+)\) Returned False \[Assigned to Item: (?<item>.+?) \(S-')
            if ($mm.Success) {
                $el = Get-WemElem 'Anwendungen' $mm.Groups['n'].Value '' $ln
                $item = $mm.Groups['item'].Value
                if (-not $el.Items.Contains($item)) { $el.Items.Add($item) }
                $el.Gefiltert = $true
                $el.Treffer = $el.Treffer + 1
                if (-not $el.Regel) {
                    $el.Regel = $mm.Groups['r'].Value
                    $el.RegelId = $mm.Groups['rid'].Value
                    $el.RegelZeile = $ln
                }
                continue
            }
        }

        if ($e.Level -eq 'Exception' -and $e.Area -in $catKeys) {
            $n = $e.Name
            $ex = [regex]::Match($m, 'Error while processing [^:]+: (?<n>.+?) for Item')
            if ($ex.Success) { $n = $ex.Groups['n'].Value }
            if ($n -or $e.Id) {
                $el = Get-WemElem $e.Area $n $e.Id $ln
                $el.Fehler.Add([pscustomobject]@{ Zeile = $ln; Meldung = $m })
            }
            continue
        }

        if ($e.Area -notin $catKeys) { continue }

        $ext = [regex]::Match($m, 'External Task: (?<n>.+?) Configured to be executed')
        if (-not $e.Id) {
            if ($ext.Success) {
                $el = Get-WemElem 'Externe Aufgaben' $ext.Groups['n'].Value '' $ln
                Add-WemAction $el 'Nur bei Anmeldung (nicht bei Refresh)' $e 'Übersprungen'
            }
            continue
        }

        if ($e.Area -eq 'Anwendungen') {
            $label = Get-WemAppActionLabel $e.Method
            if (-not $label) { continue }
        }
        else {
            $label = Get-WemStepLabel $m
        }
        $el = Get-WemElem $e.Area $e.Name $e.Id $ln
        Add-WemAction $el $label $e (Get-WemActionState $e)
    }

    foreach ($k in $order) {
        $el = $elems[$k]
        if ($el.Area -in @('Netzlaufwerke', 'Dateisystem') -and -not $el.RegelId -and $el.BlockRules.Count -eq 1) {
            $rid = $el.BlockRules[0]
            $el.RegelId = $rid
            $el.Regel = "Regel $rid"
            if ($ruleNames.ContainsKey($rid)) { $el.Regel = $ruleNames[$rid] }
            $el.Geerbt = $true
        }
        $el.Zustand = Get-WemElemState $el
    }

    $applied = New-Object System.Collections.Generic.List[object]
    $excluded = New-Object System.Collections.Generic.List[object]
    foreach ($cd in $catDefs) {
        $applList = New-Object System.Collections.Generic.List[object]
        $exclList = New-Object System.Collections.Generic.List[object]
        foreach ($k in $order) {
            $el = $elems[$k]
            if ($el.Area -ne $cd.Area) { continue }
            if ($el.Zustand -in @('Gefiltert', 'Übersprungen')) { $exclList.Add($el) } else { $applList.Add($el) }
        }
        if ($applList.Count -gt 0) { $applied.Add([pscustomobject]@{ Kategorie = $cd.Name; Elemente = $applList.ToArray() }) }
        if ($exclList.Count -gt 0) { $excluded.Add([pscustomobject]@{ Kategorie = $cd.Name; Elemente = $exclList.ToArray() }) }
    }

    return [pscustomobject]@{
        Applied  = $applied.ToArray()
        Excluded = $excluded.ToArray()
    }
}

function Get-WemOverviewText($d) {
    $e = $d.Entries
    $sm = $d.SettingMap
    $ev = @($e | Where-Object { $_.Level -eq 'Event' }).Count
    $wn = @($e | Where-Object { $_.Level -eq 'Warning' }).Count
    $ex = @($e | Where-Object { $_.Level -eq 'Exception' }).Count
    $dyn = @($e | Where-Object { $_.IsDynamic }).Count
    $rules = @($d.Filters | Where-Object { $_.Typ -eq 'Regel' }).Count
    $active = @($d.Phases | Where-Object { $_.Status -eq 'aktiv' }).Count
    $inactive = @($d.Phases | Where-Object { $_.Status -eq 'deaktiviert' }).Count
    $duration = (Get-WemSeconds $e[$e.Count - 1].Time) - (Get-WemSeconds $e[0].Time)
    if ($duration -lt 0) { $duration += 86400 }

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("WEM-Log:              $($d.Path)")
    $lines.Add("Analysierter Lauf:    $($d.RunLabel)")
    $lines.Add("Log-Start:            $($d.Header['LogStart'])")
    $lines.Add("Agent-Version:        $($d.Header['Version'])")
    $lines.Add("Benutzer:             $($sm['User Name'])")
    $lines.Add("Computer:             $($sm['Computer Name'])")
    $lines.Add("Client:               $($sm['ClientName'])")
    $lines.Add("Kontext:              $($sm['Execution Context'])")
    $lines.Add("Logon-Server:         $($sm['Logon Server'])")
    $lines.Add("Verbindung:           $($sm['Agent Connection State'])")
    $lines.Add("Ablaufdauer:          $duration s  ($($e[0].Time) - $($e[$e.Count - 1].Time))")
    $lines.Add('')
    $lines.Add("Einträge gesamt:      $($e.Count)  (Event $ev, Warning $wn, Exception $ex)")
    $lines.Add("Dynamic-Token-Zeilen: $dyn (standardmäßig ausgeblendet)")
    $lines.Add("Probleme:             $($d.Problems.Count)  (Warnungen $wn, Fehler $ex)")
    $lines.Add('')
    $lines.Add('Bereiche:')
    foreach ($area in $script:EntityAreas) {
        $ents = @($d.Entities | Where-Object { $_.Bereich -eq $area })
        $lines.Add(('  {0,-20} {1,3} Elemente | {2}' -f $area, $ents.Count, (Get-WemStatusText $ents)))
    }
    $lines.Add(('  {0,-20} {1,3} Regeln' -f 'Filter', $rules))
    $lines.Add(('  {0,-20} {1,3}' -f 'Event-Trigger', $d.Triggers.Count))
    $lines.Add(('  {0,-20} aktiv {1}, deaktiviert {2}' -f 'Ablaufphasen', $active, $inactive))
    $lines.Add('')
    $lines.Add('Fehler (Exception):')
    foreach ($p in @($d.Problems | Where-Object { $_.Ebene -eq 'Exception' })) {
        $lines.Add(('  Zeile {0,-6} {1} - {2}' -f $p.Zeile, $p.Element, $p.Ursache))
    }
    $lines.Add('')
    $lines.Add('Häufigste Ursachen:')
    foreach ($g in @($d.Groups | Select-Object -First 8)) {
        $lines.Add(('  {0,3}x  {1}  [{2}]' -f $g.Anzahl, $g.Ursache, $g.Elemente))
    }
    return ($lines -join [Environment]::NewLine)
}

function New-WemTable {
    param([object[]]$Rows, [string[]]$Columns)
    $dt = New-Object System.Data.DataTable
    $isInt = @{}
    foreach ($c in $Columns) {
        $sample = $Rows | Where-Object { $null -ne $_.$c } | Select-Object -First 1
        $isInt[$c] = [bool]($sample -and ($sample.$c -is [int]))
        $colType = [string]
        if ($isInt[$c]) { $colType = [int] }
        [void]$dt.Columns.Add($c, $colType)
    }
    foreach ($r in $Rows) {
        $row = $dt.NewRow()
        foreach ($c in $Columns) {
            $v = $r.$c
            if ($isInt[$c]) {
                if ($v -is [int]) { $row[$c] = $v } else { $row[$c] = [DBNull]::Value }
            }
            elseif ($null -eq $v) { $row[$c] = '' }
            else { $row[$c] = [string]$v }
        }
        $dt.Rows.Add($row)
    }
    return , $dt
}

function New-WemGrid {
    $grid = New-Object System.Windows.Forms.DataGridView
    $grid.Dock = 'Fill'
    $grid.ReadOnly = $true
    $grid.AllowUserToAddRows = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.AllowUserToResizeRows = $false
    $grid.RowHeadersVisible = $false
    $grid.SelectionMode = 'FullRowSelect'
    $grid.MultiSelect = $false
    $grid.AutoSizeColumnsMode = 'DisplayedCells'
    $grid.BackgroundColor = [System.Drawing.Color]::White
    return $grid
}

function Set-WemGridRows($Grid, $Rows, [string[]]$Columns) {
    $Grid.DataSource = $null
    $Grid.DataSource = New-WemTable -Rows $Rows -Columns $Columns
    if ($Grid.Columns.Count -gt 0) { $Grid.Columns[$Grid.Columns.Count - 1].AutoSizeMode = 'Fill' }
}

function Set-WemRowColors($Grid, [string]$Column, [hashtable]$Map) {
    if (-not $Grid.Columns.Contains($Column)) { return }
    foreach ($row in $Grid.Rows) {
        $key = [string]$row.Cells[$Column].Value
        if ($Map.ContainsKey($key)) { $row.DefaultCellStyle.BackColor = $Map[$key] }
    }
}

function Test-WemContains([string]$Text, [string]$Part) {
    if ([string]::IsNullOrEmpty($Text)) { return $false }
    return ($Text.IndexOf($Part, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
}

function Get-WemEntryRows {
    if ($null -eq $script:Data) { return @() }
    $ui = $script:Ui
    $text = $ui.Search.Text.Trim()
    $hide = $ui.HideDyn.Checked
    $quick = $script:Quick
    $picked = New-Object System.Collections.Generic.List[object]
    foreach ($e in $script:Data.Entries) {
        if ($hide -and $e.IsDynamic) { continue }
        if ($quick -eq 'Problem' -and $e.Level -eq 'Event') { continue }
        if ($quick -eq 'Fehler' -and $e.Level -ne 'Exception') { continue }
        if (@('Alle', 'Problem', 'Fehler') -notcontains $quick -and $e.Area -ne $quick) { continue }
        if ($text -and -not (Test-WemContains $e.Message $text) -and -not (Test-WemContains $e.Class $text) -and -not (Test-WemContains $e.Name $text)) { continue }
        $picked.Add([pscustomobject]@{
                Zeile   = $e.Line
                Zeit    = $e.Time
                Ebene   = $e.Level
                Bereich = $e.Area
                Klasse  = $e.Class
                Methode = $e.Method
                Meldung = $e.Message
            })
    }
    return $picked.ToArray()
}

function Update-WemEntryGrid {
    if ($null -eq $script:Data) { return }
    $rows = Get-WemEntryRows
    Set-WemGridRows $script:Ui.EntryGrid $rows $script:EntryColumns
    Set-WemRowColors $script:Ui.EntryGrid 'Ebene' $script:StatusColors
    $script:Ui.CountLabel.Text = "Angezeigt: $($rows.Count) von $($script:Data.Entries.Count)"
}

function Set-WemQuickFilter([string]$Name) {
    $script:Quick = $Name
    Update-WemEntryGrid
}

function Update-WemEntryDetail($Grid) {
    $info = $Grid.Tag
    $name = ''
    $selected = @($Grid.SelectedRows)
    if ($selected.Count) { $name = [string]$selected[0].Cells['Element'].Value }
    $rows = @()
    if ($script:Data -and $name) {
        $rows = @($script:Data.Entries | Where-Object {
                $_.Area -eq $info.Area -and ($_.Name -eq $name -or $_.Message.Contains("-> $name found for Item"))
            } | ForEach-Object {
                [pscustomobject]@{ Zeile = $_.Line; Zeit = $_.Time; Ebene = $_.Level; Status = $_.Status; Meldung = $_.Message }
            })
    }
    Set-WemGridRows $info.Detail $rows @('Zeile', 'Zeit', 'Ebene', 'Status', 'Meldung')
    Set-WemRowColors $info.Detail 'Status' $script:StatusColors
}

function Get-WemEntryIndex([int]$Line) {
    $list = $script:Data.Entries
    for ($i = 0; $i -lt $list.Count; $i++) {
        if ($list[$i].Line -eq $Line) { return $i }
    }
    return -1
}

function Show-WemEntryWindow([int]$Line) {
    $entries = $script:Data.Entries
    $idx = Get-WemEntryIndex $Line
    if ($idx -lt 0) { return }
    $e = $entries[$idx]
    $ctx = $null
    if ($e.Level -ne 'Event') { $ctx = Find-WemContext $entries $idx }
    $cause = '-'
    $explain = '-'
    if ($e.Cause) {
        $cause = $e.Cause
        $explain = Get-WemCauseText $e.Cause
    }
    $kontext = '-'
    if ($ctx) { $kontext = "Zeile $($ctx.Line): $($ctx.Message)" }
    $fields = [ordered]@{
        'Zeile'     = [string]$e.Line
        'Zeit'      = $e.Time
        'Ebene'     = $e.Level
        'Status'    = $e.Status
        'Bereich'   = $e.Area
        'Element'   = $(if ($e.Name) { $e.Name } else { '-' })
        'Id'        = $(if ($e.Id) { $e.Id } elseif ($ctx -and $ctx.Id) { $ctx.Id } else { '-' })
        'Klasse'    = $e.Class
        'Methode'   = $e.Method
        'Ursache'   = $cause
        'Erklärung' = $explain
        'Kontext'   = $kontext
        'Meldung'   = $e.Message
    }

    $labelFont = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
    $fieldTable = New-Object System.Windows.Forms.TableLayoutPanel
    $fieldTable.AutoSize = $true
    $fieldTable.ColumnCount = 2
    $fieldTable.RowCount = $fields.Count
    $fieldTable.Padding = [System.Windows.Forms.Padding]::new(8)
    [void]$fieldTable.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Absolute, 120)))
    [void]$fieldTable.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100)))
    $r = 0
    foreach ($key in $fields.Keys) {
        $k = New-Object System.Windows.Forms.Label
        $k.Text = $key
        $k.AutoSize = $true
        $k.Font = $labelFont
        $k.Margin = [System.Windows.Forms.Padding]::new(0, 3, 8, 6)
        $v = New-Object System.Windows.Forms.Label
        $v.Text = [string]$fields[$key]
        $v.AutoSize = $true
        $v.MaximumSize = [System.Drawing.Size]::new(820, 0)
        $v.Margin = [System.Windows.Forms.Padding]::new(0, 3, 0, 6)
        $fieldTable.Controls.Add($k, 0, $r)
        $fieldTable.Controls.Add($v, 1, $r)
        $r++
    }

    $from = [Math]::Max(0, $idx - 10)
    $to = [Math]::Min($entries.Count - 1, $idx + 3)
    $around = @(for ($i = $from; $i -le $to; $i++) {
            $x = $entries[$i]
            [pscustomobject]@{ Zeile = $x.Line; Zeit = $x.Time; Ebene = $x.Level; Bereich = $x.Area; Klasse = $x.Class; Meldung = $x.Message }
        })
    $grid = New-WemGrid
    Set-WemGridRows $grid $around @('Zeile', 'Zeit', 'Ebene', 'Bereich', 'Klasse', 'Meldung')
    Set-WemRowColors $grid 'Ebene' $script:StatusColors
    foreach ($row in $grid.Rows) {
        if ([int]$row.Cells['Zeile'].Value -eq $e.Line) {
            $row.Selected = $true
            $grid.FirstDisplayedScrollingRowIndex = [Math]::Max(0, $row.Index - 3)
        }
    }

    $caption = New-Object System.Windows.Forms.Label
    $caption.Text = 'Umgebung (10 Zeilen davor, 3 danach, markierte Zeile = dieser Eintrag):'
    $caption.AutoSize = $true
    $caption.Margin = [System.Windows.Forms.Padding]::new(8, 4, 0, 4)

    $layout = New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.ColumnCount = 1
    $layout.RowCount = 3
    [void]$layout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::AutoSize)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::AutoSize)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100)))
    $layout.Controls.Add($fieldTable, 0, 0)
    $layout.Controls.Add($caption, 0, 1)
    $layout.Controls.Add($grid, 0, 2)

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "WEM-Eintrag, Zeile $($e.Line) ($($e.Level))"
    $form.Size = [System.Drawing.Size]::new(1000, 720)
    $form.StartPosition = 'CenterParent'
    $form.Font = [System.Drawing.Font]::new('Segoe UI', 9)
    $form.Controls.Add($layout)
    $form.Show($script:Ui.Form)
}

function Invoke-WemRowOpen($Grid, [int]$RowIndex) {
    if ($RowIndex -lt 0 -or $null -eq $script:Data) { return }
    foreach ($c in @('Zeile', 'Erste Zeile', 'Letzte Zeile')) {
        if ($Grid.Columns.Contains($c)) {
            $value = $Grid.Rows[$RowIndex].Cells[$c].Value
            if ($value -is [int]) { Show-WemEntryWindow $value }
            return
        }
    }
}

function Add-WemOpenHandler($Grid) {
    $Grid.Add_CellDoubleClick({ param($s, $e) Invoke-WemRowOpen $s $e.RowIndex })
}

function Update-WemEntityView([string]$Area) {
    $grid = $script:Ui.Entity[$Area]
    $rows = @($script:Data.Entities | Where-Object { $_.Bereich -eq $Area })
    Set-WemGridRows $grid $rows @('Element', 'Id', 'Status', 'Fehler', 'Warnungen', 'Gefiltert', 'Zugewiesen', 'Einträge')
    Set-WemRowColors $grid 'Status' $script:StatusColors
    Update-WemEntryDetail $grid
}

function Get-WemCompareRows($A, $B) {
    $ka = @{}
    foreach ($x in $A.Entities) { $ka["$($x.Bereich)|$($x.Element)"] = $x }
    $kb = @{}
    foreach ($x in $B.Entities) { $kb["$($x.Bereich)|$($x.Element)"] = $x }
    $keys = @(@($ka.Keys) + @($kb.Keys) | Select-Object -Unique)
    $rows = foreach ($k in $keys) {
        $x = $ka[$k]
        $y = $kb[$k]
        $ref = $x
        if (-not $ref) { $ref = $y }
        $sa = '-'
        $fa = 0
        if ($x) { $sa = $x.Status; $fa = $x.Fehler }
        $sb = '-'
        $fb = 0
        if ($y) { $sb = $y.Status; $fb = $y.Fehler }
        $res = 'geändert'
        if (-not $x) { $res = 'nur in B' }
        elseif (-not $y) { $res = 'nur in A' }
        elseif ($sa -eq $sb -and $fa -eq $fb) { $res = 'gleich' }
        [pscustomobject]@{
            Bereich      = $ref.Bereich
            Element      = $ref.Element
            'Status A'   = $sa
            'Status B'   = $sb
            'Fehler A'   = $fa
            'Fehler B'   = $fb
            Vergleich    = $res
        }
    }
    return @($rows | Sort-Object @{ e = { $_.Vergleich -eq 'gleich' } }, Bereich, Element)
}

function Update-WemCompareView {
    $ui = $script:Ui
    $cols = @('Bereich', 'Element', 'Status A', 'Status B', 'Fehler A', 'Fehler B', 'Vergleich')
    if ($null -eq $script:Compare -or $null -eq $script:Data) {
        Set-WemGridRows $ui.CompareGrid @() $cols
        $ui.CompareInfo.Text = 'Kein zweites Log geladen. Button "Zweites Log vergleichen..." verwenden.'
        return
    }
    $rows = Get-WemCompareRows $script:Data $script:Compare
    Set-WemGridRows $ui.CompareGrid $rows $cols
    Set-WemRowColors $ui.CompareGrid 'Vergleich' $script:StatusColors
    $ui.CompareInfo.Text = "A: $($script:Data.Path)`r`nB: $($script:Compare.Path)"
}

function Draw-WemTimeline($pe, $Panel) {
    $g = $pe.Graphics
    $g.Clear([System.Drawing.Color]::White)
    if ($null -eq $script:Data) { return }
    $phases = @($script:Data.Phases)
    if ($phases.Count -eq 0) { return }
    $minLine = ($phases | Measure-Object -Property Zeile -Minimum).Minimum
    $maxLine = ($phases | Measure-Object -Property EndLine -Maximum).Maximum
    $span = [Math]::Max(1, $maxLine - $minLine)
    $width = $Panel.ClientSize.Width - 10
    $font = New-Object System.Drawing.Font('Segoe UI', 7.5)
    $i = 0
    foreach ($p in $phases) {
        $x = 5 + [int](($p.Zeile - $minLine) * $width / $span)
        $w = [Math]::Max(4, [int](($p.EndLine - $p.Zeile) * $width / $span) - 2)
        $y = 4 + (($i % 2) * 26)
        $color = [System.Drawing.Color]::FromArgb(120, 190, 120)
        if ($p.Status -eq 'deaktiviert') { $color = [System.Drawing.Color]::FromArgb(190, 190, 190) }
        elseif ($p.Fehler -gt 0) { $color = [System.Drawing.Color]::FromArgb(230, 110, 110) }
        elseif ($p.Warnungen -gt 0) { $color = [System.Drawing.Color]::FromArgb(245, 180, 80) }
        $brush = New-Object System.Drawing.SolidBrush $color
        $g.FillRectangle($brush, $x, $y, $w, 22)
        if ($w -gt 70) { $g.DrawString($p.Phase, $font, [System.Drawing.Brushes]::Black, [float]($x + 3), [float]($y + 4)) }
        $brush.Dispose()
        $i++
    }
    $font.Dispose()
}

function Update-WemPhaseDetail {
    $ui = $script:Ui
    $rows = @()
    $selected = @($ui.PhaseGrid.SelectedRows)
    if ($script:Data -and $selected.Count -gt 0) {
        $nr = [int]$selected[0].Cells['Nr'].Value
        $ph = @($script:Data.Phases | Where-Object { $_.Nr -eq $nr }) | Select-Object -First 1
        if ($ph) {
            $rows = @($script:Data.Entries | Where-Object {
                    $_.Line -ge $ph.Zeile -and $_.Line -lt $ph.EndLine -and -not ($ui.HideDyn.Checked -and $_.IsDynamic)
                } | ForEach-Object {
                    [pscustomobject]@{ Zeile = $_.Line; Zeit = $_.Time; Ebene = $_.Level; Status = $_.Status; Meldung = $_.Message }
                })
        }
    }
    Set-WemGridRows $ui.PhaseDetail $rows @('Zeile', 'Zeit', 'Ebene', 'Status', 'Meldung')
    Set-WemRowColors $ui.PhaseDetail 'Status' $script:StatusColors
}

function Update-WemAllViews {
    $d = $script:Data
    $ui = $script:Ui
    $ui.Overview.Text = Get-WemOverviewText $d
    Set-WemGridRows $ui.ErrGrid @($d.Problems) @('Zeile', 'Zeit', 'Ebene', 'Bereich', 'Element', 'Ursache', 'Meldung', 'Kontext')
    Set-WemRowColors $ui.ErrGrid 'Ebene' $script:StatusColors
    Set-WemGridRows $ui.GroupGrid @($d.Groups) @('Ursache', 'Anzahl', 'Bereich', 'Elemente', 'Erste Zeile', 'Erklärung')
    foreach ($area in $script:EntityAreas) { Update-WemEntityView $area }
    Update-WemActionTrees
    Set-WemGridRows $ui.FilterGrid @($d.Filters) @('Typ', 'Id', 'Name', 'Letztes Ergebnis', 'Anzahl True', 'Anzahl False', 'Letzte Zeile')
    Set-WemGridRows $ui.TriggerGrid @($d.Triggers) @('Id', 'Name', 'State', 'Aktion', 'Zeile')
    Set-WemGridRows $ui.SettingGrid @($d.Settings) @('Zeile', 'Zeit', 'Kategorie', 'Einstellung', 'Wert')
    Set-WemGridRows $ui.PhaseGrid @($d.Phases) @('Nr', 'Phase', 'Start', 'Dauer (s)', 'Status', 'Einträge', 'Warnungen', 'Fehler', 'Zeile')
    Set-WemRowColors $ui.PhaseGrid 'Status' $script:StatusColors
    Update-WemPhaseDetail
    $ui.Timeline.Invalidate()
    Update-WemEntryGrid
    Update-WemCompareView
    $ui.PathBox.Text = $d.Path
    $ui.Form.Text = "WEM-Log-Analyzer - $([System.IO.Path]::GetFileName($d.Path))"
    $ui.StatusLabel.Text = "Geladen: $($d.Path)"
}

function Update-WemRunList {
    $items = New-Object System.Collections.ArrayList
    [void]$items.Add([pscustomobject]@{ Nr = -1; Label = 'Alle Läufe' })
    foreach ($r in @($script:Parsed.Runs)) { [void]$items.Add($r) }
    $script:Ui.RunLoading = $true
    try {
        $box = $script:Ui.RunBox
        $box.DataSource = $null
        $box.DisplayMember = 'Label'
        $box.ValueMember = 'Nr'
        $box.DataSource = $items
        $box.SelectedIndex = $items.Count - 1
    }
    finally {
        $script:Ui.RunLoading = $false
    }
}

function Update-WemRunAnalysis {
    if ($null -eq $script:Parsed) { return }
    $sel = $script:Ui.RunBox.SelectedItem
    $nr = if ($sel) { [int]$sel.Nr } else { -1 }
    $script:Data = Get-WemAnalysis -Parsed $script:Parsed -Run $nr
    Update-WemAllViews
}

function Import-WemLogFile {
    param([string]$Path, [switch]$AsCompare)
    try {
        $parsed = Read-WemLog -Path $Path
        if ($AsCompare) {
            $script:Compare = Get-WemAnalysis -Parsed $parsed
            Update-WemCompareView
            $script:Ui.Tabs.SelectedTab = $script:Ui.ComparePage
            return
        }
        $script:Parsed = $parsed
        Update-WemRunList
        Update-WemRunAnalysis
    }
    catch {
        Show-WemMessage "Fehler beim Lesen der Datei:`n$($_.Exception.Message)" 'Error'
    }
}

function Show-WemMessage([string]$Text, [string]$Icon = 'Information') {
    [void][System.Windows.Forms.MessageBox]::Show($Text, 'WEM-Log-Analyzer', 'OK', $Icon)
}

function Show-WemOpenDialog([string]$InitialDir) {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'WEM-Log auswählen'
    $dlg.Filter = 'Log-Dateien (*.log;*.txt)|*.log;*.txt|Alle Dateien (*.*)|*.*'
    if ($InitialDir -and (Test-Path -LiteralPath $InitialDir)) { $dlg.InitialDirectory = $InitialDir }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dlg.FileName }
    return $null
}

function Invoke-WemOpenDialog {
    $dir = ''
    if ($script:Data) { $dir = Split-Path -Parent $script:Data.Path }
    $file = Show-WemOpenDialog -InitialDir $dir
    if ($file) { Import-WemLogFile -Path $file }
}

function Invoke-WemAutoLoad {
    $path = $script:AutoLogPath -replace '%username%', $env:USERNAME
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        Import-WemLogFile -Path $path
        return
    }
    Show-WemMessage "Automatisch zu ladende Datei nicht gefunden:`n$path`n`nPfad anpassen: `$AutoLogPath am Anfang des Skripts." 'Warning'
    $file = Show-WemOpenDialog -InitialDir (Split-Path -Parent $path)
    if ($file) { Import-WemLogFile -Path $file }
}

function Update-WemShareList {
    $items = New-Object System.Collections.ArrayList
    $share = $script:WemLogShare
    $status = ''
    try {
        if (Test-Path -LiteralPath $share -PathType Container) {
            $files = @(Get-ChildItem -LiteralPath $share -Filter '*_wem.log' -File -ErrorAction Stop | Sort-Object Name)
            foreach ($f in $files) {
                [void]$items.Add([pscustomobject]@{
                    Label = ('{0}   ({1:dd.MM.yyyy HH:mm})' -f $f.Name, $f.LastWriteTime)
                    Path  = $f.FullName
                })
            }
            $status = "$($items.Count) WEM-Log(s) in $share gefunden."
        }
        else {
            $status = "Share nicht erreichbar: $share"
        }
    }
    catch {
        $status = "Share nicht lesbar: $share ($($_.Exception.Message))"
    }

    $script:Ui.ShareLoading = $true
    try {
        $box = $script:Ui.ShareBox
        $box.DataSource = $null
        $box.DisplayMember = 'Label'
        $box.ValueMember = 'Path'
        $box.DataSource = $items
        $box.SelectedIndex = -1
    }
    finally {
        $script:Ui.ShareLoading = $false
    }
    $script:Ui.StatusLabel.Text = $status
}

function Invoke-WemShareSelection {
    $sel = $script:Ui.ShareBox.SelectedItem
    if ($null -eq $sel) { return }
    Import-WemLogFile -Path ([string]$sel.Path)
}

function Invoke-WemCompareDialog {
    $dir = ''
    if ($script:Data) { $dir = Split-Path -Parent $script:Data.Path }
    $file = Show-WemOpenDialog -InitialDir $dir
    if ($file) { Import-WemLogFile -Path $file -AsCompare }
}

function ConvertTo-WemHtmlText([string]$Text) {
    return [System.Net.WebUtility]::HtmlEncode($Text)
}

function ConvertTo-WemHtmlTable($Rows, [string[]]$Columns) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<table><tr>')
    foreach ($c in $Columns) { [void]$sb.Append("<th>$(ConvertTo-WemHtmlText $c)</th>") }
    [void]$sb.Append('</tr>')
    foreach ($r in @($Rows)) {
        $marker = [string]$r.Status + [string]$r.Ebene
        $cls = ''
        if ($marker -match 'Fehler|Exception') { $cls = ' class="f"' }
        elseif ($marker -match 'Warnung|Warning') { $cls = ' class="w"' }
        [void]$sb.Append("<tr$cls>")
        foreach ($c in $Columns) { [void]$sb.Append("<td>$(ConvertTo-WemHtmlText ([string]$r.$c))</td>") }
        [void]$sb.Append('</tr>')
    }
    [void]$sb.Append('</table>')
    return $sb.ToString()
}

function Export-WemHtml($Data, [string]$Path) {
    $sections = @(
        @{ T = 'Fehler-Ursachen'; R = $Data.Groups; C = @('Ursache', 'Anzahl', 'Bereich', 'Elemente', 'Erste Zeile', 'Erklärung') },
        @{ T = 'Fehler und Warnungen'; R = $Data.Problems; C = @('Zeile', 'Zeit', 'Ebene', 'Bereich', 'Element', 'Ursache', 'Meldung', 'Kontext') },
        @{ T = 'Anwendungen, Netzlaufwerke, Dateisystem, Externe Aufgaben'; R = $Data.Entities; C = @('Bereich', 'Element', 'Id', 'Status', 'Fehler', 'Warnungen', 'Gefiltert', 'Zugewiesen', 'Einträge') },
        @{ T = 'Filter'; R = $Data.Filters; C = @('Typ', 'Id', 'Name', 'Letztes Ergebnis', 'Anzahl True', 'Anzahl False', 'Letzte Zeile') },
        @{ T = 'Event-Trigger'; R = $Data.Triggers; C = @('Id', 'Name', 'State', 'Aktion', 'Zeile') },
        @{ T = 'Agent-Einstellungen'; R = $Data.Settings; C = @('Zeile', 'Zeit', 'Kategorie', 'Einstellung', 'Wert') },
        @{ T = 'Ablaufphasen'; R = $Data.Phases; C = @('Nr', 'Phase', 'Start', 'Dauer (s)', 'Status', 'Einträge', 'Warnungen', 'Fehler', 'Zeile') }
    )
    $html = New-Object System.Text.StringBuilder
    [void]$html.AppendLine('<!DOCTYPE html><html lang="de"><head><meta charset="utf-8"><title>WEM-Bericht</title>')
    [void]$html.AppendLine('<style>body{font-family:Segoe UI,Arial,sans-serif;margin:20px;color:#222} h2{margin-top:28px} table{border-collapse:collapse;width:100%;margin-bottom:12px} th,td{border:1px solid #ccc;padding:4px 6px;font-size:12px;text-align:left;vertical-align:top} th{background:#eee} tr.f td{background:#ffd6d6} tr.w td{background:#fff3cd} pre{background:#f7f7f7;padding:10px;font-size:12px}</style></head><body>')
    [void]$html.AppendLine('<h1>WEM-Bericht</h1>')
    [void]$html.AppendLine('<pre>' + (ConvertTo-WemHtmlText (Get-WemOverviewText $Data)) + '</pre>')
    foreach ($s in $sections) {
        [void]$html.AppendLine("<h2>$(ConvertTo-WemHtmlText $s.T)</h2>")
        [void]$html.AppendLine((ConvertTo-WemHtmlTable $s.R $s.C))
    }
    [void]$html.AppendLine('</body></html>')
    [System.IO.File]::WriteAllText($Path, $html.ToString(), (New-Object System.Text.UTF8Encoding($true)))
}

function Invoke-WemExport([string]$Kind) {
    if ($null -eq $script:Data) {
        Show-WemMessage 'Bitte zuerst ein WEM-Log laden.'
        return
    }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    if ($Kind -eq 'html') {
        $dlg.Filter = 'HTML-Bericht (*.html)|*.html'
        $dlg.FileName = 'WEM-Bericht.html'
    }
    else {
        $dlg.Filter = 'CSV (Semikolon getrennt)|*.csv'
        $dlg.FileName = 'WEM-Eintraege.csv'
    }
    $dir = Split-Path -Parent $script:Data.Path
    if ($dir -and (Test-Path -LiteralPath $dir)) { $dlg.InitialDirectory = $dir }
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    if ($Kind -eq 'html') {
        Export-WemHtml -Data $script:Data -Path $dlg.FileName
        Start-Process -FilePath $dlg.FileName
    }
    else {
        Get-WemEntryRows | Export-Csv -LiteralPath $dlg.FileName -NoTypeInformation -Delimiter ';' -Encoding UTF8
    }
    $script:Ui.StatusLabel.Text = "Exportiert: $($dlg.FileName)"
}

function New-WemButton([string]$Text, [int]$X, [int]$Y, [int]$W) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Location = [System.Drawing.Point]::new($X, $Y)
    $b.Size = [System.Drawing.Size]::new($W, 26)
    return $b
}

function New-WemLabel([string]$Text, [int]$X, [int]$Y) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.AutoSize = $true
    $l.Location = [System.Drawing.Point]::new($X, $Y)
    return $l
}

function New-WemPage([string]$Title, [System.Windows.Forms.Control]$Content) {
    $page = New-Object System.Windows.Forms.TabPage
    $page.Text = $Title
    $page.Controls.Add($Content)
    return $page
}

function New-WemEntityPage([string]$Area) {
    $split = New-Object System.Windows.Forms.SplitContainer
    $split.Dock = 'Fill'
    $split.Orientation = 'Horizontal'
    $master = New-WemGrid
    $detail = New-WemGrid
    $split.Panel1.Controls.Add($master)
    $split.Panel2.Controls.Add($detail)
    $master.Tag = @{ Area = $Area; Detail = $detail }
    $master.Add_SelectionChanged({ param($s, $e) Update-WemEntryDetail $s })
    Add-WemOpenHandler $detail
    $script:Ui.Entity[$Area] = $master
    $script:Ui.Splits += $split
    return New-WemPage $Area $split
}

function New-WemTreePage([string]$Title, [string]$Key) {
    $wrap = New-Object System.Windows.Forms.Panel
    $wrap.Dock = 'Fill'
    $tree = New-Object System.Windows.Forms.TreeView
    $tree.Dock = 'Fill'
    $tree.HideSelection = $false
    $tree.ShowNodeToolTips = $true
    $info = New-Object System.Windows.Forms.Label
    $info.Dock = 'Bottom'
    $info.Height = 58
    $info.Padding = New-Object System.Windows.Forms.Padding(6)
    $info.AutoEllipsis = $true
    $info.Text = 'Doppelklick auf einen Eintrag öffnet die Details.'
    $tree.Tag = $info
    $tree.Add_AfterSelect({ param($s, $e) Update-WemTreeInfo $s $e.Node })
    $tree.Add_NodeMouseDoubleClick({ param($s, $e) if ($null -ne $e.Node.Tag) { Show-WemEntryWindow ([int]$e.Node.Tag) } })
    $wrap.Controls.Add($tree)
    $wrap.Controls.Add($info)
    $script:Ui[$Key] = $tree
    return New-WemPage $Title $wrap
}

function Get-WemStateColor([string]$State) {
    switch ($State) {
        'Fehler' { return [System.Drawing.Color]::DarkRed }
        'Warnung' { return [System.Drawing.Color]::DarkOrange }
        'Zugewiesen, nicht verarbeitet' { return [System.Drawing.Color]::DarkOrange }
        'Gefiltert' { return [System.Drawing.Color]::Gray }
        'Entfernt' { return [System.Drawing.Color]::Gray }
        'Deaktiviert' { return [System.Drawing.Color]::Gray }
        'Übersprungen' { return [System.Drawing.Color]::SteelBlue }
        default { return [System.Drawing.Color]::DarkGreen }
    }
}

function Update-WemTreeInfo($Tree, $Node) {
    $info = $Tree.Tag
    if ($null -eq $Node) { return }
    if ($null -eq $Node.Tag) { $info.Text = $Node.Text; return }
    $idx = Get-WemEntryIndex ([int]$Node.Tag)
    if ($idx -lt 0) { $info.Text = "Zeile $($Node.Tag)"; return }
    $e = $script:Data.Entries[$idx]
    $info.Text = "Zeile: $($e.Line)   Zeit: $($e.Time)   Ebene: $($e.Level)   Bereich: $($e.Area)`r`n$($e.Message)"
}

function Get-WemStateIcon([string]$State) {
    switch ($State) {
        'Fehler' { return '✖' }
        'Gefiltert' { return '✖' }
        'Warnung' { return '⚠' }
        'Übersprungen' { return '○' }
        'Entfernt' { return '○' }
        'Zugewiesen, nicht verarbeitet' { return '○' }
        default { return '✔' }
    }
}

function Add-WemTreeNode($Parent, [string]$Text, [System.Drawing.Color]$Color, $Tag, [string]$Tip) {
    $n = New-Object System.Windows.Forms.TreeNode $Text
    $n.ForeColor = $Color
    if ($null -ne $Tag) { $n.Tag = [int]$Tag }
    if ($Tip) { $n.ToolTipText = $Tip }
    [void]$Parent.Nodes.Add($n)
    return $n
}

function Test-WemTreeMatch($El, [string]$Text) {
    if (-not $Text) { return $true }
    if (Test-WemContains $El.Name $Text) { return $true }
    if (Test-WemContains ([string]::Join(' ', $El.Items.ToArray())) $Text) { return $true }
    if (Test-WemContains $El.Regel $Text) { return $true }
    foreach ($a in @($El.Aktionen.Values)) { if (Test-WemContains $a.Aktion $Text) { return $true } }
    foreach ($f in $El.Fehler) { if (Test-WemContains $f.Meldung $Text) { return $true } }
    return $false
}

function Update-WemTreeView([string]$Key, $Categories) {
    $tree = $script:Ui[$Key]
    $text = $script:Ui.Search.Text.Trim()
    $boldFont = New-Object System.Drawing.Font($tree.Font, [System.Drawing.FontStyle]::Bold)
    $tree.BeginUpdate()
    $tree.Nodes.Clear()
    foreach ($cat in @($Categories)) {
        $elems = @($cat.Elemente | Where-Object { Test-WemTreeMatch $_ $text })
        if ($elems.Count -eq 0) { continue }
        $cn = New-Object System.Windows.Forms.TreeNode ("{0}  ({1})" -f $cat.Kategorie, $elems.Count)
        $cn.NodeFont = $boldFont
        [void]$tree.Nodes.Add($cn)
        foreach ($el in $elems) {
            $en = Add-WemTreeNode $cn ("{0} {1}  [{2}]" -f (Get-WemStateIcon $el.Zustand), $el.Name, $el.Zustand) (Get-WemStateColor $el.Zustand) $el.Zeile ''

            $items = [string]::Join(', ', $el.Items.ToArray())
            if ($items) { [void](Add-WemTreeNode $en "From Item : $items" ([System.Drawing.Color]::DimGray) $el.Zeile '') }

            if ($el.Gefiltert -or $el.Regel) {
                $ruleText = $el.Regel
                if ($el.Geerbt) { $ruleText += ' (geerbt)' }
                $ruleLine = if ($el.RegelZeile) { $el.RegelZeile } else { $el.Zeile }
                if ($el.Gefiltert) {
                    [void](Add-WemTreeNode $en "✖ With Filter : $ruleText" ([System.Drawing.Color]::DarkRed) $ruleLine "Filter Rule Id $($el.RegelId): nicht erfüllt")
                }
                else {
                    [void](Add-WemTreeNode $en "✔ With Filter : $ruleText" ([System.Drawing.Color]::DarkGreen) $ruleLine "Filter Rule Id $($el.RegelId)")
                }
            }

            $drive = [regex]::Match($el.Name, '^Laufwerk (?<l>[A-Z]):')
            if ($drive.Success) { [void](Add-WemTreeNode $en "Drive Letter : $($drive.Groups['l'].Value)" ([System.Drawing.Color]::DimGray) $el.Zeile '') }

            foreach ($a in @($el.Aktionen.Values)) {
                [void](Add-WemTreeNode $en ("{0} {1}  [{2}]" -f (Get-WemStateIcon $a.Zustand), $a.Aktion, $a.Zustand) (Get-WemStateColor $a.Zustand) $a.Zeile ([string]$a.Meldung))
            }
            foreach ($f in $el.Fehler) {
                [void](Add-WemTreeNode $en ("✖ Zeile {0}: {1}" -f $f.Zeile, $f.Meldung) ([System.Drawing.Color]::DarkRed) $f.Zeile ([string]$f.Meldung))
            }
        }
    }
    $tree.EndUpdate()
    $tree.ExpandAll()
}

function Update-WemActionTrees {
    if ($null -eq $script:Data) { return }
    Update-WemTreeView 'AppliedTree' @($script:Data.Applied)
    Update-WemTreeView 'ExcludedTree' @($script:Data.Excluded)
}

function New-WemForm {
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'WEM-Log-Analyzer'
    $form.Size = [System.Drawing.Size]::new(1400, 900)
    $form.MinimumSize = [System.Drawing.Size]::new(1000, 600)
    $form.StartPosition = 'CenterScreen'
    $form.Font = [System.Drawing.Font]::new('Segoe UI', 9)
    $script:Ui.Form = $form

    $top = New-Object System.Windows.Forms.Panel
    $top.Dock = 'Top'
    $top.Height = 142

    $pathBox = New-Object System.Windows.Forms.TextBox
    $pathBox.ReadOnly = $true
    $pathBox.Location = [System.Drawing.Point]::new(75, 11)
    $pathBox.Size = [System.Drawing.Size]::new(700, 23)
    $btnOpen = New-WemButton 'Datei öffnen...' 785 10 130
    $btnAuto = New-WemButton 'Automatisch laden' 921 10 150
    $btnCompare = New-WemButton 'Zweites Log vergleichen...' 1077 10 200

    $search = New-Object System.Windows.Forms.TextBox
    $search.Location = [System.Drawing.Point]::new(75, 44)
    $search.Size = [System.Drawing.Size]::new(260, 23)
    $chkHide = New-Object System.Windows.Forms.CheckBox
    $chkHide.Text = 'Dynamic-Token-Zeilen ausblenden'
    $chkHide.Checked = $true
    $chkHide.AutoSize = $true
    $chkHide.Location = [System.Drawing.Point]::new(350, 46)
    $btnCsv = New-WemButton 'CSV exportieren...' 1077 42 130
    $btnHtml = New-WemButton 'HTML-Bericht...' 1215 42 150

    $top.Controls.Add((New-WemLabel 'Log-Datei:' 10 14))
    $top.Controls.Add($pathBox)
    $top.Controls.Add($btnOpen)
    $top.Controls.Add($btnAuto)
    $top.Controls.Add($btnCompare)
    $top.Controls.Add((New-WemLabel 'Suche:' 10 47))
    $top.Controls.Add($search)
    $top.Controls.Add($chkHide)
    $top.Controls.Add($btnCsv)
    $top.Controls.Add($btnHtml)
    $top.Controls.Add((New-WemLabel 'Schnellfilter:' 10 81))

    $runCaption = New-WemLabel 'Lauf:' 580 47
    $runBox = New-Object System.Windows.Forms.ComboBox
    $runBox.DropDownStyle = 'DropDownList'
    $runBox.Location = [System.Drawing.Point]::new(630, 43)
    $runBox.Size = [System.Drawing.Size]::new(440, 23)
    $top.Controls.Add($runCaption)
    $top.Controls.Add($runBox)

    $shareCaption = New-WemLabel 'Gefundene Logs:' 10 113
    $shareBox = New-Object System.Windows.Forms.ComboBox
    $shareBox.DropDownStyle = 'DropDownList'
    $shareBox.Location = [System.Drawing.Point]::new(120, 109)
    $shareBox.Size = [System.Drawing.Size]::new(640, 23)
    $btnShare = New-WemButton 'Aktualisieren' 785 108 130
    $top.Controls.Add($shareCaption)
    $top.Controls.Add($shareBox)
    $top.Controls.Add($btnShare)

    $quickItems = @(
        @('Alle', 'Alle'), @('Problem', 'Probleme'), @('Fehler', 'Nur Fehler'), @('Anwendungen', 'Anwendungen'),
        @('Netzlaufwerke', 'Netzlaufwerke'), @('Dateisystem', 'Dateisystem'), @('Externe Aufgaben', 'Externe Aufgaben'),
        @('Filter', 'Filter'), @('Event-Trigger', 'Event-Trigger')
    )
    $x = 95
    foreach ($q in $quickItems) {
        $b = New-WemButton $q[1] $x 76 120
        $b.Tag = $q[0]
        $b.Add_Click({ param($s, $e) Set-WemQuickFilter $s.Tag })
        $top.Controls.Add($b)
        $x += 126
    }

    $status = New-Object System.Windows.Forms.StatusStrip
    $statusLabel = New-Object System.Windows.Forms.ToolStripStatusLabel
    $statusLabel.Text = 'Bereit. Bitte ein WEM-Log öffnen.'
    $statusLabel.Spring = $true
    $statusLabel.TextAlign = 'MiddleLeft'
    $countLabel = New-Object System.Windows.Forms.ToolStripStatusLabel
    [void]$status.Items.Add($statusLabel)
    [void]$status.Items.Add($countLabel)

    $tabs = New-Object System.Windows.Forms.TabControl
    $tabs.Dock = 'Fill'

    $ov = New-Object System.Windows.Forms.TextBox
    $ov.Multiline = $true
    $ov.ReadOnly = $true
    $ov.ScrollBars = 'Both'
    $ov.WordWrap = $false
    $ov.Dock = 'Fill'
    $ov.Font = [System.Drawing.Font]::new('Consolas', 10)
    $script:Ui.Overview = $ov
    [void]$tabs.TabPages.Add((New-WemPage 'Übersicht' $ov))

    $script:Ui.ErrGrid = New-WemGrid
    [void]$tabs.TabPages.Add((New-WemPage 'Fehler und Warnungen' $script:Ui.ErrGrid))
    $script:Ui.GroupGrid = New-WemGrid
    [void]$tabs.TabPages.Add((New-WemPage 'Fehler-Ursachen' $script:Ui.GroupGrid))

    foreach ($area in $script:EntityAreas) { [void]$tabs.TabPages.Add((New-WemEntityPage $area)) }
    [void]$tabs.TabPages.Add((New-WemTreePage 'Angewendete Aktionen' 'AppliedTree'))
    [void]$tabs.TabPages.Add((New-WemTreePage 'Ausgeschlossene Aktionen' 'ExcludedTree'))

    $script:Ui.FilterGrid = New-WemGrid
    [void]$tabs.TabPages.Add((New-WemPage 'Filter' $script:Ui.FilterGrid))
    $script:Ui.TriggerGrid = New-WemGrid
    [void]$tabs.TabPages.Add((New-WemPage 'Event-Trigger' $script:Ui.TriggerGrid))
    $script:Ui.SettingGrid = New-WemGrid
    [void]$tabs.TabPages.Add((New-WemPage 'Agent-Einstellungen' $script:Ui.SettingGrid))

    $phaseWrap = New-Object System.Windows.Forms.Panel
    $phaseWrap.Dock = 'Fill'
    $phaseSplit = New-Object System.Windows.Forms.SplitContainer
    $phaseSplit.Dock = 'Fill'
    $phaseSplit.Orientation = 'Horizontal'
    $script:Ui.PhaseGrid = New-WemGrid
    $script:Ui.PhaseDetail = New-WemGrid
    $phaseSplit.Panel1.Controls.Add($script:Ui.PhaseGrid)
    $phaseSplit.Panel2.Controls.Add($script:Ui.PhaseDetail)
    $script:Ui.Splits += $phaseSplit
    $tl = New-Object System.Windows.Forms.Panel
    $tl.Dock = 'Top'
    $tl.Height = 58
    $tl.BackColor = [System.Drawing.Color]::White
    $tl.Add_Paint({ param($s, $pe) Draw-WemTimeline $pe $s })
    $script:Ui.Timeline = $tl
    $phaseWrap.Controls.Add($phaseSplit)
    $phaseWrap.Controls.Add($tl)
    [void]$tabs.TabPages.Add((New-WemPage 'Bereiche und Zeitleiste' $phaseWrap))

    $script:Ui.EntryGrid = New-WemGrid
    [void]$tabs.TabPages.Add((New-WemPage 'Alle Einträge' $script:Ui.EntryGrid))

    $cmpWrap = New-Object System.Windows.Forms.Panel
    $cmpWrap.Dock = 'Fill'
    $script:Ui.CompareGrid = New-WemGrid
    $cmpInfo = New-Object System.Windows.Forms.Label
    $cmpInfo.Dock = 'Top'
    $cmpInfo.Height = 40
    $cmpInfo.Padding = New-Object System.Windows.Forms.Padding(4)
    $script:Ui.CompareInfo = $cmpInfo
    $cmpWrap.Controls.Add($script:Ui.CompareGrid)
    $cmpWrap.Controls.Add($cmpInfo)
    $script:Ui.ComparePage = New-WemPage 'Vergleich' $cmpWrap
    [void]$tabs.TabPages.Add($script:Ui.ComparePage)

    $script:Ui.Tabs = $tabs
    $script:Ui.PathBox = $pathBox
    $script:Ui.Search = $search
    $script:Ui.HideDyn = $chkHide
    $script:Ui.StatusLabel = $statusLabel
    $script:Ui.CountLabel = $countLabel
    $script:Ui.RunBox = $runBox
    $script:Ui.ShareBox = $shareBox

    $script:Ui.PhaseGrid.Add_SelectionChanged({ Update-WemPhaseDetail })
    $btnOpen.Add_Click({ Invoke-WemOpenDialog })
    $btnAuto.Add_Click({ Invoke-WemAutoLoad })
    $btnCompare.Add_Click({ Invoke-WemCompareDialog })
    $btnCsv.Add_Click({ Invoke-WemExport 'csv' })
    $btnHtml.Add_Click({ Invoke-WemExport 'html' })
    $search.Add_TextChanged({ Update-WemEntryGrid; Update-WemActionTrees })
    $chkHide.Add_CheckedChanged({ Update-WemEntryGrid; Update-WemPhaseDetail })
    $runBox.Add_SelectedIndexChanged({ if (-not $script:Ui.RunLoading) { Update-WemRunAnalysis } })
    $shareBox.Add_SelectedIndexChanged({ if (-not $script:Ui.ShareLoading) { Invoke-WemShareSelection } })
    $btnShare.Add_Click({ Update-WemShareList })
    $form.Add_Shown({ foreach ($sp in $script:Ui.Splits) { $sp.SplitterDistance = [int]($sp.Height * 0.45) }; Update-WemShareList })

    foreach ($g in @($script:Ui.ErrGrid, $script:Ui.GroupGrid, $script:Ui.EntryGrid, $script:Ui.FilterGrid, $script:Ui.TriggerGrid, $script:Ui.SettingGrid, $script:Ui.PhaseDetail)) {
        Add-WemOpenHandler $g
    }

    $form.Controls.Add($tabs)
    $form.Controls.Add($status)
    $form.Controls.Add($top)
    return $form
}

function Start-WemGui {
    param([string]$Path)
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $form = New-WemForm
    if ($Path) { Import-WemLogFile -Path $Path }
    [void]$form.ShowDialog()
}

if ($MyInvocation.InvocationName -ne '.') { Start-WemGui -Path $LogPath }
