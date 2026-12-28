# Tests fuer die Kernlogik (app/core.ps1). Laeuft mit Windows PowerShell und mit pwsh:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\test.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'app/core.ps1')

$script:Fail = 0
$script:Pass = 0
function Check {
    param([string]$Name, $Actual, $Expected)
    if ("$Actual" -ceq "$Expected") { $script:Pass++ }
    else { $script:Fail++; Write-Host "FAIL  $Name  -> '$Actual' (erwartet '$Expected')" -ForegroundColor Red }
}

# --- Split-Terms -----------------------------------------------------------
Check 'split basic'  ((Split-Terms 'A, Ma ;Sch') -join '|') 'A|Ma|Sch'
Check 'split empty'  (Split-Terms '').Count 0
Check 'split blanks' (Split-Terms ' , ,; ').Count 0
Check 'split single' (Split-Terms 'wolf').Count 1
Check 'split is array' ((Split-Terms 'wolf') -is [array]) 'True'

# --- Format-NameText -------------------------------------------------------
Check 'format' (Format-NameText "  Dark `r`n  Wolf  ") 'Dark Wolf'
Check 'format null' (Format-NameText $null) ''

# --- Test-NameMatch --------------------------------------------------------
$none = @()
Check 'starts hit'        (Test-NameMatch 'Marlon' @('A', 'Ma') $none $false) 'True'
Check 'starts miss'       (Test-NameMatch 'Tom' @('A', 'Ma') $none $false) 'False'
Check 'starts ignorecase' (Test-NameMatch 'marlon' @('MA') $none $false) 'True'
Check 'starts case'       (Test-NameMatch 'marlon' @('MA') $none $true) 'False'
Check 'contains hit'      (Test-NameMatch 'Greywolf' $none @('star', 'wolf') $false) 'True'
Check 'contains miss'     (Test-NameMatch 'Greyfox' $none @('star', 'wolf') $false) 'False'
Check 'both hit'          (Test-NameMatch 'Starwolf' @('S') @('wolf') $false) 'True'
Check 'both half'         (Test-NameMatch 'Starfox' @('S') @('wolf') $false) 'False'
Check 'both other half'   (Test-NameMatch 'Greywolf' @('S') @('wolf') $false) 'False'
Check 'no filter'         (Test-NameMatch 'Tom' $none $none $false) 'True'
Check 'empty name'        (Test-NameMatch '' @('A') $none $false) 'False'
Check 'umlaut'            (Test-NameMatch ([string][char]0xC4 + 'nne') @([string][char]0xE4) $none $false) 'True'

# --- Zahlen / Einstellungen ------------------------------------------------
Check 'int ok'      (ConvertTo-IntInRange ' 250 ' 150 0 10000) 250
Check 'int bad'     (ConvertTo-IntInRange 'abc' 150 0 10000) 150
Check 'int low'     (ConvertTo-IntInRange '-5' 150 0 10000) 0
Check 'int high'    (ConvertTo-IntInRange '99999' 150 0 10000) 10000
Check 'region ok'   (ConvertTo-Region ([pscustomobject]@{ X = 10; Y = 20; W = 300; H = 40 })).W 300
Check 'region tiny' ($null -eq (ConvertTo-Region ([pscustomobject]@{ X = 1; Y = 2; W = 2; H = 40 }))) 'True'
Check 'region null' ($null -eq (ConvertTo-Region $null)) 'True'
Check 'region json' (ConvertTo-Region ('{"X":5,"Y":6,"W":70,"H":80}' | ConvertFrom-Json)).H 80
Check 'click ok'    (ConvertTo-ClickPoint ([pscustomobject]@{ X = 7; Y = 9 })).Y 9
Check 'click null'  ($null -eq (ConvertTo-ClickPoint ([pscustomobject]@{ X = 7 }))) 'True'

# --- Get-OcrScale ----------------------------------------------------------
Check 'scale small' (Get-OcrScale 300 25) 4
Check 'scale mid'   (Get-OcrScale 300 50) 2
Check 'scale big'   (Get-OcrScale 300 200) 1
Check 'scale wide'  (Get-OcrScale 2000 25) 2

# --- Test-RectCovers -------------------------------------------------------
$rect = @{ Left = 100; Top = 100; Right = 400; Bottom = 600 }
Check 'covers region' (Test-RectCovers $rect @{ X = 350; Y = 550; W = 200; H = 100 } $null) 'True'
Check 'free region'   (Test-RectCovers $rect @{ X = 500; Y = 100; W = 200; H = 40 } $null) 'False'
Check 'covers click'  (Test-RectCovers $rect $null @{ X = 200; Y = 200 }) 'True'
Check 'free click'    (Test-RectCovers $rect $null @{ X = 900; Y = 200 }) 'False'

