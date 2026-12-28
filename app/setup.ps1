param(
    [ValidateSet('install','uninstall')]
    [string]$Mode = 'install'
)

$ErrorActionPreference = 'Stop'

try {
    $target = Join-Path $env:LOCALAPPDATA 'Programs\NameRnd'
    $settings = Join-Path $env:APPDATA 'NameRnd'
    $desktopLink = Join-Path ([Environment]::GetFolderPath('Desktop')) 'NameRnd.lnk'
    $menuLink = Join-Path ([Environment]::GetFolderPath('Programs')) 'NameRnd.lnk'

    if ($Mode -eq 'install') {
        if ([Environment]::OSVersion.Version.Major -lt 10) {
            Write-Host 'NameRnd braucht Windows 10 oder neuer.' -ForegroundColor Red
            exit 1
        }

        $source = $PSScriptRoot
        foreach ($name in 'NameRnd.ps1', 'core.ps1', 'ui.xaml') {
            if (-not (Test-Path -LiteralPath (Join-Path $source $name))) {
                throw "Datei fehlt: $name. Bitte das ZIP komplett neu entpacken."
            }
        }

        if (-not (Test-Path -LiteralPath $target)) {
            New-Item -ItemType Directory -Path $target -Force | Out-Null
        }
        $files = @(Get-ChildItem -LiteralPath $source -File |
            Where-Object { $_.Extension -eq '.ps1' -or $_.Extension -eq '.xaml' })
        $sourceFull = (Get-Item -LiteralPath $source).FullName.TrimEnd('\')
        $targetFull = (Get-Item -LiteralPath $target).FullName.TrimEnd('\')
        foreach ($file in $files) {
            $copy = Join-Path $target $file.Name
            if ($sourceFull -ne $targetFull) {
                Copy-Item -LiteralPath $file.FullName -Destination $copy -Force
            }
            try { Unblock-File -LiteralPath $copy } catch { }
        }
        # uninstall.bat mit in den Programmordner legen, damit man NameRnd auch ohne das ZIP entfernen kann
        $uninstallBat = Join-Path (Split-Path -Parent $source) 'uninstall.bat'
        if (($sourceFull -ne $targetFull) -and (Test-Path -LiteralPath $uninstallBat)) {
            Copy-Item -LiteralPath $uninstallBat -Destination (Join-Path $target 'uninstall.bat') -Force
        }

        $shell = New-Object -ComObject WScript.Shell
        foreach ($path in $desktopLink, $menuLink) {
            $link = $shell.CreateShortcut($path)
            # Start ueber conhost.exe: nur dort laesst sich das Konsolenfenster wirklich verstecken
            # (mit Windows Terminal als Standard bliebe sonst ein Fenster in der Taskleiste).
            $link.TargetPath = "$env:SystemRoot\System32\conhost.exe"
            $link.Arguments = "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$target\NameRnd.ps1`""
            # Nicht den Programmordner nehmen: sonst liesse er sich bei laufender App nicht loeschen.
            $link.WorkingDirectory = $env:USERPROFILE
            $link.WindowStyle = 7
            $link.IconLocation = "$env:SystemRoot\System32\shell32.dll,22"
            $link.Description = 'NameRnd - Namen filtern per Texterkennung'
            $link.Save()
        }

        # OCR-Pruefung, nie ein Abbruchgrund
        $ocrFound = $false
        try {
            [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime] | Out-Null
            foreach ($language in [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages) {
                Write-Host "Texterkennung verfuegbar: $($language.LanguageTag)"
                $ocrFound = $true
            }
        } catch { }
        if (-not $ocrFound) {
            Write-Host ''
            Write-Host 'WARNUNG: Keine Sprache mit Texterkennung gefunden.' -ForegroundColor Yellow
            Write-Host 'Bitte in Windows-Einstellungen > Zeit und Sprache > Sprache und Region' -ForegroundColor Yellow
            Write-Host 'eine Sprache mit Texterkennung hinzufuegen.' -ForegroundColor Yellow
        }

        Write-Host ''
        Write-Host 'NameRnd wurde installiert.' -ForegroundColor Green
        Write-Host "Ort: $target"
        Write-Host 'Auf dem Desktop liegt jetzt die Verknuepfung "NameRnd".'
        Write-Host ''
        $answer = Read-Host 'Jetzt starten? (J/N)'
        if ($answer -eq 'J') {
            Start-Process -FilePath $desktopLink
        }
    } else {
        foreach ($path in $desktopLink, $menuLink) {
            if (Test-Path -LiteralPath $path) {
                Remove-Item -LiteralPath $path -Force
                Write-Host "Verknuepfung entfernt: $path"
            }
        }
        if (Test-Path -LiteralPath $target) {
            # Arbeitsverzeichnis verlassen, sonst laesst sich der Ordner nicht loeschen
            Set-Location -LiteralPath $env:TEMP
            [Environment]::CurrentDirectory = $env:TEMP
            Remove-Item -LiteralPath $target -Recurse -Force
            Write-Host "Programmordner entfernt: $target"
        }
        $answer = Read-Host 'Einstellungen auch loeschen? (J/N)'
        if ($answer -eq 'J' -and (Test-Path -LiteralPath $settings)) {
            Remove-Item -LiteralPath $settings -Recurse -Force
            Write-Host "Einstellungen entfernt: $settings"
        }
        Write-Host 'NameRnd wurde deinstalliert.' -ForegroundColor Green
    }
    exit 0
} catch {
    Write-Host "Fehler: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
