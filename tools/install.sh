#!/usr/bin/env bash
# ===========================================================================
# INSTALL "AUDIO" ON THIS COMPUTER (macOS / Linux)
#
#     sh installer.cmd                      (from the root of the project: the same file as on Windows)
#     sh installer.cmd --all                install every optional component without asking
#     sh installer.cmd --yes                no questions (default answers)
#     sh installer.cmd --language fr        set the app's interface language without asking
#     sh installer.cmd --uninstall          remove the app, its shortcuts and, if you agree, the offline voices
#                                           (your files and settings are kept)
#
# Checks every tool and only installs what is missing, installs the app in the
# user's folder, asks for the interface language, offers a Desktop shortcut,
# ffmpeg for videos and the offline voices (Piper) for the interface language.
# Safe to run again. LF line endings. Works with bash 3.2 (Mac).
# Variables to test elsewhere: AUDIO_FOLDER, AUDIO_DESKTOP, and (tests only)
# AUDIO_SETTINGS = the settings file the language is written to.
# ===========================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # the script lives in <project>/tools/
# Interface languages of the app (code + native name); the first one is the default.
LANG_CODES=(en fr nl de es it pt pl uk nb)
LANG_NAMES=(English Français Nederlands Deutsch Español Italiano Português Polski Українська Norsk)
# Offline voices (Piper): the voice prepared for each interface language, in the same order.
# Only its locale (fr-FR, ...) matters: ui/piper_voices.json gives the Piper voice of that locale.
OFFLINE_VOICES=(en-US-AvaNeural fr-FR-YvetteNeural nl-NL-ColetteNeural de-DE-TanjaNeural es-ES-XimenaNeural
                it-IT-ElsaNeural pt-PT-RaquelNeural pl-PL-ZofiaNeural uk-UA-PolinaNeural nb-NO-PernilleNeural)
YES=0; UNINSTALL=0; ALL=0; LANGUAGE=""
while (( $# > 0 )); do
  case "$1" in
    --yes|-y) YES=1 ;;
    --all) ALL=1 ;;
    --uninstall) UNINSTALL=1 ;;
    --language) LANGUAGE="${2:-}"; shift ;;
    --language=*) LANGUAGE="${1#--language=}" ;;
    --help|-h)
      echo "Usage: sh installer.cmd [--all] [--yes] [--language <code>] [--uninstall]"
      echo "  Languages: ${LANG_CODES[*]} (default ${LANG_CODES[0]})"
      echo "  Variables: AUDIO_FOLDER, AUDIO_DESKTOP, AUDIO_SETTINGS (tests)"
      exit 0 ;;
  esac
  shift
done
SUMMARY=()

c_green=$'\e[32m'; c_yellow=$'\e[33m'; c_cyan=$'\e[36m'; c_end=$'\e[0m'
step()  { printf '\n%s-- %s%s\n' "$c_cyan" "$1" "$c_end"; }
ok()    { printf '   %sOK%s  %s\n' "$c_green" "$c_end" "$1"; }
info()  { printf '       %s\n' "$1"; }
warn()  { printf '   %s!!  %s%s\n' "$c_yellow" "$1" "$c_end"; SUMMARY+=("$1"); }
confirm() {              # confirm "question" y|n
  local r; if (( YES )); then [[ "$2" == y ]]; return; fi
  read -r -p "   ?   $1 ($( [[ "$2" == y ]] && echo Y/n || echo y/N )) " r </dev/tty
  r="${r:-$2}"; [[ "$r" == [yYoO]* ]]
}

case "$(uname -s)" in
  Darwin) SYS=mac ;;
  Linux)  if command -v apt-get >/dev/null; then SYS=apt
          elif command -v dnf >/dev/null; then SYS=dnf
          elif command -v pacman >/dev/null; then SYS=pacman
          else SYS=linux; fi ;;
  *) SYS=other ;;
esac
SUDO=""; [[ $EUID -ne 0 ]] && command -v sudo >/dev/null && SUDO="sudo"

# === SETTINGS ==============================================================
if [[ "$SYS" == mac ]]; then
  DEST="${AUDIO_FOLDER:-$HOME/Library/Application Support/audio}"
  APP="$HOME/Applications/audio.app"
