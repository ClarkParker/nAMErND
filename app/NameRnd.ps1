# NameRnd - liest einen Namen per Windows-Texterkennung vom Bildschirm und klickt so lange
# auf den Repeat-Knopf, bis der Name zum Filter passt.
#
# Laeuft mit Windows PowerShell 5.1 (in Windows 10/11 enthalten), ohne Zusatzinstallation.
# Diese Datei enthaelt bewusst nur ASCII-Zeichen; alle Texte der Oberflaeche stehen in ui.xaml.
# Fehlersuche: Umgebungsvariable NAMERND_DEBUG=1 setzen, dann bleibt das Konsolenfenster sichtbar.

$ErrorActionPreference = 'Stop'

$ScriptPath   = $MyInvocation.MyCommand.Path
$AppDir       = Split-Path -Parent $ScriptPath
$DataDir      = Join-Path $env:APPDATA 'NameRnd'
$SettingsPath = Join-Path $DataDir 'settings.json'
$LogPath      = Join-Path $DataDir 'error.log'

# WPF und die Windows-Texterkennung brauchen Windows PowerShell 5.1 im STA-Modus.
$isCore = ($PSVersionTable.PSEdition -eq 'Core')
$isSta  = ([System.Threading.Thread]::CurrentThread.GetApartmentState() -eq [System.Threading.ApartmentState]::STA)
if (($isCore -or -not $isSta) -and -not $env:NAMERND_RELAUNCHED) {
    $env:NAMERND_RELAUNCHED = '1'
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $ScriptPath + '"'))
    return
}

# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

function Write-ErrorLog {
    param($Err)
    try {
        if (-not (Test-Path $DataDir)) { New-Item -ItemType Directory -Force -Path $DataDir | Out-Null }
        $text = ($Err | Out-String)
        if ($Err -and $Err.Exception) { $text = $text + "`r`n" + $Err.Exception.ToString() }
        Add-Content -Path $LogPath -Value ('[{0}] {1}' -f (Get-Date -Format 's'), $text) -Encoding UTF8
    } catch { }
}

function T {
    # Text aus ui.xaml holen
    param([string]$Key)
    return [string]$win.FindResource($Key)
}

function TF {
    # Text mit Platzhaltern {0}, {1}
    param([string]$Key, $A, $B)
    return [string]::Format((T $Key), $A, $B)
}

function New-Brush {
    param([string]$Hex)
    $color = [System.Windows.Media.Color][System.Windows.Media.ColorConverter]::ConvertFromString($Hex)
    $b = [System.Windows.Media.SolidColorBrush]::new($color)
    $b.Freeze()
    return $b
}

function Get-NowMs { return $clock.Elapsed.TotalMilliseconds }

# ---------------------------------------------------------------------------
# Designs: Dark Glass, Frost Glass (beide mit Weichzeichner dahinter), Clear (klar durchsichtig)
# ---------------------------------------------------------------------------

$Themes = @{
    dark  = @{
        Blur = 3
        WinBg = '#C714161C'; CardBg = '#14FFFFFF'; CardBorder = '#1FFFFFFF'
        Fg = '#FFF2F4F8'; FgDim = '#B8F2F4F8'
        InputBg = '#40000000'; InputBorder = '#33FFFFFF'
        BtnBg = '#1FFFFFFF'; BtnHover = '#38FFFFFF'
        Accent = '#FF4CC2FF'; AccentFg = '#FF06202E'; Hit = '#FF7CF0AE'
    }
    frost = @{
        Blur = 3
        WinBg = '#BFF3F5F9'; CardBg = '#73FFFFFF'; CardBorder = '#24000000'
        Fg = '#FF15181E'; FgDim = '#CC15181E'
        InputBg = '#CCFFFFFF'; InputBorder = '#40000000'
        BtnBg = '#A6FFFFFF'; BtnHover = '#F2FFFFFF'
        Accent = '#FF005FB8'; AccentFg = '#FFFFFFFF'; Hit = '#FF0B6B35'
    }
    clear = @{
        Blur = 0
        WinBg = '#59101218'; CardBg = '#73101218'; CardBorder = '#40FFFFFF'
        Fg = '#FFFFFFFF'; FgDim = '#D9FFFFFF'
        InputBg = '#99000000'; InputBorder = '#59FFFFFF'
        BtnBg = '#33FFFFFF'; BtnHover = '#59FFFFFF'
        Accent = '#FF4CC2FF'; AccentFg = '#FF06202E'; Hit = '#FF7CF0AE'
    }
}

