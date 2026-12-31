#!/bin/zsh
# Installs Vanilla into Applications: downloads the latest release from GitHub, checks it, copies it.
# No admin password, nothing else is changed. To remove it: quit Vanilla and put it in the Trash.
set -e
R=https://github.com/rampellisaieshwar/vanilla/releases/latest/download
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo "Vanilla needs a Mac with Apple silicon (M1 or newer)."; exit 1; }
(( $(sw_vers -productVersion | cut -d. -f1) >= 26 )) || { echo "Vanilla needs macOS 26 or newer. This Mac has $(sw_vers -productVersion)."; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; cd "$T"
echo "Downloading Vanilla…"; curl -fsSLO "$R/Vanilla.zip"; curl -fsSLO "$R/Vanilla.zip.sha256"
shasum -a 256 -c Vanilla.zip.sha256 >/dev/null || { echo "The download is damaged. Nothing was installed."; exit 1; }
ditto -x -k Vanilla.zip .; codesign --verify --strict Vanilla.app
D=${VANILLA_DIR:-/Applications}; [[ -w $D ]] || { D=$HOME/Applications; mkdir -p "$D"; }
ID=io.github.rampellisaieshwar.vanilla
if [[ -e $D/Vanilla.app ]]; then
  [[ $(defaults read "$D/Vanilla.app/Contents/Info" CFBundleIdentifier 2>/dev/null) == $ID ]] || { echo "There is another app called Vanilla in $D. I left it alone and installed nothing. Move or rename it first."; exit 1; }
  osascript -e "tell application id \"$ID\" to quit" 2>/dev/null || true; sleep 1; rm -rf "$D/Vanilla.app"
fi
ditto Vanilla.app "$D/Vanilla.app"; echo "Installed in $D. Opening it: allow the things it lists, then press Control-Option-Space and talk."
F=; for c in claude codex agy; do for p in /opt/homebrew/bin ~/.local/bin /usr/local/bin ~/.claude/local; do [[ -x $p/$c ]] && F=1; done; done
[[ -n $F ]] || echo "It also needs one of these, signed in: Claude Code, OpenAI Codex or Google Antigravity CLI. Links: https://rampellisaieshwar.github.io/vanilla/#install"
[[ -n $VANILLA_NO_OPEN ]] || open "$D/Vanilla.app"