else
  DEST="${AUDIO_FOLDER:-${XDG_DATA_HOME:-$HOME/.local/share}/audio}"
  MENU="${XDG_DATA_HOME:-$HOME/.local/share}/applications/audio.desktop"
fi
DESKTOP="${AUDIO_DESKTOP:-$( (command -v xdg-user-dir >/dev/null && xdg-user-dir DESKTOP) || echo "$HOME/Desktop")}"
SETTINGS="${AUDIO_SETTINGS:-$HOME/Music/Audio/settings.json}"   # shared with the app (key "ui_language")
# Where the app keeps the offline engine and voices (the same folder as offline.py): app data, not the user's files.
if [[ "$SYS" == mac ]]; then OFFLINE_DIR="$HOME/Library/Application Support/audio/offline"
else OFFLINE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/audio/offline"; fi
FILES=(audio.py moteur.py video.py offline.py requirements.txt)
# === END OF SETTINGS =======================================================

install_packages() {     # install_packages "brew packages" "apt packages" "dnf packages" "pacman packages"
  case "$SYS" in
    mac)
      if ! command -v brew >/dev/null; then
        info "Homebrew is missing: installing it (your session password will be asked)..."
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || /usr/local/bin/brew shellenv)"
      fi
      [[ -n "$1" ]] && brew install $1 ;;
    apt)    [[ -n "$2" ]] && $SUDO apt-get update -qq && $SUDO apt-get install -y $2 ;;
    dnf)    [[ -n "$3" ]] && $SUDO dnf install -y $3 ;;
    pacman) [[ -n "$4" ]] && $SUDO pacman -S --noconfirm --needed $4 ;;
    *) return 1 ;;
  esac
}

find_python() {          # the first Python 3.10+ (on Mac, /usr/bin/python3 is often too old)
  local c
  for c in python3.13 python3.12 python3.11 python3.10 python3 \
           /opt/homebrew/bin/python3.12 /usr/local/bin/python3.12 python; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' 2>/dev/null; then
      command -v "$c"; return 0
    fi
  done
  return 1
}

display_engine_present() {   # Linux: GTK + WebKit for the window (pywebview)
  "$1" -c 'import gi
try:
    gi.require_version("WebKit2", "4.1")
except ValueError:
    gi.require_version("WebKit2", "4.0")
from gi.repository import WebKit2' 2>/dev/null
}

