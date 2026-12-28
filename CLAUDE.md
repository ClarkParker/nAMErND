# NameRnd – Arbeitsregeln

Zuerst `HANDOVER.md` lesen: dort stehen Aufbau, Fallen und offene Punkte.

- Mit dem Nutzer **Deutsch** sprechen, kurz und ohne Fachjargon.
- Ziel-Laufzeit ist **Windows PowerShell 5.1** (nicht PowerShell 7), ohne Zusatzinstallation.
- Hier (Linux) lässt sich die App **nicht starten**. Prüfen geht nur so:
  `PWSH=$(tools/get-pwsh.sh) tools/pack.sh` (Syntax-nahe Prüfungen, Logik-Tests, baut `dist/NameRnd.zip`).
  Nie behaupten, etwas sei unter Windows getestet.
- `.ps1` und `.bat` bleiben **reines ASCII**; Texte mit Umlauten gehören in `app/ui.xaml`.
- `.bat` und `LIESMICH.txt` brauchen CRLF, `LIESMICH.txt` zusätzlich ein UTF-8-BOM (`.gitattributes` schaltet jede Umwandlung ab).
- Ablauf-Logik gehört in `app/core.ps1` und bekommt einen Test in `tools/test.ps1`.
- Nichts hinzudichten: nur bauen, was der Nutzer verlangt.
- Nach jeder lauffähigen Änderung: `tools/pack.sh`, committen, pushen, `dist/NameRnd.zip` an den Nutzer schicken.
