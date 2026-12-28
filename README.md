# NameRnd

Kleine Windows-App: liest einen Namen per Texterkennung vom Bildschirm und klickt so
lange auf den „Repeat“-Knopf einer Webseite, bis der Name zu deinem Filter passt
(„Beginnt mit“ / „Enthält“).

Gedacht für Seiten, die nur einen Zufallsgenerator mit Textzeile und Repeat-Knopf
haben und bei denen man an den Text selbst nicht herankommt – deshalb Bilderkennung.

## Für Nutzer

1. ZIP entpacken, Doppelklick auf `install.bat` (keine Adminrechte, nichts nachzuladen).
2. Verknüpfung „NameRnd“ auf dem Desktop starten.
3. Bereich wählen → Repeat-Knopf zeigen → Filter eintragen → Start (oder F8).

Anhalten: F8, Stopp-Knopf oder Maus bewegen. Alles Weitere steht in `LIESMICH.txt`.

Voraussetzung: Windows 10 oder 11. Die App läuft komplett lokal.

## Technik

| Aufgabe | Lösung (nichts Eigenes erfunden) |
|---|---|
| Texterkennung | in Windows eingebaute OCR (`Windows.Media.Ocr`) |
| Oberfläche | WPF, geladen aus `app/ui.xaml`; Designs Dark Glass, Frost Glass, Clear |
| Klick / Taste F8 | Win32 (`SetCursorPos`, `mouse_event`, `GetAsyncKeyState`) |
| Laufzeit | Windows PowerShell 5.1, in Windows enthalten |
| Installer | `install.bat` → `app/setup.ps1` (kopiert nach `%LOCALAPPDATA%\Programs\NameRnd`, legt Verknüpfungen an) |

```
app/NameRnd.ps1   Fenster, Texterkennung, Bereichsauswahl
app/core.ps1      Filter und Ablauf (lesen → prüfen → klicken → warten), ohne Oberfläche
app/ui.xaml       Fenster, Stile, alle Texte
app/setup.ps1     Installation / Deinstallation
tools/test.ps1    Tests für core.ps1
tools/pack.sh     Prüfungen + baut dist/NameRnd.zip
```

Die `.ps1`-Dateien sind bewusst reines ASCII (Windows PowerShell 5.1 liest Dateien
ohne BOM als ANSI); alle Texte mit Umlauten stehen in `ui.xaml`.

Tests: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\test.ps1`

Fehlersuche: `%APPDATA%\NameRnd\error.log`; mit gesetzter Umgebungsvariable
`NAMERND_DEBUG=1` bleibt das Konsolenfenster sichtbar.
