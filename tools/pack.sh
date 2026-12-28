#!/usr/bin/env bash
# Prueft die Dateien und baut dist/NameRnd.zip (das Paket fuer den Endnutzer).
# Aufruf: tools/pack.sh        (optional: PWSH=/pfad/zu/pwsh fuer die Logik-Tests)
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FEHLER: $*" >&2; exit 1; }

# Windows PowerShell 5.1 liest .ps1 ohne BOM als ANSI -> Skripte muessen reines ASCII sein.
if LC_ALL=C grep -nP '[^\x00-\x7F]' app/*.ps1 tools/test.ps1 ./*.bat; then fail "Nicht-ASCII-Zeichen in Skripten"; fi
for f in ./*.bat LIESMICH.txt; do
  file "$f" | grep -q 'CRLF' || fail "$f braucht CRLF-Zeilenenden"
done
[ "$(head -c3 LIESMICH.txt | od -An -tx1 | tr -d ' \n')" = "efbbbf" ] || fail "LIESMICH.txt braucht ein UTF-8-BOM"
xmllint --noout app/ui.xaml || fail "ui.xaml ist kein gueltiges XML"

if [ -n "${PWSH:-}" ]; then
  DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 "$PWSH" -NoProfile -File tools/test.ps1 || fail "Tests fehlgeschlagen"
fi

rm -rf dist && mkdir -p dist/NameRnd/app
cp install.bat start.bat uninstall.bat LIESMICH.txt dist/NameRnd/
cp app/NameRnd.ps1 app/core.ps1 app/setup.ps1 app/ui.xaml dist/NameRnd/app/
(cd dist && zip -qr NameRnd.zip NameRnd)
rm -rf dist/NameRnd
echo "OK: dist/NameRnd.zip"
unzip -l dist/NameRnd.zip
