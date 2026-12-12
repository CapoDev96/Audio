# ===========================================================================
# INSTALL "AUDIO" ON THIS WINDOWS PC
#
#     installer.cmd                     (double-click, at the root of the project)
#     installer.cmd -All                (install every optional component without asking)
#     installer.cmd -Language fr        (set the app's interface language without asking)
#     installer.cmd -Uninstall          (remove the app, its shortcuts and, if you agree, the offline voices;
#                                        your files and settings are kept)
#     .\tools\installer.ps1 [-All] [-Yes] [-Language <code>] [-Folder <dir>] [-Desktop <dir>] [-Menu <dir>]
#
# Installs the app in the user's programs folder (no administrator rights needed),
# asks for the interface language, offers a Desktop shortcut, ffmpeg for videos
# and the offline voices (Piper) for the interface language.
# Safe to run again: whatever is already in place is kept.
# Saved as UTF-8 WITH BOM (non-ASCII text under Windows PowerShell 5.1).
# ===========================================================================
param(
    [switch] $All,                                                        # install every optional component, no question about them
    [switch] $Yes,                                                        # no questions at all: take the defaults (tests, re-installs)
    [switch] $Uninstall,
    [string] $Language = '',                                              # interface language code (en, fr, nl, de, es, it, pt, pl, uk, nb)
    [string] $Folder  = (Join-Path $env:LOCALAPPDATA 'Programs\Audio'),   # where the app goes
    [string] $Desktop = [Environment]::GetFolderPath('Desktop'),          # change it to test without touching the real Desktop
    [string] $Menu    = [Environment]::GetFolderPath('Programs'),         # Start menu
    # Advanced, for tests only: the settings file the language is written to
    # (default %USERPROFILE%\Music\Audio\settings.json, also settable with the AUDIO_SETTINGS variable).
    [string] $SettingsFile = $(if ($env:AUDIO_SETTINGS) { $env:AUDIO_SETTINGS } else { Join-Path $env:USERPROFILE 'Music\Audio\settings.json' })
)

# "Continue": with "Stop", PowerShell 5.1 treats the slightest winget / pip message
# on stderr as a fatal error. Results are checked by hand instead.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$root     = Split-Path -Parent $PSScriptRoot          # the .ps1 lives in <project>\tools\
$workshop = Join-Path $env:TEMP 'audio-install'
$summary  = New-Object System.Collections.Generic.List[string]
$SettingsFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SettingsFile)

# === PROJECT SETTINGS ======================================================
$PROJECT = 'audio'
# GitHub repository "owner/name": the app is then taken from the latest Release (Audio-windows.zip).
# Empty: the app is taken next to the installer (dist\Audio), otherwise built from the source code.
$GITHUB_REPO = 'CapoDev96/Audio'
$EXE        = Join-Path $Folder 'Audio.exe'
$ICON       = Join-Path $Folder 'icone.ico'
$LINK_NAME  = 'audio.lnk'
$WEBVIEW2   = '{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
# Interface languages of the app (code = native name); the first one is the default.
$LANGUAGES = [ordered]@{
    en = 'English'; fr = 'Français'; nl = 'Nederlands'; de = 'Deutsch'; es = 'Español'
    it = 'Italiano'; pt = 'Português'; pl = 'Polski'; uk = 'Українська'; nb = 'Norsk'
}
$DEFAULT_LANGUAGE = 'en'
# Offline voices (Piper): the voice prepared for each interface language. Only its locale
# (fr-FR, ...) matters: ui/piper_voices.json gives the Piper voice of that locale.
$OFFLINE_VOICE = [ordered]@{
    en = 'en-US-AvaNeural'; fr = 'fr-FR-YvetteNeural'; nl = 'nl-NL-ColetteNeural'; de = 'de-DE-TanjaNeural'
    es = 'es-ES-XimenaNeural'; it = 'it-IT-ElsaNeural'; pt = 'pt-PT-RaquelNeural'; pl = 'pl-PL-ZofiaNeural'
    uk = 'uk-UA-PolinaNeural'; nb = 'nb-NO-PernilleNeural'
}
# Where the app keeps the offline engine and voices (the same folder as offline.py): app data, not the user's files.
$OFFLINE_DIR = Join-Path $env:LOCALAPPDATA 'Audio\offline'
# === END OF SETTINGS =======================================================


