#!/bin/zsh
# Sets up Earshot on this Mac. Safe to run again: each step is skipped once it's done.
#
#   ./install.sh          set everything up
#   ./install.sh --dry    say what it would do, change nothing
#
# It does every step a script can. Two things need your password, so it stops and says what to run:
# Apple's developer tools and Homebrew. The macOS permissions and the review's sign-in are yours to give,
# and it lists them at the end. Claude can run this for you: see SETUP.md.
#
# Exit codes: 0 done · 10 needs Apple's developer tools · 11 needs Homebrew · 12 this Mac can't run it

HERE=${0:A:h}
DRY=0; [[ "$1" == "--dry" ]] && DRY=1
cd "$HERE" || exit 1

say_step() { print -P "%B==>%b $1"; }
run() { if (( DRY )); then print "    would run: $*"; else "$@"; fi }

# ---- this Mac
say_step "Checking this Mac"
if [[ "$(uname -m)" != "arm64" ]]; then
  print "Earshot needs a Mac with Apple Silicon (M1 or later). This one is $(uname -m)."; exit 12
fi
major=$(sw_vers -productVersion | cut -d. -f1)
if (( major < 15 )); then   # the call recorder captures the mic through ScreenCaptureKit, new in macOS 15
  print "Earshot needs macOS 15 or later. This Mac has $(sw_vers -productVersion)."; exit 12
fi
print "    Apple Silicon, macOS $(sw_vers -productVersion). Good."

# ---- Apple's developer tools (for swiftc and git)
say_step "Apple's developer tools"
if ! xcode-select -p >/dev/null 2>&1; then
  print "    Not installed. Run this, click Install in the window that opens, then run ./install.sh again:"
  print "        xcode-select --install"
  exit 10
fi
print "    Installed."

# ---- Homebrew and the tools it brings
say_step "Homebrew"
BREW=$(command -v brew || ls /opt/homebrew/bin/brew 2>/dev/null)
if [[ -z "$BREW" ]]; then
  print "    Not installed. It asks for your Mac password, so run this in Terminal, then run ./install.sh again:"
  print '        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
  exit 11
fi
print "    Installed."

say_step "Whisper, ffmpeg, Python and Hammerspoon"
for pkg in whisper-cpp ffmpeg python@3.13; do
  if "$BREW" list --formula "$pkg" >/dev/null 2>&1; then print "    $pkg: installed."
  else run "$BREW" install "$pkg" || exit 1; fi
done
if [[ -d /Applications/Hammerspoon.app ]]; then print "    Hammerspoon: installed."
else run "$BREW" install --cask hammerspoon || exit 1; fi

# ---- Python
say_step "Python helpers"
# The scripts need Python 3.12 or later. The one that comes with macOS is 3.9, so Homebrew's is used.
PY="$("$BREW" --prefix)/opt/python@3.13/bin/python3.13"
if [[ -x .venv/bin/python ]] && .venv/bin/python -c "import sys, numpy; assert sys.version_info >= (3, 12)" 2>/dev/null
then print "    Ready."
else
  run rm -rf .venv
  run "$PY" -m venv .venv || exit 1
  run .venv/bin/pip install --quiet numpy || exit 1
fi

# ---- the three small helpers
say_step "Building the recorder, the call capture and Meeting Prep"
build() {   # source, output
  if [[ -x "$2" && "$2" -nt "$1" ]]; then print "    ${2:t}: built."
  else run swiftc -O "$1" -o "$2" || exit 1; fi
}
build dictrec/dictrec.swift dictrec/dictrec
build meetcap/meetcap.swift meetcap/meetcap
APP="calcheck/Meeting Prep.app"
run mkdir -p "$APP/Contents/MacOS"
run cp calcheck/Info.plist "$APP/Contents/Info.plist"
build calcheck/calcheck.swift "$APP/Contents/MacOS/calcheck"
run codesign --force -s - "$APP" 2>/dev/null

