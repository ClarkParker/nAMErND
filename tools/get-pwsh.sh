#!/usr/bin/env bash
# Laedt PowerShell 7 fuer Linux in einen Ordner (Standard: /tmp/pwsh), damit sich die
# Skripte unter Linux auf Syntax pruefen und die Logik-Tests ausfuehren lassen.
# WPF, Texterkennung und Mausklicks laufen damit NICHT - die gibt es nur unter Windows.
# Aufruf: tools/get-pwsh.sh [zielordner]   ->  danach: PWSH=<zielordner>/pwsh tools/pack.sh
set -euo pipefail
dest="${1:-/tmp/pwsh}"
ver="7.4.6"
if [ -x "$dest/pwsh" ]; then echo "$dest/pwsh"; exit 0; fi
mkdir -p "$dest"
curl -fsSL -o "$dest/pwsh.tar.gz" \
  "https://github.com/PowerShell/PowerShell/releases/download/v${ver}/powershell-${ver}-linux-x64.tar.gz"
tar -xzf "$dest/pwsh.tar.gz" -C "$dest"
rm "$dest/pwsh.tar.gz"
chmod +x "$dest/pwsh"
echo "$dest/pwsh"