# --- Ablauf ----------------------------------------------------------------
# Simulierte Webseite: jeder Klick zeigt nach $LagMs den naechsten Namen der Liste.
function Invoke-Sim {
    param([string[]]$Names, $Cfg, [int]$LagMs = 100, [int]$MaxMs = 60000, $State = $null,
          [int]$MouseMoveAtClick = -1, [switch]$Blank)
    $sim = @{ Index = 0; Shown = $Names[0]; Pending = $null; PendingAt = 0.0; Now = 0.0; Clicks = 0; Cursor = @(0, 0) }
    $s = $State
    if (-not $s) { $s = New-LoopState }
    $read = {
        if ($sim.Pending -ne $null -and $sim.Now -ge $sim.PendingAt) { $sim.Shown = $sim.Pending; $sim.Pending = $null }
        if ($Blank) { return '' }
        return $sim.Shown
    }
    $click = {
        $sim.Clicks++
        $sim.Cursor = @($Cfg.ClickX, $Cfg.ClickY)
        if ($sim.Clicks -eq $MouseMoveAtClick) { $sim.Cursor = @(($Cfg.ClickX + 300), $Cfg.ClickY) }
        if ($sim.Index -lt ($Names.Count - 1)) { $sim.Index++ }
        $sim.Pending = $Names[$sim.Index]
        $sim.PendingAt = $sim.Now + $LagMs
    }
    $cursor = { return $sim.Cursor }
    Start-Loop $s $sim.Now
    while ($s.Running -and $sim.Now -lt $MaxMs) {
        Step-Loop $s $Cfg $sim.Now $read $click $cursor
        $sim.Now += 60
    }
    return @{ State = $s; Clicks = $sim.Clicks; Ms = $sim.Now }
}

function New-Cfg {
    param([string]$Starts = '', [string]$Contains = '', [int]$Max = 0, [int]$Delay = 150)
    return @{
        StartTerms = (Split-Terms $Starts); ContainTerms = (Split-Terms $Contains); CaseSensitive = $false
        DelayMs = $Delay; MaxAttempts = $Max; ClickX = 500; ClickY = 500
        ChangeTimeoutMs = 1500; EmptyTimeoutMs = 4000
    }
}

$r = Invoke-Sim @('Tom', 'Bert', 'Anna', 'Zed') (New-Cfg -Starts 'A')
Check 'loop hit result' $r.State.Result 'hit'
Check 'loop hit name'   $r.State.HitName 'Anna'
Check 'loop hit clicks' $r.Clicks 2

$r = Invoke-Sim @('Anna', 'Bert') (New-Cfg -Starts 'A')
Check 'first already matches' $r.State.Result 'hit'
Check 'first match no click'  $r.Clicks 0

# Weitersuchen nach einem Treffer: der alte Treffer wird uebersprungen.
$r2 = Invoke-Sim @('Anna', 'Bert', 'Alma') (New-Cfg -Starts 'A') -State $r.State
Check 'resume skips old hit' $r2.State.HitName 'Alma'
Check 'resume clicks'        $r2.Clicks 2

# Langsame Seite: der neue Name kommt erst nach 900 ms -> trotzdem nur ein Klick pro Name.
$r = Invoke-Sim @('Tom', 'Bert', 'Anna') (New-Cfg -Starts 'A') -LagMs 900
Check 'slow page hit'    $r.State.HitName 'Anna'
Check 'slow page clicks' $r.Clicks 2

# Derselbe Name zweimal hintereinander: nach dem Zeitlimit wird weitergeklickt.
$r = Invoke-Sim @('Tom', 'Tom', 'Tom', 'Anna') (New-Cfg -Starts 'A')
Check 'same name hit'    $r.State.HitName 'Anna'
Check 'same name clicks' $r.Clicks 3

$r = Invoke-Sim @('Tom', 'Bert', 'Carl', 'Dora', 'Emil', 'Finn') (New-Cfg -Starts 'A' -Max 3)
Check 'max result' $r.State.Result 'max'
Check 'max clicks' $r.Clicks 3

$r = Invoke-Sim @('Tom', 'Bert', 'Carl', 'Dora', 'Emil') (New-Cfg -Starts 'A') -MouseMoveAtClick 2
Check 'mouse result' $r.State.Result 'mouse'
Check 'mouse clicks' $r.Clicks 2

$r = Invoke-Sim @('Tom') (New-Cfg -Starts 'A') -Blank
Check 'notext result' $r.State.Result 'notext'
Check 'notext clicks' $r.Clicks 0

$r = Invoke-Sim @('Tom', 'Greyfox', 'Starwolf', 'Zed') (New-Cfg -Starts 'S' -Contains 'wolf, fox')
Check 'combined hit' $r.State.HitName 'Starwolf'

# Step-Loop darf Variablen des Aufrufers nicht ueberdecken (das Hauptskript liest $Cfg.Region im Reader).
$Cfg = @{ Marker = 'outer' }
$seen = @{ Value = $null }
$s = New-LoopState
Start-Loop $s 0
Step-Loop $s (New-Cfg -Starts 'A') 0 { $seen.Value = $Cfg.Marker; 'Tom' } { } { @(0, 0) }
Check 'reader sees caller Cfg' $seen.Value 'outer'

Write-Host ''
if ($script:Fail -eq 0) { Write-Host "OK  $($script:Pass) Tests bestanden" -ForegroundColor Green; exit 0 }
Write-Host "$($script:Fail) von $($script:Pass + $script:Fail) Tests fehlgeschlagen" -ForegroundColor Red
exit 1