function Write-Step([string] $t) { Write-Host ''; Write-Host "-- $t " -ForegroundColor Cyan }
function Write-Ok([string] $t)   { Write-Host "   OK  $t" -ForegroundColor Green }
function Write-Info([string] $t) { Write-Host "       $t" }
function Write-Warn([string] $t) { Write-Host "   !!  $t" -ForegroundColor Yellow; $script:summary.Add($t) }
function Read-YesNo([string] $question, [bool] $default = $true) {
    if ($Yes) { return $default }
    $r = Read-Host ("   ?   $question (" + $(if ($default) { 'Y/n' } else { 'y/N' }) + ')')
    if ([string]::IsNullOrWhiteSpace($r)) { return $default }
    $r = $r.Trim().ToLower()
    return ($r.StartsWith('y') -or $r.StartsWith('o'))
}
function Update-PathVariable {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}
function Install-WithWinget([string] $id) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return $false }
    winget install --id $id --exact --silent --accept-package-agreements --accept-source-agreements | Out-Host
    Update-PathVariable
    return $true
}
function New-Shortcut([string] $link) {
    New-Item -ItemType Directory -Force (Split-Path -Parent $link) | Out-Null
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
    $s.TargetPath = $EXE
    $s.WorkingDirectory = $Folder
    $s.IconLocation = "$ICON,0"
    $s.Description = 'audio: text to MP3 or to MP4 video'
    $s.Save()
}
function Test-AudioRunning {
    return [bool] (Get-Process Audio -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $EXE })
}
function Test-WebView2 {
    foreach ($k in "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\$WEBVIEW2",
                   "HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\$WEBVIEW2",
                   "HKCU:\Software\Microsoft\EdgeUpdate\Clients\$WEBVIEW2") {
        $v = (Get-ItemProperty $k -ErrorAction SilentlyContinue).pv
        if ($v -and $v -ne '0.0.0.0') { return $true }
    }
    return $false
}
function Test-Ffmpeg {
    if (Get-Command ffmpeg -ErrorAction SilentlyContinue) { return $true }
    if (Test-Path (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe')) { return $true }
    return [bool] (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages') -Filter ffmpeg.exe -Recurse -Depth 5 -ErrorAction SilentlyContinue | Select-Object -First 1)
}
function Test-OfflineReady([string] $voice) {
    # The engine and the Piper voice of this language are already downloaded (the same files as offline.ready()).
    if (-not (Test-Path (Join-Path $OFFLINE_DIR 'piper\piper.exe'))) { return $false }
    $table = $null
    foreach ($f in (Join-Path $root 'ui\piper_voices.json'), (Join-Path $Folder '_internal\ui\piper_voices.json')) {
        if (-not $table -and (Test-Path -LiteralPath $f)) {
            try { $table = [IO.File]::ReadAllText($f) | ConvertFrom-Json -ErrorAction Stop } catch {}
        }
    }
    if (-not $table) { return $false }
    $parts = $voice.Split('-')
    $entry = $table.(($parts[0..($parts.Count - 2)]) -join '-')
    if (-not $entry) { $entry = $table.(($parts[0..1]) -join '-') }
    if (-not $entry -or -not $entry.female) { return $false }
    $model = Join-Path $OFFLINE_DIR ('voices\' + $entry.female.key + '.onnx')
    return ((Test-Path -LiteralPath $model) -and (Test-Path -LiteralPath "$model.json"))
}
function Invoke-PrepareOffline([string] $voice) {
    # "Audio.exe --prepare-offline <voice> female" downloads the engine and the voice, then exits (0 = ready).
    # Waits at most 20 minutes; a version of the app without this option opens its window instead: it is closed.
    try {
        $p = Start-Process $EXE -ArgumentList '--prepare-offline', $voice, 'female' -WorkingDirectory $Folder -PassThru -ErrorAction Stop
    } catch { return $false }
    $null = $p.Handle                     # keeps the exit code readable once the process has ended
    $deadline = (Get-Date).AddMinutes(20)
    while (-not $p.WaitForExit(1000)) {
        $p.Refresh()
        if ($p.MainWindowTitle -eq 'audio' -or (Get-Date) -gt $deadline) { $p | Stop-Process -Force; return $false }
    }
    return ($p.ExitCode -eq 0)
}
function Get-FolderSize([string] $d) {
    $s = (Get-ChildItem $d -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    return ('{0} MB' -f [math]::Round([double] $s / 1MB))
}
function Get-Fingerprint([string] $d) {
    if (-not (Test-Path $d)) { return '' }
    $l = Get-ChildItem $d -Recurse -File | Where-Object { $_.Name -ne 'icone.ico' } | Sort-Object FullName |
         ForEach-Object { $_.FullName.Substring($d.Length) + '|' + $_.Length + '|' + $_.LastWriteTimeUtc.Ticks }
    return ($l -join "`n")
}
function Find-Python {
    # Python 3.10 or later. Skips the fake python.exe of the Microsoft Store (it opens the Store).
    foreach ($c in @('py -3.12', 'py -3.13', 'py -3.11', 'py -3.10', 'python')) {
        $parts = $c.Split(' ')
        $exe = Get-Command $parts[0] -ErrorAction SilentlyContinue
        if (-not $exe -or $exe.Source -like '*WindowsApps*') { continue }
        $args2 = @($parts | Select-Object -Skip 1) + @('-c', 'import sys; assert sys.version_info >= (3, 10); print(sys.executable)')   # no double quotes: PowerShell 5.1 strips them
        $path = (& $parts[0] @args2) 2>$null
        if ($LASTEXITCODE -eq 0 -and $path -and (Test-Path $path)) { return $path.Trim() }
    }
    return $null
}

# -- Interface language (settings file shared with the app) -----------------
# settings.json is a JSON object; the app reads it as UTF-8 (BOM tolerated). Only the
# "ui_language" key is written here: every other key is kept as it is.
function Read-Settings([switch] $WithOldFile) {
    # Returns the settings object (an empty one if there is no file), or $null if the file is not a JSON object.
    # -WithOldFile: when settings.json does not exist yet, start from the old reglages.json (the app migrates it).
    $src = $SettingsFile
    if (-not (Test-Path -LiteralPath $src)) {
        $old = Join-Path (Split-Path -Parent $SettingsFile) 'reglages.json'
        if ($WithOldFile -and (Test-Path -LiteralPath $old)) { $src = $old } else { return New-Object PSObject }
    }
    try {
        $txt = [IO.File]::ReadAllText($src)          # UTF-8, a BOM is detected and dropped
        if ([string]::IsNullOrWhiteSpace($txt)) { return New-Object PSObject }
        $o = $txt | ConvertFrom-Json -ErrorAction Stop
        if ($o -and $o.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) { return $o }
    } catch {}
    return $null
}
function Get-LanguageCode([string] $t) {
    # "fr", "FR" or "Français" -> "fr"; anything else -> $null
    if ([string]::IsNullOrWhiteSpace($t)) { return $null }
    $t = $t.Trim().ToLower()
    foreach ($k in $LANGUAGES.Keys) { if ($t -eq $k -or $t -eq $LANGUAGES[$k].ToLower()) { return $k } }
    return $null
}
function Read-Language([string] $default) {
    Write-Host ''
    Write-Host '  Languages available for the app:'
    $codes = @($LANGUAGES.Keys)
    for ($i = 0; $i -lt $codes.Count; $i += 2) {
        $line = '    ' + ('{0}  {1}' -f $codes[$i], $LANGUAGES[$codes[$i]]).PadRight(22)
        if ($i + 1 -lt $codes.Count) { $line += ('{0}  {1}' -f $codes[$i + 1], $LANGUAGES[$codes[$i + 1]]) }
        Write-Host $line
    }
    while ($true) {
        $r = Read-Host "   ?   Language of the app? [$default]"
        if ([string]::IsNullOrWhiteSpace($r)) { return $default }
        $c = Get-LanguageCode $r
        if ($c) { return $c }
        Write-Host "       Unknown language: $($r.Trim()). Type one of the codes above, for example en." -ForegroundColor Yellow
    }
}
function Save-Language([string] $code) {
    $s = Read-Settings -WithOldFile
    if ($null -eq $s) {
        # not valid JSON: keep a copy for the user, then start from an empty object
        if (Test-Path -LiteralPath $SettingsFile) { Copy-Item -LiteralPath $SettingsFile "$SettingsFile.bak" -Force }
        Write-Warn "The settings file was not valid JSON: a copy was kept as $SettingsFile.bak"
        $s = New-Object PSObject
    }
    $s | Add-Member -NotePropertyName ui_language -NotePropertyValue $code -Force
    New-Item -ItemType Directory -Force (Split-Path -Parent $SettingsFile) | Out-Null
    $json = ConvertTo-Json -InputObject $s -Depth 32 -Compress
    [IO.File]::WriteAllText($SettingsFile, $json, (New-Object Text.UTF8Encoding $false))   # UTF-8 without BOM
}

# -- Uninstall ---------------------------------------------------------------
if ($Uninstall) {
    Write-Host ''
    Write-Host '  UNINSTALLING AUDIO' -ForegroundColor White
    if (Test-AudioRunning) { Get-Process Audio | Where-Object { $_.Path -eq $EXE } | Stop-Process -Force; Start-Sleep 1 }
    foreach ($l in (Join-Path $Desktop $LINK_NAME), (Join-Path $Menu $LINK_NAME)) {
        if (Test-Path $l) { Remove-Item $l -Force; Write-Ok "Shortcut removed: $l" }
    }
    if (Test-Path $EXE) { Remove-Item $Folder -Recurse -Force; Write-Ok "App removed: $Folder" }
    elseif (Test-Path $Folder) { Write-Host "   !!  $Folder does not contain Audio.exe: left untouched." -ForegroundColor Yellow }
    # offline voices: app data downloaded by the app, not files created by the user
    if (Test-Path $OFFLINE_DIR) {
        if (Read-YesNo "Also remove the offline voices ($(Get-FolderSize $OFFLINE_DIR) in $OFFLINE_DIR)?" $true) {
            Remove-Item $OFFLINE_DIR -Recurse -Force
            if (Test-Path $OFFLINE_DIR) { Write-Host "   !!  Some offline voice files could not be removed: $OFFLINE_DIR" -ForegroundColor Yellow }
            else { Write-Ok "Offline voices removed: $OFFLINE_DIR" }
            $dataDir = Split-Path -Parent $OFFLINE_DIR
            if ((Test-Path $dataDir) -and -not (Get-ChildItem $dataDir -Force | Select-Object -First 1)) { Remove-Item $dataDir -Force }
        } else { Write-Info "Offline voices kept: $OFFLINE_DIR" }
    }
    Write-Info 'Your files (Music\Audio) and your settings are kept.'
    Write-Host ''
    exit 0
}

# -- Install -------------------------------------------------------------------
Write-Host ''
Write-Host '  INSTALLING AUDIO' -ForegroundColor White
Write-Host "  Folder: $Folder"
New-Item -ItemType Directory -Force $workshop | Out-Null
$n = 7

# First question: the interface language. Default: the one already saved (re-install), otherwise English.
$current = Read-Settings
$savedLanguage = if ($current) { Get-LanguageCode ([string] $current.ui_language) } else { $null }
$defaultLanguage = if ($savedLanguage) { $savedLanguage } else { $DEFAULT_LANGUAGE }
$lang = $null
if ($Language) {
    $lang = Get-LanguageCode $Language
    if (-not $lang) { Write-Warn "Unknown language '$Language' (codes: $(@($LANGUAGES.Keys) -join ', '))." }
}
if (-not $lang) { $lang = if ($Yes) { $defaultLanguage } else { Read-Language $defaultLanguage } }
$langLabel = "$lang ($($LANGUAGES[$lang]))"
$offlineVoice = $OFFLINE_VOICE[$lang]

# Offered components (optional and comfort): a single "install everything?" question
$OFFERED = @(
    @{ Key = 'ffmpeg';  Name = 'ffmpeg'; Reason = 'to create MP4 videos (~100 MB)'; Present = { Test-Ffmpeg } }
    @{ Key = 'offline'; Name = 'Offline voices (Piper)'; Reason = 'voices that work without internet, ~85 MB for the engine + one voice'; Present = { Test-OfflineReady $offlineVoice } }
    @{ Key = 'desktop'; Name = 'Desktop shortcut'; Reason = 'start audio with a double-click'; Present = { Test-Path (Join-Path $Desktop $LINK_NAME) } }
)
$toOffer = @($OFFERED | Where-Object { -not (& $_.Present) })
$choice = @{}
if ($toOffer.Count -gt 0) {
    $takeAll = [bool] $All
    if (-not $All -and -not $Yes) {
        Write-Host ''
        Write-Host '  Offered components:'
        foreach ($c in $toOffer) { Write-Host "    - $($c.Name): $($c.Reason)" }
        $takeAll = Read-YesNo 'Install everything (recommended)?' $true
    }
    foreach ($c in $toOffer) {
        $choice[$c.Key] = if ($takeAll -or $Yes) { $true } else { Read-YesNo "Install $($c.Name)?" $true }
    }
}

Write-Step "1/$n  Display engine (Microsoft Edge WebView2)"
if (Test-WebView2) { Write-Ok 'WebView2: already installed, left as is.' }
else {
    Write-Info 'WebView2 is missing: installing it with winget (Windows may ask for permission)...'
    if (-not (Install-WithWinget 'Microsoft.EdgeWebView2Runtime') -or -not (Test-WebView2)) {
        try {
            $f = Join-Path $workshop 'webview2.exe'
            Write-Info 'Downloading the official installer...'
            Invoke-WebRequest 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -OutFile $f -UseBasicParsing -ErrorAction Stop
            Start-Process $f -ArgumentList '/silent', '/install' -Wait
        } catch { Write-Info "Failed: $($_.Exception.Message)" }
    }
    if (Test-WebView2) { Write-Ok 'WebView2: installed.' }
    else { Write-Warn 'WebView2 could not be installed: download it from https://developer.microsoft.com/microsoft-edge/webview2/ then run installer.cmd again.' }
}

Write-Step "2/$n  The app"
# The app is a FOLDER (Audio.exe + _internal\): it starts in ~5 s, against 10 to 18 s
# for a single-file exe, which unpacks itself at every launch.
$source = $null
$nextTo = Join-Path $root 'dist\Audio'
if (Test-Path (Join-Path $nextTo 'Audio.exe')) {
    $source = $nextTo; Write-Ok 'Built app found next to the installer (dist\Audio).'
} elseif ($GITHUB_REPO) {
    $url = "https://github.com/$GITHUB_REPO/releases/latest/download/Audio-windows.zip"
    Write-Info "Downloading the latest version ($url)..."
    try {
        $zip = Join-Path $workshop 'Audio-windows.zip'
        Invoke-WebRequest $url -OutFile $zip -UseBasicParsing -ErrorAction Stop
        Expand-Archive $zip -DestinationPath (Join-Path $workshop 'zip') -Force -ErrorAction Stop
        $source = Join-Path $workshop 'zip\Audio'; Write-Ok 'Latest version downloaded.'
    } catch { Write-Info "Download failed ($($_.Exception.Message)): building from the source code instead." }
}
if (-not $source) {
    Write-Info 'No ready-made version: building from the source code (2 to 3 minutes).'
    $py = Find-Python
    if (-not $py) {
        Write-Info 'Python 3.10+ is missing: installing Python 3.12 with winget...'
        Install-WithWinget 'Python.Python.3.12' | Out-Null
        $py = Find-Python
    }
    if (-not $py) {
        Write-Warn 'Python could not be installed: install it from https://www.python.org/downloads/ (tick "Add to PATH") then run installer.cmd again.'
    } else {
        Write-Ok "Python: $py"
        $venv = Join-Path $workshop 'venv'
        & $py -m venv $venv
        $vpy = Join-Path $venv 'Scripts\python.exe'
        Write-Info 'Build libraries...'
        & $vpy -m pip install --quiet --disable-pip-version-check -r (Join-Path $root 'requirements.txt') pyinstaller | Out-Host
        if ($LASTEXITCODE -eq 0) {
            Write-Info 'Building...'
            & $vpy -m PyInstaller --noconfirm --onedir --windowed --name Audio --log-level ERROR `
                --icon (Join-Path $root 'ui\icone.ico') --add-data ((Join-Path $root 'ui') + ';ui') `
                --distpath (Join-Path $workshop 'dist') --workpath (Join-Path $workshop 'build') --specpath (Join-Path $workshop 'build') `
                (Join-Path $root 'audio.py') | Out-Host
        }
        if (Test-Path (Join-Path $workshop 'dist\Audio\Audio.exe')) { $source = Join-Path $workshop 'dist\Audio'; Write-Ok 'App built.' }
        else { Write-Warn 'The build failed (see above).' }
    }
}
if ($source) {
    # safety guard: the mirror copy empties the target folder, so it only runs in an audio folder (or an empty one)
    $busy = (Test-Path $Folder) -and (Get-ChildItem $Folder -Force | Select-Object -First 1) -and -not (Test-Path $EXE)
    if ($busy) { Write-Warn "The folder $Folder contains other files: choose an empty folder with -Folder." }
    elseif ((Get-Fingerprint $source) -eq (Get-Fingerprint $Folder)) { Write-Ok 'App already up to date.' }
    else {
        New-Item -ItemType Directory -Force $Folder | Out-Null
        if (Test-AudioRunning) {
            if (Read-YesNo 'audio is open: close it to update it?' $true) {
                Get-Process Audio | Where-Object { $_.Path -eq $EXE } | Stop-Process -Force; Start-Sleep 1
            }
        }
        # mirror copy: files of an older version that no longer exist are removed
        robocopy $source $Folder /MIR /XF icone.ico /NJH /NJS /NFL /NDL /NP | Out-Null
        if ($LASTEXITCODE -lt 8 -and (Test-Path $EXE)) { Write-Ok "App installed: $Folder" }
        else { Write-Warn 'Copy failed: close audio then run installer.cmd again.' }
    }
    if (Test-Path $EXE) { Copy-Item (Join-Path $root 'ui\icone.ico') $ICON -Force }
}

Write-Step "3/$n  Interface language"
if ($savedLanguage -eq $lang) { Write-Ok "Interface language: $langLabel, already set." }
else {
    try { Save-Language $lang; Write-Ok "Interface language: $langLabel, saved in $SettingsFile" }
    catch { Write-Warn "The interface language could not be saved in $SettingsFile ($($_.Exception.Message)): choose it in the app." }
}

Write-Step "4/$n  ffmpeg (optional: to create MP4 videos)"
if (Test-Ffmpeg) { Write-Ok 'ffmpeg: already installed, left as is.' }
elseif ($choice['ffmpeg']) {
    Write-Info 'Installing ffmpeg with winget...'
    Install-WithWinget 'Gyan.FFmpeg' | Out-Null
    if (Test-Ffmpeg) { Write-Ok 'ffmpeg: installed.' }
    else { Write-Warn 'ffmpeg could not be installed: later, in a terminal, run "winget install ffmpeg". MP3 works without it.' }
} else { Write-Info 'ffmpeg skipped: MP3 works, the MP4 button will explain what to do.' }

Write-Step "5/$n  Offline voices (optional: voices that work without internet)"
if (Test-OfflineReady $offlineVoice) { Write-Ok "Offline voice for $offlineVoice already downloaded, left as is." }
elseif ($choice['offline']) {
    if (-not (Test-Path $EXE)) { Write-Warn 'Offline voices not downloaded: the app is not installed.' }
    elseif (-not (Test-Path (Join-Path $Folder '_internal\ui\piper_voices.json'))) {
        Write-Warn 'This version of the app has no offline voices: they will come with the next version.'
    } else {
        Write-Info "Downloading the offline engine and the voice for $offlineVoice (~85 MB, a few minutes)..."
        if (Invoke-PrepareOffline $offlineVoice) { Write-Ok "Offline voice ready: $OFFLINE_DIR" }
        else { Write-Warn 'The offline voice could not be downloaded: the app will download it on its own after a creation with internet.' }
    }
} else { Write-Info 'Offline voices skipped: after each creation with internet, the app downloads the voice of that language on its own.' }

Write-Step "6/$n  Shortcuts"
if (Test-Path $EXE) {
    New-Shortcut (Join-Path $Menu $LINK_NAME); Write-Ok 'Start menu: audio.'
    $onDesktop = Join-Path $Desktop $LINK_NAME
    if (Test-Path $onDesktop) { New-Shortcut $onDesktop; Write-Ok "Desktop: $onDesktop (already there, refreshed)" }
    elseif ($choice['desktop']) { New-Shortcut $onDesktop; Write-Ok "Desktop: $onDesktop" }
    else { Write-Info 'No Desktop shortcut (not chosen).' }
    & ie4uinit.exe -show 2>$null          # Windows refreshes its icons
} else { Write-Warn 'No shortcut: the app is not installed.' }

Write-Step "7/$n  Test launch"
if (Test-Path $EXE) {
    $p = Start-Process $EXE -PassThru
    $window = $false
    for ($i = 0; $i -lt 90 -and -not $window; $i++) {      # 45 s: on the first launch, the antivirus scans the files
        Start-Sleep -Milliseconds 500
        $window = [bool] (Get-Process Audio -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq 'audio' })
    }
    Get-Process Audio -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $EXE } | Stop-Process -Force
    if ($window) { Write-Ok 'audio opens correctly.' } else { Write-Warn 'audio did not open within 45 seconds: start it from the shortcut to see the message.' }
}
Remove-Item $workshop -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ''
if ($summary.Count -eq 0) { Write-Host '  All set.' -ForegroundColor Green }
else {
    Write-Host '  Done, with these points to check:' -ForegroundColor Yellow
    $summary | ForEach-Object { Write-Host "   - $_" -ForegroundColor Yellow }
}
Write-Host "  Interface language: $langLabel"
Write-Host '  Uninstall later: installer.cmd -Uninstall'
if ((Test-Path $EXE) -and -not $Yes -and (Read-YesNo 'Start audio now?' $true)) { Start-Process $EXE }
Write-Host ''