# ---- models
say_step "Speech models (about 575 MB, once)"
fetch() {   # file, url
  if [[ -s "models/$1" ]]; then print "    $1: here."
  else run curl -fL --progress-bar -o "models/$1.part" "$2" && run mv "models/$1.part" "models/$1" || exit 1; fi
}
fetch ggml-large-v3-turbo-q5_0.bin https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin
fetch ggml-silero-v5.1.2.bin https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v5.1.2.bin
if [[ -s models/warm.wav ]]; then print "    warm.wav: here."
else
  run say -o "$TMPDIR/earshot-warm.aiff" "Testing one two three."
  run /opt/homebrew/bin/ffmpeg -loglevel error -y -i "$TMPDIR/earshot-warm.aiff" -ar 16000 -ac 1 models/warm.wav || exit 1
fi

# ---- your meetings folder
MEET=$(/usr/bin/python3 -c "import json,os;print(os.path.expanduser(json.load(open('settings.json')).get('meetings_folder','~/Earshot Meetings')))")
say_step "Meetings folder: $MEET"
[[ -d "$MEET" ]] && print "    Here." || run mkdir -p "$MEET"

# ---- Hammerspoon
say_step "Loading Earshot in Hammerspoon"
INIT=~/.hammerspoon/init.lua
# Any line that already loads Earshot counts, however its path is written (~, os.getenv("HOME") or in full),
# so an older setup is never loaded twice.
FOUND=$(grep -nE '^[^-]*dofile\(.*(dictation|meetings)\.lua' "$INIT" 2>/dev/null | head -1)
if [[ -n "$FOUND" ]]; then
  if grep -qF "$HERE/dictation.lua" "$INIT" || [[ "$HERE" == "$HOME/earshot" && "$FOUND" == *'"/earshot/'* ]]; then
    print "    Already in $INIT."
  else
    print "    $INIT already loads Earshot from somewhere else (line ${FOUND%%:*}):"
    print "        ${FOUND#*:}"
    print "    Left as is, so it isn't loaded twice. To use this copy instead, change that line to $HERE."
  fi
else
  run mkdir -p ~/.hammerspoon
  [[ -f "$INIT" && ! -f "$INIT.before-earshot" ]] && run cp "$INIT" "$INIT.before-earshot"   # the first backup is kept
  if (( DRY )); then print "    would add Earshot's lines to $INIT"
  else
    cat >> "$INIT" <<EOF

-- Earshot (added by install.sh)
require("hs.ipc")
hs.autoLaunch(true)
dictation = dofile([==[$HERE/dictation.lua]==])
meetings  = dofile([==[$HERE/meetings.lua]==])
EOF
    print "    Added to $INIT."
    [[ -f "$INIT.before-earshot" ]] && print "    Your old one is saved as init.lua.before-earshot."
  fi
fi
if [[ -z "$EARSHOT_TEST" ]]; then          # set only when testing the installer
  if pgrep -xq Hammerspoon; then run killall Hammerspoon; sleep 1; fi
  run open -a Hammerspoon
fi

# ---- what's left
CLAUDE_CLI=$(command -v claude || ls ~/.local/bin/claude 2>/dev/null)
print
say_step "Done. What's left is yours to click:"
print "  1. Accessibility: System Settings › Privacy & Security › Accessibility › turn on Hammerspoon."
print "     (Hammerspoon asks on first launch. This is what lets Fn work and text paste.)"
print "  2. Microphone: allow it the first time you hold Fn and talk."
print "  3. Screen & System Audio Recording: same place, turn on Hammerspoon. This records the other side of calls."
print "  4. Calendars and Reminders: allow them when asked, on your first call prep and first follow-ups."
if [[ -n "$CLAUDE_CLI" ]]; then
  print "  5. The call review's sign-in, once, in Terminal (not inside Claude, so the token stays private):"
  print "        cd \"$HERE\" && ./save-review-token.sh"
else
  print "  5. For call reviews and follow-ups, install Claude Code (https://claude.com/claude-code), then run"
  print "     ./save-review-token.sh in Terminal. Without it you still get dictation, transcripts and scorecards."
fi
print
print "Then try it: click into any text box, hold Fn, say something, and let go."