function Set-Theme {
    param([string]$Name)
    if (-not $Themes.ContainsKey($Name)) { $Name = 'dark' }
    $t = $Themes[$Name]
    foreach ($key in @($t.Keys)) {
        if ($key -eq 'Blur') { continue }
        # Der Cast ist noetig: ohne ihn landet eine PowerShell-Huelle (PSObject) in den Ressourcen,
        # die WPF nicht als Pinsel akzeptiert.
        $win.Resources[[string]$key] = [System.Windows.Media.SolidColorBrush](New-Brush $t[$key])
    }
    $script:Cfg.Theme = $Name
    # Durchsichtige Fenster kann Windows nicht selbst abrunden: mit Weichzeichner eckig, ohne rund.
    $radius = 0
    if ([int]$t.Blur -eq 0) { $radius = 8 }
    $ui.Root.CornerRadius = [System.Windows.CornerRadius]::new($radius)
    if ($script:Hwnd -ne [IntPtr]::Zero) {
        try { [NrNative]::SetAccent($script:Hwnd, [int]$t.Blur) } catch { Write-ErrorLog $_ }
    }
}

# ---------------------------------------------------------------------------
# Texterkennung (in Windows eingebaut: Windows.Media.Ocr)
# ---------------------------------------------------------------------------

function Initialize-Ocr {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $null = [Windows.Foundation.IAsyncOperation`1, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Storage.Streams.RandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
    $null = [Windows.Storage.FileAccessMode, Windows.Storage, ContentType = WindowsRuntime]

    $script:AsTaskMethod = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1

    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    if (-not $engine) {
        foreach ($lang in [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages) {
            $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
            if ($engine) { break }
        }
    }
    $script:Ocr = $engine
    try { $script:OcrMaxDim = [int][Windows.Media.Ocr.OcrEngine]::MaxImageDimension } catch { $script:OcrMaxDim = 2600 }
    if ($script:OcrMaxDim -lt 200) { $script:OcrMaxDim = 2600 }
}

function Wait-WinRt {
    # Wartet auf das Ergebnis einer asynchronen Windows-Runtime-Operation.
    param($Operation, [Type]$ResultType)
    $task = $script:AsTaskMethod.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    if (-not $task.Wait(8000)) { throw 'Zeitueberschreitung bei der Texterkennung.' }
    return $task.Result
}

function Invoke-Ocr {
    param([System.Drawing.Bitmap]$Bitmap)
    $soft = $null

    if ($script:OcrMode -eq 'stream') {
        # Schneller Weg: Bild direkt aus dem Arbeitsspeicher uebergeben.
        $ms = New-Object System.IO.MemoryStream
        try {
            $Bitmap.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
            $ms.Position = 0
            $ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($ms)
            $dec = Wait-WinRt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($ras)) ([Windows.Graphics.Imaging.BitmapDecoder])
            $soft = Wait-WinRt ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        } catch {
            # Klappt das auf diesem Rechner nicht, ab jetzt den Weg ueber eine Temp-Datei nehmen.
            Write-ErrorLog $_
            $script:OcrMode = 'file'
            $soft = $null
        } finally {
            $ms.Dispose()
        }
    }

    if (-not $soft) {
        $tmp = Join-Path $env:TEMP 'namernd-ocr.png'
        $Bitmap.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
        $file = Wait-WinRt ([Windows.Storage.StorageFile]::GetFileFromPathAsync($tmp)) ([Windows.Storage.StorageFile])
        $stream = Wait-WinRt ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
        try {
            $dec = Wait-WinRt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
            $soft = Wait-WinRt ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        } finally {
            try { $stream.Dispose() } catch { }
        }
    }

    try {
        $result = Wait-WinRt ($script:Ocr.RecognizeAsync($soft)) ([Windows.Media.Ocr.OcrResult])
        $lines = New-Object System.Collections.Generic.List[string]
        foreach ($line in $result.Lines) { $lines.Add([string]$line.Text) }
        return ($lines.ToArray() -join ' ')
    } finally {
        try { $soft.Dispose() } catch { }
    }
}

function Read-ScreenText {
    # Fotografiert den gewaehlten Bereich, vergroessert ihn bei Bedarf und liest den Text.
    $r = $script:Cfg.Region
    if (-not $r -or -not $script:Ocr) { return '' }
    $shot = $null
    $big = $null
    try {
        $shot = New-Object System.Drawing.Bitmap ([int]$r.W), ([int]$r.H)
        $g = [System.Drawing.Graphics]::FromImage($shot)
        try { $g.CopyFromScreen([int]$r.X, [int]$r.Y, 0, 0, $shot.Size) } finally { $g.Dispose() }

        $scale = Get-OcrScale ([int]$r.W) ([int]$r.H)
        $pad = 16
        $sw = [int][Math]::Round($r.W * $scale)
        $sh = [int][Math]::Round($r.H * $scale)
        # Die Texterkennung nimmt nur Bilder bis zu einer bestimmten Kantenlaenge an.
        $limit = $script:OcrMaxDim - 2 * $pad
        if ($sw -gt $limit -or $sh -gt $limit) {
            $shrink = [Math]::Min($limit / $sw, $limit / $sh)
            $sw = [Math]::Max(1, [int][Math]::Floor($sw * $shrink))
            $sh = [Math]::Max(1, [int][Math]::Floor($sh * $shrink))
        }
        $big = New-Object System.Drawing.Bitmap ([int]($sw + 2 * $pad)), ([int]($sh + 2 * $pad))
        $g2 = [System.Drawing.Graphics]::FromImage($big)
        try {
            $g2.Clear($shot.GetPixel(0, 0))
            $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g2.DrawImage($shot, [int]$pad, [int]$pad, [int]$sw, [int]$sh)
        } finally { $g2.Dispose() }

        $text = Invoke-Ocr $big
    } finally {
        if ($shot) { $shot.Dispose() }
        if ($big) { $big.Dispose() }
    }

    $script:ReadCount++
    if (($script:ReadCount % 50) -eq 0) { [System.GC]::Collect() }
    return $text
}

# ---------------------------------------------------------------------------
# Bereich bzw. Knopf mit der Maus auswaehlen (halbtransparente Ebene ueber allen Bildschirmen)
# ---------------------------------------------------------------------------

function Show-Picker {
    # $Mode = 'region' -> liefert @{X;Y;W;H}, $Mode = 'point' -> liefert @{X;Y} (Bildschirm-Pixel), Abbruch -> $null
    param([string]$Mode)

    $pick = @{ Value = $null; Drag = $false; Start = $null; X = 0.0; Y = 0.0; W = 0.0; H = 0.0 }
    $vsLeft = [System.Windows.SystemParameters]::VirtualScreenLeft
    $vsTop  = [System.Windows.SystemParameters]::VirtualScreenTop
    $vsW    = [System.Windows.SystemParameters]::VirtualScreenWidth
    $vsH    = [System.Windows.SystemParameters]::VirtualScreenHeight

    $ov = New-Object System.Windows.Window
    $ov.WindowStyle = [System.Windows.WindowStyle]::None
    $ov.AllowsTransparency = $true
    $ov.Background = [System.Windows.Media.Brushes]::Transparent
    $ov.ResizeMode = [System.Windows.ResizeMode]::NoResize
    $ov.ShowInTaskbar = $false
    $ov.Topmost = $true
    $ov.WindowStartupLocation = [System.Windows.WindowStartupLocation]::Manual
    $ov.Left = $vsLeft; $ov.Top = $vsTop; $ov.Width = $vsW; $ov.Height = $vsH
    $ov.Cursor = [System.Windows.Input.Cursors]::Cross

    $canvas = New-Object System.Windows.Controls.Canvas
    $canvas.Background = New-Brush '#01000000'
    $ov.Content = $canvas

    # Abdunklung mit "Loch" fuer den gewaehlten Rahmen
    $full = New-Object System.Windows.Media.RectangleGeometry (New-Object System.Windows.Rect 0, 0, $vsW, $vsH)
    $hole = New-Object System.Windows.Media.RectangleGeometry (New-Object System.Windows.Rect 0, 0, 0, 0)
    $geo = New-Object System.Windows.Media.CombinedGeometry ([System.Windows.Media.GeometryCombineMode]::Exclude), $full, $hole
    $dim = New-Object System.Windows.Shapes.Path
    $dim.Data = $geo
    if ($Mode -eq 'region') { $dim.Fill = New-Brush '#73000000' } else { $dim.Fill = New-Brush '#40000000' }
    [void]$canvas.Children.Add($dim)

    $frame = New-Object System.Windows.Shapes.Rectangle
    $frame.Stroke = New-Brush '#FF4CC2FF'
    $frame.StrokeThickness = 2
    $frame.Visibility = [System.Windows.Visibility]::Collapsed
    [void]$canvas.Children.Add($frame)

    # Hinweis oben in der Mitte des Hauptbildschirms
    $hintText = New-Object System.Windows.Controls.TextBlock
    if ($Mode -eq 'region') { $hintText.Text = (T 'T_PickRegion') } else { $hintText.Text = (T 'T_PickPoint') }
    $hintText.Foreground = [System.Windows.Media.Brushes]::White
    $hintText.FontSize = 15
    $hintText.TextAlignment = [System.Windows.TextAlignment]::Center
    $hint = New-Object System.Windows.Controls.Border
    $hint.Background = New-Brush '#E614161C'
    $hint.CornerRadius = New-Object System.Windows.CornerRadius 8
    $hint.Padding = New-Object System.Windows.Thickness 18, 10, 18, 10
    $hint.Width = 460
    $hint.IsHitTestVisible = $false
    $hint.Child = $hintText
    [System.Windows.Controls.Canvas]::SetLeft($hint, (0 - $vsLeft) + ([System.Windows.SystemParameters]::PrimaryScreenWidth - 460) / 2)
    [System.Windows.Controls.Canvas]::SetTop($hint, (0 - $vsTop) + 36)
    [void]$canvas.Children.Add($hint)

    $ov.Add_KeyDown({
        param($src, $e)
        if ($e.Key -eq [System.Windows.Input.Key]::Escape) { $ov.Close() }
    })
    $ov.Add_MouseRightButtonDown({ $ov.Close() })
    $ov.Add_Loaded({ [void]$ov.Activate(); [void]$ov.Focus() })

    if ($Mode -eq 'point') {
        $ov.Add_MouseLeftButtonDown({
            param($src, $e)
            $p = $canvas.PointToScreen($e.GetPosition($canvas))
            $pick.Value = @{ X = [int][Math]::Round($p.X); Y = [int][Math]::Round($p.Y) }
            $ov.Close()
        })
    } else {
        $ov.Add_MouseLeftButtonDown({
            param($src, $e)
            $pick.Start = $e.GetPosition($canvas)
            $pick.Drag = $true
            $pick.W = 0.0; $pick.H = 0.0
            [void]$canvas.CaptureMouse()
            $frame.Visibility = [System.Windows.Visibility]::Visible
        })
        $ov.Add_MouseMove({
            param($src, $e)
            if (-not $pick.Drag) { return }
            $p = $e.GetPosition($canvas)
            $pick.X = [Math]::Min($p.X, $pick.Start.X)
            $pick.Y = [Math]::Min($p.Y, $pick.Start.Y)
            $pick.W = [Math]::Abs($p.X - $pick.Start.X)
            $pick.H = [Math]::Abs($p.Y - $pick.Start.Y)
            $hole.Rect = New-Object System.Windows.Rect $pick.X, $pick.Y, $pick.W, $pick.H
            [System.Windows.Controls.Canvas]::SetLeft($frame, $pick.X)
            [System.Windows.Controls.Canvas]::SetTop($frame, $pick.Y)
            $frame.Width = $pick.W
            $frame.Height = $pick.H
        })
        $ov.Add_MouseLeftButtonUp({
            param($src, $e)
            if (-not $pick.Drag) { return }
            $pick.Drag = $false
            $canvas.ReleaseMouseCapture()
            if ($pick.W -ge 6 -and $pick.H -ge 6) {
                $p1 = $canvas.PointToScreen((New-Object System.Windows.Point $pick.X, $pick.Y))
                $p2 = $canvas.PointToScreen((New-Object System.Windows.Point ($pick.X + $pick.W), ($pick.Y + $pick.H)))
                $pick.Value = @{
                    X = [int][Math]::Round($p1.X)
                    Y = [int][Math]::Round($p1.Y)
                    W = [int][Math]::Round($p2.X - $p1.X)
                    H = [int][Math]::Round($p2.Y - $p1.Y)
                }
                $ov.Close()
            } else {
                # zu klein: noch einmal ziehen lassen
                $frame.Visibility = [System.Windows.Visibility]::Collapsed
                $hole.Rect = New-Object System.Windows.Rect 0, 0, 0, 0
            }
        })
    }

    # Das eigene Fenster aus dem Weg nehmen, solange ausgewaehlt wird.
    $script:Picking = $true
    $win.WindowState = [System.Windows.WindowState]::Minimized
    try {
        [void]$ov.ShowDialog()
    } finally {
        $script:Picking = $false
        $win.WindowState = [System.Windows.WindowState]::Normal
        [void]$win.Activate()
    }
    return $pick.Value
}

# ---------------------------------------------------------------------------
# Oberflaeche
# ---------------------------------------------------------------------------

function Set-Status {
    param([string]$Text)
    $ui.LblStatus.Text = $Text
}

function Set-NameDisplay {
    param([string]$Text, [bool]$IsHit)
    if ([string]::IsNullOrEmpty($Text)) { $Text = '-' }
    $ui.LblName.Text = $Text
    $key = 'Fg'
    if ($IsHit) { $key = 'Hit' }
    $ui.LblName.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $key)
}

function Update-SetupLabels {
    if ($Cfg.Region) { $ui.LblRegion.Text = (TF 'T_RegionSet' $Cfg.Region.W $Cfg.Region.H) }
    else { $ui.LblRegion.Text = (T 'T_NotSet') }
    if ($Cfg.Click) { $ui.LblPoint.Text = (TF 'T_PointSet' $Cfg.Click.X $Cfg.Click.Y) }
    else { $ui.LblPoint.Text = (T 'T_NotSet') }
}

function Set-RunningUi {
    param([bool]$On)
    $ui.Inputs.IsEnabled = (-not $On)
    if ($On) {
        $ui.Inputs.Opacity = 0.55
        $ui.BtnStart.Content = (T 'T_Stop')
    } else {
        $ui.Inputs.Opacity = 1.0
        $ui.BtnStart.Content = (T 'T_Start')
    }
}

function Test-WindowCovers {
    # Liegt dieses Fenster ueber dem Lesebereich oder dem Repeat-Knopf?
    if ($win.WindowState -eq [System.Windows.WindowState]::Minimized) { return $false }
    $p1 = $win.PointToScreen((New-Object System.Windows.Point 0, 0))
    $p2 = $win.PointToScreen((New-Object System.Windows.Point $win.ActualWidth, $win.ActualHeight))
    $rect = @{ Left = $p1.X; Top = $p1.Y; Right = $p2.X; Bottom = $p2.Y }
    return (Test-RectCovers $rect $Cfg.Region $Cfg.Click)
}

function Invoke-TestRead {
    if (-not $script:Ocr) { Set-Status (T 'T_NoOcr'); return }
    if (-not $Cfg.Region) { Set-Status (T 'T_NeedRegion'); return }
    if (Test-WindowCovers) { Set-Status (T 'T_Covered'); return }
    $text = Format-NameText (Read-ScreenText)
    if ($text) { $ui.LblPreview.Text = $text } else { $ui.LblPreview.Text = (T 'T_NoText') }
    Set-Status (T 'T_Ready')
}

function Sync-RunConfig {
    # Eingaben aus der Oberflaeche in die Ablauf-Einstellungen uebernehmen
    $RunCfg.StartTerms    = Split-Terms $ui.TxtStarts.Text
    $RunCfg.ContainTerms  = Split-Terms $ui.TxtContains.Text
    $RunCfg.CaseSensitive = [bool]$ui.ChkCase.IsChecked
    $RunCfg.DelayMs       = ConvertTo-IntInRange $ui.TxtDelay.Text 150 0 10000
    $RunCfg.MaxAttempts   = ConvertTo-IntInRange $ui.TxtMax.Text 500 0 1000000
    $ui.TxtDelay.Text = [string]$RunCfg.DelayMs
    $ui.TxtMax.Text   = [string]$RunCfg.MaxAttempts
    if ($Cfg.Click) { $RunCfg.ClickX = $Cfg.Click.X; $RunCfg.ClickY = $Cfg.Click.Y }
}

function Save-Settings {
    try {
        if (-not (Test-Path $DataDir)) { New-Item -ItemType Directory -Force -Path $DataDir | Out-Null }
        $data = [ordered]@{
            Region        = $Cfg.Region
            Click         = $Cfg.Click
            Starts        = [string]$ui.TxtStarts.Text
            Contains      = [string]$ui.TxtContains.Text
            CaseSensitive = [bool]$ui.ChkCase.IsChecked
            DelayMs       = (ConvertTo-IntInRange $ui.TxtDelay.Text 150 0 10000)
            MaxAttempts   = (ConvertTo-IntInRange $ui.TxtMax.Text 500 0 1000000)
            Theme         = [string]$Cfg.Theme
            Left          = [double]$win.Left
            Top           = [double]$win.Top
        }
        ($data | ConvertTo-Json -Depth 4) | Set-Content -Path $SettingsPath -Encoding UTF8
    } catch { Write-ErrorLog $_ }
}

function Restore-Settings {
    $saved = $null
    if (Test-Path $SettingsPath) {
        try { $saved = (Get-Content -Path $SettingsPath -Raw -Encoding UTF8) | ConvertFrom-Json } catch { $saved = $null }
    }

    # Standard-Position: oben rechts auf dem Hauptbildschirm
    $work = [System.Windows.SystemParameters]::WorkArea
    $win.Left = $work.Right - $win.Width - 24
    $win.Top = $work.Top + 16
    # Auf kleinen Bildschirmen wird der Einstellungsteil scrollbar statt unten abgeschnitten.
    $ui.Scroll.MaxHeight = [Math]::Max(150, $work.Height - 290)

    if ($saved) {
        $Cfg.Region = ConvertTo-Region $saved.Region
        $Cfg.Click = ConvertTo-ClickPoint $saved.Click
        if ($saved.Starts) { $ui.TxtStarts.Text = [string]$saved.Starts }
        if ($saved.Contains) { $ui.TxtContains.Text = [string]$saved.Contains }
        $ui.ChkCase.IsChecked = ($saved.CaseSensitive -eq $true)
        $ui.TxtDelay.Text = [string](ConvertTo-IntInRange ([string]$saved.DelayMs) 150 0 10000)
        $ui.TxtMax.Text = [string](ConvertTo-IntInRange ([string]$saved.MaxAttempts) 500 0 1000000)
        if ($saved.Theme -and $Themes.ContainsKey([string]$saved.Theme)) { $Cfg.Theme = [string]$saved.Theme }

        # Gespeicherte Position nur uebernehmen, wenn sie noch auf einem Bildschirm liegt.
        $vsLeft = [System.Windows.SystemParameters]::VirtualScreenLeft
        $vsTop  = [System.Windows.SystemParameters]::VirtualScreenTop
        $vsW    = [System.Windows.SystemParameters]::VirtualScreenWidth
        $vsH    = [System.Windows.SystemParameters]::VirtualScreenHeight
        if ($null -ne $saved.Left -and $null -ne $saved.Top) {
            $l = [double]$saved.Left
            $t = [double]$saved.Top
            if ($l -ge ($vsLeft - 200) -and $l -le ($vsLeft + $vsW - 80) -and $t -ge $vsTop -and $t -le ($vsTop + $vsH - 80)) {
                $win.Left = $l
                $win.Top = $t
            }
        }
    }
}

# ---------------------------------------------------------------------------
# Start / Stopp
# ---------------------------------------------------------------------------

function Start-Run {
    if ($Loop.Running) { return }
    if (-not $script:Ocr) { Set-Status (T 'T_NoOcr'); return }
    if (-not $Cfg.Region) { Set-Status (T 'T_NeedRegion'); return }
    if (-not $Cfg.Click) { Set-Status (T 'T_NeedPoint'); return }
    Sync-RunConfig
    if ($RunCfg.StartTerms.Count -eq 0 -and $RunCfg.ContainTerms.Count -eq 0) { Set-Status (T 'T_NeedFilter'); return }
    if (Test-WindowCovers) { Set-Status (T 'T_Covered'); return }
    Save-Settings

    Start-Loop $Loop (Get-NowMs)
    Set-RunningUi $true
    Set-NameDisplay $ui.LblName.Text $false
    $ui.LblCount.Text = (TF 'T_Count' 0)
    Set-Status (T 'T_Running')
}

function Complete-Run {
    # Der Lauf ist zu Ende (Treffer, Limit, Stopp ...): Oberflaeche aktualisieren.
    Set-RunningUi $false
    $ui.LblCount.Text = (TF 'T_Count' $Loop.Attempts)
    switch ($Loop.Result) {
        'hit' {
            Set-NameDisplay $Loop.HitName $true
            $ui.LblPreview.Text = $Loop.HitName
            Set-Status (TF 'T_Hit' $Loop.Attempts)
            try { [System.Media.SystemSounds]::Asterisk.Play() } catch { }
            if ($win.WindowState -eq [System.Windows.WindowState]::Minimized) {
                $win.WindowState = [System.Windows.WindowState]::Normal
            }
        }
        'max'    { Set-Status (TF 'T_Max' $Loop.Attempts) }
        'notext' { Set-Status (T 'T_NoTextStop') }
        'mouse'  { $script:MouseStopAt = Get-NowMs; Set-Status (T 'T_MouseStop') }
        default  { Set-Status (T 'T_Stopped') }
    }
}

function Stop-Run {
    if (-not $Loop.Running) { return }
    Stop-Loop $Loop 'user'
    Complete-Run
}

function Invoke-Tick {
    # Wird etwa alle 60 ms aufgerufen: Taste F8 pruefen und einen Schritt des Ablaufs ausfuehren.
    if ($script:InTick) { return }
    $script:InTick = $true
    try {
        $down = (([int][NrNative]::GetAsyncKeyState(0x77)) -band 0x8001) -ne 0
        if ($down -and -not $script:F8Down -and -not $script:Picking) {
            if ($Loop.Running) { Stop-Run } else { Start-Run }
        }
        $script:F8Down = $down

        if ($Loop.Running) {
            Step-Loop $Loop $RunCfg (Get-NowMs) $ReadFn $ClickFn $CursorFn
            if ($Loop.Current) {
                $ui.LblPreview.Text = $Loop.Current
                if ($Loop.Running) { Set-NameDisplay $Loop.Current $false }
            }
            $ui.LblCount.Text = (TF 'T_Count' $Loop.Attempts)
            if (-not $Loop.Running) { Complete-Run }
        }
    } catch {
        Write-ErrorLog $_
        if ($Loop.Running) { Stop-Loop $Loop 'error' }
        Set-RunningUi $false
        Set-Status (TF 'T_Error' $_.Exception.Message)
    } finally {
        $script:InTick = $false
    }
}

function Invoke-Safe {
    # Fehler in Knopf-Aktionen abfangen, damit das Fenster nicht abstuerzt.
    param([scriptblock]$Action)
    try { & $Action }
    catch {
        Write-ErrorLog $_
        try { Set-Status (TF 'T_Error' $_.Exception.Message) } catch { }
    }
}

# ---------------------------------------------------------------------------
# Programmstart
# ---------------------------------------------------------------------------

$nativeSource = @'
using System;
using System.Runtime.InteropServices;

public static class NrNative
{
    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X; public int Y; }

    [StructLayout(LayoutKind.Sequential)]
    public struct ACCENTPOLICY { public int AccentState; public int AccentFlags; public int GradientColor; public int AnimationId; }

    [StructLayout(LayoutKind.Sequential)]
    public struct WINCOMPATTRDATA { public int Attribute; public IntPtr Data; public int SizeOfData; }

    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int cmd);
    [DllImport("user32.dll")] public static extern int SetWindowCompositionAttribute(IntPtr hwnd, ref WINCOMPATTRDATA data);
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();

    // Linksklick an einer Bildschirmposition
    public static void Click(int x, int y)
    {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(15);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(20);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
    }

    public static int[] Cursor()
    {
        POINT p;
        GetCursorPos(out p);
        return new int[] { p.X, p.Y };
    }

    // state 3 = Weichzeichner hinter dem Fenster, 0 = aus
    public static void SetAccent(IntPtr hwnd, int state)
    {
        ACCENTPOLICY policy = new ACCENTPOLICY();
        policy.AccentState = state;
        int size = Marshal.SizeOf(policy);
        IntPtr ptr = Marshal.AllocHGlobal(size);
        try
        {
            Marshal.StructureToPtr(policy, ptr, false);
            WINCOMPATTRDATA data = new WINCOMPATTRDATA();
            data.Attribute = 19;
            data.Data = ptr;
            data.SizeOfData = size;
            SetWindowCompositionAttribute(hwnd, ref data);
        }
        finally { Marshal.FreeHGlobal(ptr); }
    }

    public static void HideConsole()
    {
        IntPtr h = GetConsoleWindow();
        if (h != IntPtr.Zero) { ShowWindow(h, 0); }
    }
}
'@

$win = $null
try {
    . (Join-Path $AppDir 'core.ps1')

    Add-Type -TypeDefinition $nativeSource
    [void][NrNative]::SetProcessDPIAware()
    if (-not $env:NAMERND_DEBUG) { [NrNative]::HideConsole() }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Drawing

    $Cfg    = @{ Region = $null; Click = $null; Theme = 'dark' }
    $RunCfg = @{
        StartTerms = @(); ContainTerms = @(); CaseSensitive = $false
        DelayMs = 150; MaxAttempts = 500; ClickX = 0; ClickY = 0
        ChangeTimeoutMs = 1500; EmptyTimeoutMs = 4000
    }
    $Loop   = New-LoopState
    $clock  = [System.Diagnostics.Stopwatch]::StartNew()
    $script:Hwnd = [IntPtr]::Zero
    $script:Ocr = $null
    $script:OcrMode = 'stream'
    $script:ReadCount = 0
    $script:F8Down = $false
    $script:InTick = $false
    $script:Picking = $false
    $script:MouseStopAt = -1e9
    $script:OcrMaxDim = 2600

    $ReadFn   = { Read-ScreenText }
    $ClickFn  = { [NrNative]::Click([int]$RunCfg.ClickX, [int]$RunCfg.ClickY) }
    $CursorFn = { [NrNative]::Cursor() }

    # Fenster aus ui.xaml laden
    $reader = [System.Xml.XmlReader]::Create((Join-Path $AppDir 'ui.xaml'))
    try { $win = [System.Windows.Markup.XamlReader]::Load($reader) } finally { $reader.Close() }

    $ui = @{}
    $names = @('Root', 'TitleBar', 'BtnMin', 'BtnClose', 'Scroll', 'Inputs', 'BtnRegion', 'LblRegion', 'BtnPoint', 'LblPoint',
               'BtnTest', 'LblPreview', 'TxtStarts', 'TxtContains', 'ChkCase', 'TxtDelay', 'TxtMax',
               'LblName', 'LblStatus', 'LblCount', 'BtnStart', 'ThemeDark', 'ThemeFrost', 'ThemeClear')
    foreach ($n in $names) {
        $ui[$n] = $win.FindName($n)
        if ($null -eq $ui[$n]) { throw "ui.xaml: Element '$n' fehlt." }
    }

    try { Initialize-Ocr } catch { Write-ErrorLog $_; $script:Ocr = $null }

    Restore-Settings
    Update-SetupLabels
    Set-NameDisplay '' $false
    Set-RunningUi $false
    $ui.LblCount.Text = (TF 'T_Count' 0)
    if ($script:Ocr) { Set-Status (T 'T_Ready') } else { Set-Status (T 'T_NoOcr') }

    # --- Ereignisse ---------------------------------------------------------
    $win.Add_SourceInitialized({
        try {
            $script:Hwnd = (New-Object System.Windows.Interop.WindowInteropHelper $win).Handle
            Set-Theme $Cfg.Theme
        } catch { Write-ErrorLog $_ }
    })

    $ui.TitleBar.Add_MouseLeftButtonDown({ try { $win.DragMove() } catch { } })
    $ui.BtnMin.Add_Click({ $win.WindowState = [System.Windows.WindowState]::Minimized })
    $ui.BtnClose.Add_Click({ $win.Close() })

    $ui.BtnRegion.Add_Click({
        Invoke-Safe {
            if ($Loop.Running) { return }
            $r = Show-Picker 'region'
            if ($r) {
                $Cfg.Region = $r
                Update-SetupLabels
                Save-Settings
                # erst lesen, wenn die Auswahl-Ebene sicher vom Bildschirm verschwunden ist
                $testTimer.Stop()
                $testTimer.Start()
            }
        }
    })

    $ui.BtnPoint.Add_Click({
        Invoke-Safe {
            if ($Loop.Running) { return }
            $p = Show-Picker 'point'
            if ($p) {
                $Cfg.Click = $p
                Update-SetupLabels
                Save-Settings
            }
        }
    })

    $ui.BtnTest.Add_Click({ Invoke-Safe { Invoke-TestRead } })

    $ui.BtnStart.Add_Click({
        Invoke-Safe {
            if ($Loop.Running) { Stop-Run }
            # Wer zum Stopp-Knopf faehrt, loest zuerst den Maus-Stopp aus. Der Klick, der dann
            # ankommt, war als "Stopp" gemeint und darf keinen neuen Lauf starten.
            elseif (((Get-NowMs) - $script:MouseStopAt) -gt 1500) { Start-Run }
        }
    })

    $ui.ThemeDark.Add_Checked({ Invoke-Safe { Set-Theme 'dark' } })
    $ui.ThemeFrost.Add_Checked({ Invoke-Safe { Set-Theme 'frost' } })
    $ui.ThemeClear.Add_Checked({ Invoke-Safe { Set-Theme 'clear' } })
    switch ($Cfg.Theme) {
        'frost' { $ui.ThemeFrost.IsChecked = $true }
        'clear' { $ui.ThemeClear.IsChecked = $true }
        default { $ui.ThemeDark.IsChecked = $true }
    }

    $testTimer = New-Object System.Windows.Threading.DispatcherTimer
    $testTimer.Interval = [TimeSpan]::FromMilliseconds(350)
    $testTimer.Add_Tick({
        $testTimer.Stop()
        Invoke-Safe { if (-not $Loop.Running) { Invoke-TestRead } }
    })

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(60)
    $timer.Add_Tick({ Invoke-Tick })

    $win.Add_Closing({
        try { $timer.Stop(); $testTimer.Stop() } catch { }
        if ($Loop.Running) { Stop-Loop $Loop 'user' }
        Save-Settings
    })

    [void][NrNative]::GetAsyncKeyState(0x77)   # "seit dem letzten Aufruf gedrueckt" zuruecksetzen
    $timer.Start()
    [void]$win.ShowDialog()
}
catch {
    Write-ErrorLog $_
    $msg = "NameRnd konnte nicht gestartet werden:`r`n`r`n" + $_.Exception.Message
    $inner = $_.Exception.InnerException
    while ($inner) { $msg = $msg + "`r`n" + $inner.Message; $inner = $inner.InnerException }
    $msg = $msg + "`r`n`r`nDetails: " + $LogPath
    try {
        Add-Type -AssemblyName PresentationFramework
        [void][System.Windows.MessageBox]::Show($msg, 'NameRnd')
    } catch {
        Write-Host $msg
    }
}
