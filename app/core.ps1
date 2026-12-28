# NameRnd - Kernlogik ohne Oberflaeche (dadurch automatisch testbar: tools/test.ps1).
# Diese Datei enthaelt bewusst nur ASCII-Zeichen.

function Split-Terms {
    # "A, Ma; Sch" -> @('A','Ma','Sch')
    param([string]$Text)
    $out = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Text)) {
        foreach ($part in ($Text -split '[,;\r\n]')) {
            $t = $part.Trim()
            if ($t.Length -gt 0) { $out.Add($t) }
        }
    }
    return , $out.ToArray()
}

function Format-NameText {
    # OCR-Ergebnis saeubern: Zeilenumbrueche und Mehrfach-Leerzeichen zu einem Leerzeichen.
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    return (($Text -replace '\s+', ' ').Trim())
}

function Test-NameMatch {
    # Innerhalb eines Feldes reicht EIN Eintrag (ODER). Sind beide Felder gefuellt, muessen beide passen (UND).
    param([string]$Name, [string[]]$Starts, [string[]]$Contains, [bool]$CaseSensitive)
    if ([string]::IsNullOrEmpty($Name)) { return $false }
    $cmp = [System.StringComparison]::OrdinalIgnoreCase
    if ($CaseSensitive) { $cmp = [System.StringComparison]::Ordinal }

    $okStart = $true
    if ($Starts -and $Starts.Count -gt 0) {
        $okStart = $false
        foreach ($t in $Starts) { if ($Name.StartsWith($t, $cmp)) { $okStart = $true; break } }
    }
    $okContains = $true
    if ($Contains -and $Contains.Count -gt 0) {
        $okContains = $false
        foreach ($t in $Contains) { if ($Name.IndexOf($t, $cmp) -ge 0) { $okContains = $true; break } }
    }
    return ($okStart -and $okContains)
}

function ConvertTo-IntInRange {
    param([string]$Text, [int]$Default, [int]$Min, [int]$Max)
    $n = 0
    if (-not [int]::TryParse(("$Text").Trim(), [ref]$n)) { return $Default }
    if ($n -lt $Min) { return $Min }
    if ($n -gt $Max) { return $Max }
    return $n
}

function ConvertTo-Region {
    # Gespeicherten Bereich pruefen. Liefert @{X;Y;W;H} oder $null.
    param($Obj)
    if ($null -eq $Obj) { return $null }
    try {
        $r = @{ X = [int]$Obj.X; Y = [int]$Obj.Y; W = [int]$Obj.W; H = [int]$Obj.H }
    } catch { return $null }
    if ($r.W -lt 4 -or $r.H -lt 4) { return $null }
    return $r
}

function ConvertTo-ClickPoint {
    param($Obj)
    if ($null -eq $Obj -or $null -eq $Obj.X -or $null -eq $Obj.Y) { return $null }
    try { return @{ X = [int]$Obj.X; Y = [int]$Obj.Y } } catch { return $null }
}

function Get-OcrScale {
    # Die Windows-Texterkennung liest kleine Schrift schlecht. Kleine Bereiche werden
    # deshalb vergroessert (Zielhoehe ca. 100 px), hoechstens 4-fach und nie ueber 4000 px Breite.
    param([int]$Width, [int]$Height)
    if ($Width -le 0 -or $Height -le 0) { return 1.0 }
    $s = 100.0 / $Height
    if ($s -lt 1.0) { $s = 1.0 }
    if ($s -gt 4.0) { $s = 4.0 }
    if (($Width * $s) -gt 4000) { $s = [Math]::Max(1.0, 4000.0 / $Width) }
    return [double]$s
}

function Test-RectCovers {
    # Ueberdeckt das Rechteck (Left,Top,Right,Bottom) den Bereich oder den Klickpunkt?
    param($Rect, $Region, $Click)
    if ($Region) {
        $hit = ($Rect.Left -lt ($Region.X + $Region.W)) -and ($Rect.Right -gt $Region.X) -and
               ($Rect.Top -lt ($Region.Y + $Region.H)) -and ($Rect.Bottom -gt $Region.Y)
        if ($hit) { return $true }
    }
    if ($Click) {
        $hit = ($Click.X -ge $Rect.Left) -and ($Click.X -le $Rect.Right) -and
               ($Click.Y -ge $Rect.Top) -and ($Click.Y -le $Rect.Bottom)
        if ($hit) { return $true }
    }
    return $false
}

