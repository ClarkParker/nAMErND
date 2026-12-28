# NameRnd – Übergabe / Handover

Stand-Dokument für einen neuen Chat. Enthält Überblick, Aufbau, die Fallen und
ganz unten einen fertig kopierbaren **Übergabe-Prompt**.

---

## 1. Was ist NameRnd?

Eine kleine **Windows-App**: Sie liest einen Namen per Texterkennung aus einem
Bildschirmbereich und klickt so lange auf den „Repeat“-Knopf einer Webseite, bis
der Name zum Filter passt („Beginnt mit“ / „Enthält“).

Hintergrund: Die Webseite hat keine Namenseingabe, nur einen Zufallsgenerator mit
Textzeile und Repeat-Knopf, und liegt in einem geschützten Bereich (Profil).
Deshalb Bilderkennung statt Zugriff auf die Seite.

Technik (bewusst nichts Eigenes erfunden): Windows PowerShell 5.1 + WPF, die in
Windows eingebaute OCR (`Windows.Media.Ocr`), Win32 für Klick und Taste F8.
Keine Zusatzinstallation, keine Adminrechte.

## 2. Starten / Prüfen / Paketieren

```bash
PWSH=$(tools/get-pwsh.sh) tools/pack.sh   # Prüfungen + Tests + dist/NameRnd.zip
```

- `tools/get-pwsh.sh` lädt PowerShell 7 für Linux (nur für Syntax und Logik-Tests).
- `tools/pack.sh` prüft: Skripte reines ASCII, CRLF/BOM, `ui.xaml` gültiges XML,
  Logik-Tests (`tools/test.ps1`, aktuell 56), und baut das ZIP.