# -- Interface language --------------------------------------------------------
language_code() {        # "fr", "FR" or "Français" -> fr ; nothing if unknown
  local t i
  t="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  [[ -z "$t" ]] && return 1
  for ((i = 0; i < ${#LANG_CODES[@]}; i++)); do
    if [[ "$t" == "${LANG_CODES[$i]}" || "$t" == "$(printf '%s' "${LANG_NAMES[$i]}" | tr '[:upper:]' '[:lower:]')" ]]; then
      echo "${LANG_CODES[$i]}"; return 0
    fi
  done
  return 1
}
language_name() {
  local i
  for ((i = 0; i < ${#LANG_CODES[@]}; i++)); do [[ "$1" == "${LANG_CODES[$i]}" ]] && echo "${LANG_NAMES[$i]}"; done
}
offline_voice() {        # interface language -> the voice whose offline version is prepared
  local i
  for ((i = 0; i < ${#LANG_CODES[@]}; i++)); do [[ "$1" == "${LANG_CODES[$i]}" ]] && echo "${OFFLINE_VOICES[$i]}"; done
}
any_python() {           # any working Python 3 (only to read / write the settings file)
  local c
  find_python && return 0
  for c in python3 python; do
    "$c" -c 'import json, sys; sys.exit(0 if sys.version_info >= (3,) else 1)' >/dev/null 2>&1 && { command -v "$c"; return 0; }
  done
  return 0
}
saved_language() {       # ui_language already in the settings file (re-install), or nothing
  [[ -f "$SETTINGS" ]] || return 0
  local py; py="$(any_python)"
  if [[ -n "$py" ]]; then
    "$py" - "$SETTINGS" <<'EOF' 2>/dev/null
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8-sig") as f:
        d = json.load(f)
    v = d.get("ui_language") if isinstance(d, dict) else None
    if isinstance(v, str):
        print(v)
except Exception:
    pass
EOF
  else
    sed -n 's/.*"ui_language"[[:space:]]*:[[:space:]]*"\([A-Za-z]*\)".*/\1/p' "$SETTINGS" | head -n 1
  fi
}
offline_ready() {        # offline_ready voice: engine + the Piper voice of that language already downloaded (as offline.ready())
  [[ -x "$OFFLINE_DIR/piper/piper" ]] || return 1
  local py; py="$(any_python)"; [[ -z "$py" ]] && return 1
  "$py" - "$ROOT/ui/piper_voices.json" "$OFFLINE_DIR/voices" "$1" <<'EOF' 2>/dev/null
import json, os, sys
with open(sys.argv[1], encoding="utf-8") as f:
    table = json.load(f)
code = "-".join(sys.argv[3].split("-")[:-1])
entry = table.get(code) or table.get("-".join(code.split("-")[:2])) or {}
v = entry.get("female")
model = os.path.join(sys.argv[2], v["key"] + ".onnx") if v else ""
sys.exit(0 if v and os.path.exists(model) and os.path.exists(model + ".json") else 1)
EOF
}
save_language() {        # merge "ui_language" into the settings file, every other key is kept
  local py; py="${PY:-}"; [[ -z "$py" ]] && py="$(any_python)"
  [[ -z "$py" ]] && return 1
  "$py" - "$SETTINGS" "$1" <<'EOF'
import json, os, shutil, sys
path, code = sys.argv[1], sys.argv[2]
data = {}
src = path if os.path.exists(path) else os.path.join(os.path.dirname(path), "reglages.json")  # the app migrates the old file
if os.path.exists(src):
    try:
        with open(src, encoding="utf-8-sig") as f:
            data = json.load(f)
    except Exception:
        data = None
    if not isinstance(data, dict):
        if src == path:
            shutil.copyfile(path, path + ".bak")
            print("       The settings file was not valid JSON: a copy was kept as " + path + ".bak")
        data = {}
data["ui_language"] = code
os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False)
os.replace(tmp, path)
EOF
}
ask_language() {         # ask_language default
  local r c i line
  printf '\n  Languages available for the app:\n' >/dev/tty
  for ((i = 0; i < ${#LANG_CODES[@]}; i += 2)); do
    line="$(printf '    %s  %s' "${LANG_CODES[$i]}" "${LANG_NAMES[$i]}")"
    # pad by characters, not bytes (non-ASCII names)
    while (( ${#line} < 26 )); do line="$line "; done
    (( i + 1 < ${#LANG_CODES[@]} )) && line="$line${LANG_CODES[$((i + 1))]}  ${LANG_NAMES[$((i + 1))]}"
    printf '%s\n' "$line" >/dev/tty
  done
  while true; do
    read -r -p "   ?   Language of the app? [$1] " r </dev/tty
    [[ -z "${r// /}" ]] && { echo "$1"; return; }
    if c="$(language_code "$r")"; then echo "$c"; return; fi
    printf '       Unknown language: %s. Type one of the codes above, for example en.\n' "$r" >/dev/tty
  done
}

# -- Uninstall -----------------------------------------------------------------
if (( UNINSTALL )); then
  printf '\n  UNINSTALLING AUDIO\n'
  if [[ "$SYS" == mac ]]; then
    rm -rf "$APP" && ok "App removed: $APP"
    [[ -L "$DESKTOP/audio.app" ]] && rm -f "$DESKTOP/audio.app" && ok "Desktop shortcut removed."
  else
    rm -f "$MENU" && ok "Applications menu: removed."
    rm -f "$DESKTOP/audio.desktop" && ok "Desktop shortcut removed."
  fi
  # offline voices: app data downloaded by the app, not files created by the user
  KEEP_OFFLINE=0
  if [[ -d "$OFFLINE_DIR" ]]; then
    if confirm "Also remove the offline voices ($(du -sh "$OFFLINE_DIR" 2>/dev/null | cut -f1) in $OFFLINE_DIR)?" y; then
      rm -rf "$OFFLINE_DIR" && ok "Offline voices removed: $OFFLINE_DIR"
      rmdir "$(dirname "$OFFLINE_DIR")" 2>/dev/null
    else
      KEEP_OFFLINE=1; info "Offline voices kept: $OFFLINE_DIR"
    fi
  fi
  if (( KEEP_OFFLINE )) && [[ "$OFFLINE_DIR" == "$DEST/"* ]]; then
    # the voices live inside the app folder: remove everything else
    find "$DEST" -mindepth 1 -maxdepth 1 ! -name offline -exec rm -rf {} + && ok "App files removed from $DEST (offline voices kept)"
  else
    rm -rf "$DEST" && ok "Folder removed: $DEST"
  fi
  info "Your files (Music/Audio) and your settings are kept."
  echo; exit 0
fi

# -- Install -------------------------------------------------------------------
printf '\n  INSTALLING AUDIO\n  System: %s\n  Folder: %s\n' "$SYS" "$DEST"

# First question: the interface language. Default: the one already saved (re-install), otherwise English.
SAVED_LANG="$(language_code "$(saved_language)" || true)"
DEFAULT_LANG="${SAVED_LANG:-${LANG_CODES[0]}}"
UI_LANG=""
if [[ -n "$LANGUAGE" ]]; then
  UI_LANG="$(language_code "$LANGUAGE" || true)"
  [[ -z "$UI_LANG" ]] && warn "Unknown language '$LANGUAGE' (codes: ${LANG_CODES[*]})."
fi
if [[ -z "$UI_LANG" ]]; then
  if (( YES )); then UI_LANG="$DEFAULT_LANG"; else UI_LANG="$(ask_language "$DEFAULT_LANG")"; fi
fi
LANG_LABEL="$UI_LANG ($(language_name "$UI_LANG"))"
OFFLINE_VOICE="$(offline_voice "$UI_LANG")"

# Offered components (optional and comfort): a single "install everything?" question
if [[ "$SYS" == mac ]]; then ON_DESKTOP="$DESKTOP/audio.app"; else ON_DESKTOP="$DESKTOP/audio.desktop"; fi
OFFERED_KEY=(); OFFERED_NAME=()
offer() { bash -c "$3" >/dev/null 2>&1 && return; OFFERED_KEY+=("$1"); OFFERED_NAME+=("$2"); }
offer ffmpeg "ffmpeg: to create MP4 videos" 'command -v ffmpeg'
offline_ready "$OFFLINE_VOICE" ||
  offer offline "Offline voices (Piper): voices that work without internet, ~85 MB for the engine + one voice" false
offer desktop "Desktop shortcut: start audio with a double-click" "[ -e \"$ON_DESKTOP\" ]"
CHOICE=" "
if (( ${#OFFERED_KEY[@]} > 0 )); then
  take=$ALL
  if (( ! ALL && ! YES )); then
    printf '\n  Offered components:\n'
    for ((i = 0; i < ${#OFFERED_NAME[@]}; i++)); do printf '    - %s\n' "${OFFERED_NAME[$i]}"; done
    confirm "Install everything (recommended)?" y && take=1
  fi
  for ((i = 0; i < ${#OFFERED_KEY[@]}; i++)); do
    if (( take || YES )) || confirm "Install ${OFFERED_NAME[$i]%%:*}?" y; then CHOICE="$CHOICE${OFFERED_KEY[$i]} "; fi
  done
fi
chosen() { [[ "$CHOICE" == *" $1 "* ]]; }

step "1/7  System tools"
PY="$(find_python)"
if [[ -n "$PY" ]]; then ok "Python 3.10+: already installed ($PY), left as is."
else
  info "Python 3.10+ is missing: installing it..."
  install_packages "python@3.12" "python3 python3-venv" "python3" "python"
  hash -r; PY="$(find_python)"
  if [[ -n "$PY" ]]; then ok "Python: installed ($PY)."
  else warn "Python 3.10+ could not be installed: install it by hand (https://www.python.org/downloads/) then run sh installer.cmd again"; fi
fi
if [[ -n "$PY" && "$SYS" != mac ]]; then
  if "$PY" -m venv --help >/dev/null 2>&1 && "$PY" -c 'import ensurepip' 2>/dev/null; then ok "Python environments (venv): already there."
  else info "The venv module is missing: installing it..."; install_packages "" "python3-venv" "" ""
  fi
  if display_engine_present "$PY"; then ok "Display engine (GTK + WebKit): already installed."
  else
    info "Display engine (GTK + WebKit): installing it..."
    install_packages "" "python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-webkit2-4.1" \
                     "python3-gobject gtk3 webkit2gtk4.1" "python-gobject gtk3 webkit2gtk-4.1"
    if display_engine_present "$PY"; then ok "Display engine: installed."
    else warn "The display engine (GTK + WebKit2) is missing: install the python3-gi and WebKit2GTK packages of your distribution."; fi
  fi
fi

step "2/7  ffmpeg (optional: to create MP4 videos)"
if command -v ffmpeg >/dev/null; then ok "ffmpeg: already installed, left as is."
elif chosen ffmpeg; then
  install_packages "ffmpeg" "ffmpeg" "ffmpeg-free" "ffmpeg"; hash -r
  command -v ffmpeg >/dev/null && ok "ffmpeg: installed." || warn "ffmpeg could not be installed: MP3 works without it; install it later for MP4."
else info "ffmpeg skipped: MP3 works, the MP4 button will explain what to do."; fi

step "3/7  The app"
if [[ -z "$PY" ]]; then warn "App not installed: Python is missing."
else
  mkdir -p "$DEST"
  for f in "${FILES[@]}"; do cp "$ROOT/$f" "$DEST/$f"; done
  rm -rf "$DEST/ui"; cp -R "$ROOT/ui" "$DEST/ui"
  ok "Files copied to $DEST"
  if [[ ! -x "$DEST/venv/bin/python" ]]; then
    info "Python environment..."
    # Linux: the window needs the system's gi module, hence --system-site-packages
    if [[ "$SYS" == mac ]]; then "$PY" -m venv "$DEST/venv"; else "$PY" -m venv --system-site-packages "$DEST/venv"; fi
  fi
  if cmp -s "$DEST/requirements.txt" "$DEST/venv/.requirements" 2>/dev/null; then ok "Libraries: up to date."
  else
    info "Libraries (edge-tts, pywebview, numpy, lameenc)..."
    if "$DEST/venv/bin/python" -m pip install --quiet --disable-pip-version-check -r "$DEST/requirements.txt"; then
      cp "$DEST/requirements.txt" "$DEST/venv/.requirements"; ok "Libraries installed."
    else warn "The libraries could not be installed (see above)."; fi
  fi
  cat > "$DEST/audio.sh" <<EOF
#!/usr/bin/env bash
exec "$DEST/venv/bin/python" "$DEST/audio.py" "\$@"
EOF
  chmod +x "$DEST/audio.sh"
fi

step "4/7  Interface language"
if [[ -n "$SAVED_LANG" && "$SAVED_LANG" == "$UI_LANG" ]]; then ok "Interface language: $LANG_LABEL, already set."
elif save_language "$UI_LANG"; then ok "Interface language: $LANG_LABEL, saved in $SETTINGS"
else warn "The interface language could not be saved in $SETTINGS: choose it in the app."; fi

step "5/7  Offline voices (optional: voices that work without internet)"
if offline_ready "$OFFLINE_VOICE"; then ok "Offline voice for $OFFLINE_VOICE already downloaded, left as is."
elif chosen offline; then
  if [[ ! -x "$DEST/venv/bin/python" || ! -f "$DEST/offline.py" ]]; then warn "Offline voices not downloaded: the app is not installed."
  elif ! grep -q -e '--prepare-offline' "$DEST/audio.py"; then warn "This version of the app has no offline voices: they will come with the next version."
  else
    info "Downloading the offline engine and the voice for $OFFLINE_VOICE (~85 MB, a few minutes)..."
    # the app downloads the engine and the voice, then exits (0 = ready)
    if (cd "$DEST" && "$DEST/venv/bin/python" "$DEST/audio.py" --prepare-offline "$OFFLINE_VOICE" female); then
      ok "Offline voice ready: $OFFLINE_DIR"
    else warn "The offline voice could not be downloaded: the app will download it on its own after a creation with internet."; fi
  fi
else info "Offline voices skipped: after each creation with internet, the app downloads the voice of that language on its own."; fi

step "6/7  Shortcuts"
if [[ -x "$DEST/audio.sh" ]]; then
  if [[ "$SYS" == mac ]]; then
    # a real application in ~/Applications, with its icon
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    cat > "$APP/Contents/MacOS/audio" <<EOF
#!/usr/bin/env bash
exec "$DEST/audio.sh"
EOF
    chmod +x "$APP/Contents/MacOS/audio"
    cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>audio</string>
  <key>CFBundleDisplayName</key><string>audio</string>
  <key>CFBundleIdentifier</key><string>local.audio.text-to-mp3</string>
  <key>CFBundleExecutable</key><string>audio</string>
  <key>CFBundleIconFile</key><string>icone</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
    if command -v iconutil >/dev/null && command -v sips >/dev/null; then
      iconset="$(mktemp -d)/icone.iconset"; mkdir -p "$iconset"
      for t in 16 32 128 256; do
        sips -z $t $t "$DEST/ui/icone.png" --out "$iconset/icon_${t}x${t}.png" >/dev/null 2>&1
        sips -z $((t*2)) $((t*2)) "$DEST/ui/icone.png" --out "$iconset/icon_${t}x${t}@2x.png" >/dev/null 2>&1
      done
      iconutil -c icns "$iconset" -o "$APP/Contents/Resources/icone.icns" 2>/dev/null
    fi
    touch "$APP"
    ok "App: $APP (also in Launchpad)"
    if [[ -e "$ON_DESKTOP" ]] || chosen desktop; then
      ln -sfn "$APP" "$DESKTOP/audio.app" && ok "Desktop: $DESKTOP/audio.app"
    fi
  else
    mkdir -p "$(dirname "$MENU")"
    cat > "$MENU" <<EOF
[Desktop Entry]
Type=Application
Name=audio
Comment=Text to MP3 or to MP4 video, in 142 languages
Exec="$DEST/audio.sh"
Icon=$DEST/ui/icone.png
Terminal=false
Categories=AudioVideo;Audio;Utility;
EOF
    chmod +x "$MENU"
    ok "Applications menu: audio."
    if [[ -e "$ON_DESKTOP" ]] || chosen desktop; then
      mkdir -p "$DESKTOP"
      cp "$MENU" "$DESKTOP/audio.desktop"; chmod +x "$DESKTOP/audio.desktop"
      # GNOME: without this mark, the shortcut opens as a text file
      command -v gio >/dev/null && gio set "$DESKTOP/audio.desktop" metadata::trusted true 2>/dev/null
      ok "Desktop: $DESKTOP/audio.desktop"
    fi
  fi
else
  warn "No shortcut: the app is not installed."
fi

step "7/7  Test"
if [[ -x "$DEST/venv/bin/python" ]]; then
  if (cd "$DEST" && "$DEST/venv/bin/python" -c 'import edge_tts, numpy, webview, lameenc, moteur, video, offline' 2>/dev/null); then ok "The libraries load."
  else warn "The libraries do not load: run sh installer.cmd again"; fi
fi

echo
if (( ${#SUMMARY[@]} == 0 )); then printf '  %sAll set.%s\n' "$c_green" "$c_end"
else printf '  %sDone, with these points to check:%s\n' "$c_yellow" "$c_end"; for b in "${SUMMARY[@]}"; do printf '   - %s\n' "$b"; done; fi
printf '  Interface language: %s\n' "$LANG_LABEL"
printf '  Uninstall later: sh installer.cmd --uninstall\n'
if [[ -x "$DEST/audio.sh" ]] && (( ! YES )) && confirm "Start audio now?" y; then
  nohup "$DEST/audio.sh" >/dev/null 2>&1 &
fi
echo
