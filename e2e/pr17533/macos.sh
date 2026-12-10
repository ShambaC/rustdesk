#!/bin/bash
# PR 17533 e2e on a macOS controller. The peer is a `--server` of the same build on the same runner,
# reached by direct IP access under three host names, so each address is a different peer.
set -u
APP=$1; OUT=$2; VARIANT=$3
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
BIN="$APP/Contents/MacOS/RustDesk"
C="$HOME/Library/Preferences/com.carriez.RustDesk"
UI_PID=

ts() { python3 -c 'import datetime; print(datetime.datetime.now(datetime.timezone.utc).strftime("%H:%M:%S.%f")[:-3])'; }
log() { echo "$(ts) $*" | tee -a "$OUT/timeline.txt"; }
shot() { screencapture -x "$OUT/$1.png" 2>/dev/null || log "   (screencapture failed)"; }
masked() { sed -e "s#$APP#RustDesk.app#g" -e 's/--password [^ ]*/--password ***/'; }
wins() {
  log "-- windows of RustDesk processes ($1)"
  osascript "$HERE/windows.applescript" 2>&1 | while IFS= read -r l; do [ -n "$l" ] && log "   $l"; done
  for p in $(pgrep -f "$BIN"); do log "   process $p: $(ps -o command= -p "$p" | masked)"; done
}
rec() {
  log "-- records ($1)"
  grep -h wm_RemoteDesktop "$C/RustDesk_local.toml" 2>/dev/null | while IFS= read -r l; do log "   global: $l"; done
  for f in "$C"/peers/*.toml; do
    [ -e "$f" ] || continue
    id=$(basename "$f" .toml)
    case $id in base64_*) id=$(printf '%s' "${id#base64_}" | base64 -D) ;; esac
    l=$(grep wm_RemoteDesktop "$f" || echo '(no wm_RemoteDesktop)')
    log "   peer $id: $l"
  done
}
connect() {
  log "== connect $1"
  "$BIN" --connect "$1" --password "$PW" >> "$OUT/controller-stdout.log" 2>&1 &
  [ -n "$UI_PID" ] || UI_PID=$!
}
killui() {
  for p in $(pgrep -f "$BIN"); do
    case "$(ps -o command= -p "$p")" in *--server*|*--cm*) ;; *) kill -9 "$p" ;; esac
  done
  UI_PID=
  sleep 3
  log "== killed the controller"
}
local_cfg() {
  printf "[options]\nenable-check-update = 'N'\nenable-open-new-connections-in-tabs = 'Y'\n\n[ui_flutter]\nwm_RemoteDesktop = '%s'\n" "$1" > "$C/RustDesk_local.toml"
}

log "variant: $VARIANT"
log "macOS $(sw_vers -productVersion); $(csrutil status 2>&1)"
log "screen: $(system_profiler SPDisplaysDataType 2>/dev/null | grep -i 'resolution' | head -1 | tr -s ' ')"
PW=$(openssl rand -hex 8)
echo "::add-mask::$PW"
rm -rf "$C"; mkdir -p "$C"
printf "password = '%s'\n" "$PW" > "$C/RustDesk.toml"
printf "[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\ndirect-server = 'Y'\n" > "$C/RustDesk2.toml"
printf '\n127.0.0.1 peer-a.test\n127.0.0.1 peer-b.test\n127.0.0.1 peer-c.test\n' | sudo tee -a /etc/hosts >/dev/null

# Best effort: let the peer capture the screen without a prompt. The test only needs the session window.
now=$(date +%s)
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" \
  "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, csreq, policy_id, indirect_object_identifier_type, indirect_object_identifier, indirect_object_code_identity, flags, last_modified) VALUES ('kTCCServiceScreenCapture', 'com.carriez.flutterHbb', 0, 2, 4, 1, NULL, NULL, 0, 'UNUSED', NULL, 0, $now);" 2>&1 | while IFS= read -r l; do log "   tcc: $l"; done

# Part 1: the record was saved while the window was fullscreen (the PR's own scenario).
local_cfg '{"width":900.0,"height":600.0,"offsetWidth":0.0,"offsetHeight":30.0,"isMaximized":false,"isFullscreen":true}'
"$BIN" --server >> "$OUT/server-stdout.log" 2>&1 &
for i in $(seq 60); do lsof -nP -iTCP:21118 -sTCP:LISTEN >/dev/null 2>&1 && break; sleep 1; done
log "peer listening on 21118: $(lsof -nP -iTCP:21118 -sTCP:LISTEN 2>/dev/null | tail -n +2 | wc -l | tr -d ' ') socket(s)"
rec 'before the first session'

connect peer-a.test:21118
sleep 20
wins 'fullscreen round 1: peer-a'
shot fs1-peer-a
rec 'fullscreen round 1: after the save'
killui

connect peer-a.test:21118
sleep 20
wins 'fullscreen round 2: peer-a reopened'
shot fs2-peer-a
rec 'fullscreen round 2: peer-a reopened'
connect peer-b.test:21118
sleep 15
wins 'fullscreen round 2: peer-b opened as a tab'
shot fs2-peer-b-tab
rec 'fullscreen round 2: after peer-b'
killui

# Part 2: the record was saved while the window was zoomed (maximized). macOS restores the frame of
# such a record before it zooms the window, and un-zooming returns to that frame.
rm -rf "$C/peers"
local_cfg '{"width":900.0,"height":600.0,"offsetWidth":0.0,"offsetHeight":30.0,"isMaximized":true,"isFullscreen":false}'
rec 'before the zoom rounds'

connect peer-c.test:21118
sleep 20
wins 'zoom round 1: peer-c'
shot max1-peer-c
rec 'zoom round 1: after the save'
killui

connect peer-c.test:21118
sleep 20
wins 'zoom round 2: peer-c reopened'
shot max2-peer-c
rec 'zoom round 2: peer-c reopened'
log "== un-zoom: $(osascript "$HERE/unzoom.applescript" "$UI_PID" 2>&1)"
sleep 5
wins 'zoom round 2: after un-zoom'
shot max2-peer-c-unzoomed
rec 'zoom round 2: after un-zoom'
killui

pkill -9 -f "$BIN"
sleep 2
cp -R "$HOME/Library/Logs/RustDesk" "$OUT/rustdesk-log" 2>/dev/null || true
log done