- Unter Windows: `install.bat` (Installation), `start.bat` (ohne Installation),
  `uninstall.bat`. Tests dort: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\test.ps1`.
- Fehlersuche unter Windows: `%APPDATA%\NameRnd\error.log`; mit `NAMERND_DEBUG=1`
  bleibt das Konsolenfenster sichtbar.

## 3. Dateien

```
app/NameRnd.ps1   Hauptprogramm: Fenster, Designs, Texterkennung, Bereichsauswahl, Timer
app/core.ps1      Filter + Ablauf als Zustandsautomat, ohne Oberfläche (testbar)
app/ui.xaml       Fenster, Stile, Vorlagen und ALLE Texte (sys:String, Schlüssel T_...)
app/setup.ps1     Installation / Deinstallation (-Mode install|uninstall)
install.bat, uninstall.bat, start.bat, LIESMICH.txt   Paket für den Endnutzer
tools/test.ps1    Tests für core.ps1 (mit simulierter Webseite)
tools/pack.sh     Prüfungen + ZIP        tools/get-pwsh.sh   PowerShell für Linux holen
```

Installationsziel: `%LOCALAPPDATA%\Programs\NameRnd`, Einstellungen in
`%APPDATA%\NameRnd\settings.json`. Aus dem Projekt MoodSlide stammt nur das
Starter-Prinzip (`.bat` ruft PowerShell, dazu `LIESMICH.txt`), sonst nichts.

## 4. Ablauf (Step-Loop in core.ps1)

Ein `DispatcherTimer` ruft alle 60 ms `Invoke-Tick` → `Step-Loop` auf; nichts blockiert.

1. Bereich fotografieren, bei kleiner Schrift vergrößern, OCR → Text.
2. Erst **zwei gleiche Lesungen** hintereinander gelten als stabil.
3. Passt der Text zum Filter → Treffer, Stopp, Ton.
4. Sonst Klick auf den gemerkten Punkt, dann mindestens „Pause (ms)“ warten und
   weiterlesen, bis sich der Text ändert (Zeitlimit 1,5 s, falls derselbe Name wieder kommt).
5. Stopp-Gründe: `hit`, `max` (Klick-Limit), `notext` (4 s kein Text), `mouse`
   (Maus vom Knopf wegbewegt = Notbremse), `user` (F8 / Stopp-Knopf), `error`.

Filter: innerhalb eines Feldes reicht ein Eintrag (Komma = oder); sind beide
Felder gefüllt, muss beides passen. Nach einem Treffer überspringt ein erneuter
Start genau diesen Namen und sucht weiter.

## 5. Fallen (alle schon einmal passiert oder vom Prüfer gefunden)

- **Variablen-Überdeckung:** PowerShell sucht Variablen über die Aufrufkette. Ein
  Funktionsparameter namens `$Cfg` überdeckte die Skript-Variable `$Cfg` in allem,
  was darunter aufgerufen wurde – die Suche las nie Text. Deshalb heißt der
  Parameter in `Step-Loop` `$Run`, und `Read-ScreenText` nimmt `$script:Cfg`.
- **PSObject-Hülle:** Was aus einer Funktion oder `New-Object` kommt und über einen
  `object`-Indexer gespeichert wird (z. B. `$win.Resources[...]`), landet als
  PSObject dort; WPF lehnt das ab. Immer casten: `[SolidColorBrush](New-Brush ...)`.
- **Hashtable-Schlüssel:** keine Schlüssel wie `Contains`, `Count`, `Keys` – sie
  kollidieren mit den Mitgliedern der Hashtable. Daher `StartTerms` / `ContainTerms`.
- **Nur ASCII in `.ps1`:** Windows PowerShell 5.1 liest Dateien ohne BOM als ANSI.
  Umlaute stehen in `ui.xaml` und werden mit `T 'T_...'` / `TF` geholt.
- **Koordinaten:** Der Prozess ist „system DPI aware“. Gespeichert werden echte
  Bildschirm-Pixel (über `PointToScreen`), nie WPF-Einheiten. Bei Bildschirmen mit
  unterschiedlicher Skalierung stimmt das nur auf dem Hauptbildschirm.
- **Durchsichtiges Fenster:** `AllowsTransparency=True` + Weichzeichner über
  `SetWindowCompositionAttribute`. Solche Fenster kann Windows nicht abrunden →
  Dark Glass und Frost Glass sind eckig, nur Clear (ohne Weichzeichner) ist rund.
- **Konsolenfenster:** Start über `conhost.exe powershell.exe ...`, sonst bleibt mit
  Windows Terminal als Standard ein Fenster in der Taskleiste.
- **Deinstallation:** `uninstall.bat` kann sich selbst löschen – deshalb vorher
  `cd /d "%TEMP%"` und alles in einer Zeile.
- **Fensterhöhe:** Das Fenster muss auf 1080p bei 150 % Skalierung passen (ca. 670
  Einheiten Höhe). Der Einstellungsteil ist deshalb scrollbar und kompakt gehalten.
- **Maus-Notbremse und Stopp-Knopf:** Wer zum Stopp-Knopf fährt, löst zuerst die
  Notbremse aus; der folgende Klick darf 1,5 s lang keinen neuen Lauf starten.

## 6. Stand und offene Punkte

- **Noch nie unter Windows gelaufen.** Geprüft sind nur Syntax, XML und die Logik.
  Zuerst testen lassen: Start der App, Weichzeichner-Effekt, Bereichsauswahl,
  „Testlesen“, ein kompletter Suchlauf, F8, Installation und Deinstallation.
- Ungeprüft: der schnelle OCR-Weg über den Arbeitsspeicher (es gibt einen
  automatischen Ersatzweg über eine Temp-Datei) und ob Esc in der Auswahl-Ebene
  ankommt (Rechtsklick bricht ebenfalls ab).
- Kein eigenes Programmsymbol (die Verknüpfung nutzt ein Windows-Symbol).
- Mögliche Wünsche, bisher nicht verlangt und nicht gebaut: „Enthält nicht“,
  Liste der zuletzt gelesenen Namen, Sprachauswahl für die Texterkennung.

## 7. Arbeitsweise

- Sprache mit dem Nutzer: **Deutsch**, kurz. Der Nutzer will erst ein knappes
  Konzept sehen, dann die Umsetzung, und fertige Lösungen statt Eigenbau.
- Nach jeder lauffähigen Änderung: `tools/pack.sh`, committen, pushen und das ZIP
  schicken. Ehrlich sagen, was ungetestet ist.
- Größere Arbeiten mit dem Orchestrierungs-Skill verteilen, aber sparsam. Bewährt:
  ein unabhängiger Prüfer (starkes Modell) für alles, was sich hier nicht ausführen lässt.

---

## 8. ÜBERGABE-PROMPT (für neuen Chat kopieren)

> Ich arbeite an **NameRnd**, einer kleinen Windows-App im Repo
> `ClarkParker/nAMErND` (Branch `main`). Bitte lies zuerst `CLAUDE.md` und
> `HANDOVER.md` im Repo – dort stehen Aufbau, Fallen und offene Punkte.
>
> Kurzfassung: Die App liest einen Namen per Windows-Texterkennung aus einem
> gewählten Bildschirmbereich und klickt so lange auf den Repeat-Knopf einer
> Webseite, bis der Name zu meinem Filter passt („Beginnt mit“ / „Enthält“).
> Technik: Windows PowerShell 5.1 + WPF (`app/NameRnd.ps1`, `app/ui.xaml`),
> Ablauf-Logik in `app/core.ps1` mit Tests, Installer über `install.bat` →
> `app/setup.ps1`. Drei Designs: Dark Glass, Frost Glass, Clear.
>
> WICHTIG:
> - Du kannst die App hier **nicht starten** (kein Windows). Prüfe jede Änderung
>   mit `PWSH=$(tools/get-pwsh.sh) tools/pack.sh` und sag ehrlich, was ungetestet ist.
> - Ziel ist Windows PowerShell 5.1 ohne Zusatzinstallation. `.ps1`/`.bat` nur
>   ASCII, Texte mit Umlauten in `app/ui.xaml`.
> - Nichts hinzudichten: nur bauen, was ich verlange. Erst kurzes Konzept, wenn
>   die Aufgabe größer ist.
> - Antworten auf **Deutsch**, kurz. Nach jeder lauffähigen Änderung committen,
>   pushen und mir die neue `NameRnd.zip` schicken.
>
> Mein nächstes Anliegen ist: <HIER DEINE AUFGABE>