# ---------------------------------------------------------------------------
# Ablauf: lesen -> pruefen -> klicken -> warten, bis sich der Text aendert -> lesen ...
# Step-Loop wird vom Timer etwa alle 60 ms aufgerufen und blockiert nie.
# ---------------------------------------------------------------------------

function New-LoopState {
    return @{
        Running       = $false
        Phase         = 'idle'      # idle | read | wait
        Attempts      = 0           # Anzahl Klicks in diesem Lauf
        Current       = ''          # zuletzt gelesener Text
        PrevRead      = $null       # vorige Lesung (zwei gleiche = stabil)
        LastClickText = $null       # Text, der beim letzten Klick sichtbar war
        Clicked       = $false
        PhaseStart    = 0.0
        SkipName      = $null       # Treffer des vorigen Laufs: beim Weitersuchen ueberspringen
        HitName       = $null
        Result        = $null       # hit | max | notext | mouse | user | error
    }
}

function Start-Loop {
    param($S, [double]$Now)
    $S.SkipName = $S.HitName
    $S.HitName = $null
    $S.Running = $true
    $S.Phase = 'read'
    $S.Attempts = 0
    $S.Current = ''
    $S.PrevRead = $null
    $S.LastClickText = $null
    $S.Clicked = $false
    $S.PhaseStart = $Now
    $S.Result = $null
}

function Stop-Loop {
    param($S, [string]$Reason)
    $S.Running = $false
    $S.Phase = 'idle'
    $S.Result = $Reason
}

function Step-Loop {
    # Der Parameter heisst absichtlich nicht $Cfg: PowerShell sucht Variablen ueber die Aufrufkette,
    # ein Parameter $Cfg wuerde die gleichnamige Variable des Hauptskripts in $Read ueberdecken.
    # $Run: StartTerms, ContainTerms, CaseSensitive, DelayMs, MaxAttempts, ClickX, ClickY,
    #       ChangeTimeoutMs, EmptyTimeoutMs
    # $Read liefert den Text im Bereich, $Click klickt den Repeat-Knopf,
    # $Cursor liefert die Mausposition als @(x, y).
    param($S, $Run, [double]$Now, [scriptblock]$Read, [scriptblock]$Click, [scriptblock]$Cursor)
    if (-not $S.Running) { return }
    $elapsed = $Now - $S.PhaseStart

    if ($S.Phase -eq 'wait') {
        if ($elapsed -lt $Run.DelayMs) { return }
        $S.Phase = 'read'
        $S.PrevRead = $null
    }

    $text = Format-NameText ([string](& $Read))
    $S.Current = $text

    if ($text.Length -eq 0) {
        # Seite laedt noch (oder der Bereich ist falsch): eine Weile abwarten, dann aufgeben.
        $S.PrevRead = $null
        if ($elapsed -gt ($Run.DelayMs + $Run.EmptyTimeoutMs)) { Stop-Loop $S 'notext' }
        return
    }

    # Erst zwei gleiche Lesungen hintereinander gelten als stabil (Schutz vor Einblend-Animationen).
    if ($text -cne $S.PrevRead) { $S.PrevRead = $text; return }

    # Nach einem Klick warten, bis wirklich ein neuer Name da ist (mit Zeitlimit).
    if ($S.Clicked -and ($text -ceq $S.LastClickText) -and ($elapsed -lt ($Run.DelayMs + $Run.ChangeTimeoutMs))) { return }

    $match = Test-NameMatch -Name $text -Starts $Run.StartTerms -Contains $Run.ContainTerms -CaseSensitive $Run.CaseSensitive
    if ($match -and (-not $S.Clicked) -and $S.SkipName -and ($text -ceq $S.SkipName)) { $match = $false }
    if ($match) {
        $S.HitName = $text
        Stop-Loop $S 'hit'
        return
    }

    if ($Run.MaxAttempts -gt 0 -and $S.Attempts -ge $Run.MaxAttempts) { Stop-Loop $S 'max'; return }

    # Notbremse: hat der Nutzer die Maus vom Knopf wegbewegt, wird nicht weitergeklickt.
    if ($S.Clicked) {
        $c = & $Cursor
        if ([Math]::Abs($c[0] - $Run.ClickX) -gt 8 -or [Math]::Abs($c[1] - $Run.ClickY) -gt 8) {
            Stop-Loop $S 'mouse'
            return
        }
    }

    & $Click
    $S.Attempts++
    $S.Clicked = $true
    $S.LastClickText = $text
    $S.Phase = 'wait'
    $S.PhaseStart = $Now
    $S.PrevRead = $null
}
