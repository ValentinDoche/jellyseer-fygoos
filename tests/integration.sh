#!/bin/bash
# Integration test: install and run the built package the way FygoOS does,
# then check the socket, the localhost port, External access and the desktop
# entry. Used by the release workflow; also runs in WSL.
#   tests/integration.sh [package.fpk]
set -u
APP=seerr PREFIX=/app/seerr PORT=15055 SHARE=Seerr OK="200|307" # 307: Seerr setup redirect
PKG="${1:-dist/seerr.fpk}"
BUSY=$((PORT + 2)) # a port taken by another program
W="$(mktemp -d)" && [ -n "$W" ] || exit 1
fails=0 other=""

# In GitHub Actions, also show the failure on the run's page.
note() { [ -z "${GITHUB_ACTIONS:-}" ] || echo "::error::$(echo "$1" | head -c 3000 | sed 's/%/%25/g' | sed ':a;N;$!ba;s/\n/%0A/g')"; }
check() { # name, expected (regex), actual
  if [[ "$3" =~ ^($2)$ ]]; then echo "ok   $1 ($3)"; else echo "FAIL $1: got '$3', want '$2'"; fails=$((fails + 1)); note "FAIL $1: got '$3', want '$2'"; fi
}
code() { curl -s -m 5 -o /dev/null -w '%{http_code}' "$@"; }
sock() { code --unix-socket "$W/app/app.sock" "$@"; }
# The HTTP code, once it is the expected one, or the last one after 30 s (the
# gateway reads its settings again every 5 s).
wait_code() { # expected (regex), code or sock, URL
  local c end=$((SECONDS + 30))
  while c="$("$2" "$3")"; [[ ! "$c" =~ ^($1)$ ]] && [ "$SECONDS" -lt "$end" ]; do sleep 0.2; done
  echo "$c"
}
dump() { echo "--- error file"; cat "$W/err" 2>/dev/null; echo "--- logs"; tail -n 30 "$W"/var/*.log "$W"/var/*.out 2>/dev/null; }
# PIDs of the programs that run from the test folder, PID files or not.
running() {
  local e
  for e in /proc/[0-9]*/exe; do
    [[ "$(readlink "$e" 2>/dev/null)" == "$(readlink -f -- "$W")"/app/* ]] && e="${e#/proc/}" && echo "${e%/exe}"
  done
}
cleanup() {
  local pid
  other_stop
  bash "$W/pkg/cmd/main" stop >/dev/null 2>&1
  for pid in $(running); do kill -KILL "$pid" 2>/dev/null; done
  rm -rf "$W"
}
trap cleanup EXIT
# Another program that listens on a port: Node.js under another path, so that the
# scripts do not take it for Seerr.
other_start() { # port
  ln -f "$bin" "$W/other"
  "$W/other" -e 'require("net").createServer(c => c.destroy()).listen(+process.argv[1], "127.0.0.1")' "$1" 2>/dev/null &
  other=$!
  for _ in {1..50}; do [ "$(listening "$1")" = yes ] && break; sleep 0.2; done
  check "another program listens on $1" "yes yes" "$(alive "$other") $(listening "$1")"
}
other_stop() { [ -z "$other" ] || { kill "$other"; wait "$other"; other=""; } 2>/dev/null; }

mkdir -p "$W/pkg" "$W/app" "$W/var"
tar -xzf "$PKG" -C "$W/pkg" && tar -xzf "$W/pkg/app.tgz" -C "$W/app" || { echo "FAIL cannot extract $PKG"; exit 1; }
export TRIM_APPDEST="$W/app" TRIM_PKGVAR="$W/var" TRIM_TEMP_LOGFILE="$W/err" TRIM_APPNAME="$APP"
if [ -n "$SHARE" ]; then
  mkdir -p "$W/share/$SHARE"
  export TRIM_DATA_SHARE_PATHS="$W/share/$SHARE"
fi
lan="$(hostname -I | awk '{print $1}')"
cmd() { bash "$W/pkg/cmd/$1" "${@:2}" >/dev/null 2>&1; echo $?; }
alive() { kill -0 "$1" 2>/dev/null && echo yes || echo no; }
saved() { tr '\n' ' ' < "$W/var/settings"; }
entry() { grep -oE '"(type|port)": "[^"]*"' "$W/app/ui/config" | tr -d '"' | tr '\n' ' '; }
listening() { ss -Hltn "( sport = :$1 )" | grep -q . && echo yes || echo no; }

check "no CRLF in cmd/*" 0 "$(grep -l $'\r' "$W"/pkg/cmd/* | wc -l)"
check "cmd/main is executable" yes "$([ -x "$W/pkg/cmd/main" ] && echo yes || echo no)"

cp "$W/app/ui/config" "$W/entry.package"
check install_callback 0 "$(wizard_port=$PORT wizard_port_access=false cmd install_callback)"
# --- Start and stop, with a fake program in place of Seerr's Node.js.
bin="$(. "$W/pkg/cmd/common"; seerr_bin)"
mv "$bin" "$W/node.real"
# Alive but never listening: a copy of bash that takes the place of the script,
# so that /proc/<pid>/exe is the path of Seerr's Node.js. Not a copy of sleep: a
# multi-call coreutils picks the tool from the file name.
cat > "$W/node.slow" <<'SH'
#!/bin/bash
cp "$BASH" "$0.new" && mv -f "$0.new" "$0" && exec "$0" -c 'for _ in {1..300}; do sleep 1; done'
SH
printf '#!/bin/bash\nexit 1\n' > "$W/node.dead"
chmod 755 "$W/node.slow" "$W/node.dead"

cp -p "$W/node.slow" "$bin"
check "slow start" 0 "$(SEERR_START_WAIT=3 cmd main start)"
spid="$(cat "$W/var/seerr.pid")" gpid="$(cat "$W/var/gateway.pid")"
check "slow start: status" 0 "$(cmd main status)"
check "slow start: the gateway answers" 502 "$(sock "http://x$PREFIX/")"
check "slow start: waiting message" 1 "$(curl -s -m 5 --unix-socket "$W/app/app.sock" "http://x$PREFIX/" | grep -c 'Seerr is not answering yet\.')"
check "slow start: stop" 0 "$(cmd main stop)"
check "slow start: both processes stopped" "no no" "$(alive "$spid") $(alive "$gpid")"

# Both binaries replaced while running: stop must find the old processes, start
# must switch to the new binaries.
gw="$(. "$W/pkg/cmd/common"; gateway_bin)"
replace() { cp -p "$1" "$W/new" && mv -f "$W/new" "$2"; } # new binary, its place
replace "$W/node.slow" "$bin"
check "replaced: start the old one" 0 "$(SEERR_START_WAIT=3 cmd main start)"
spid="$(cat "$W/var/seerr.pid")" gpid="$(cat "$W/var/gateway.pid")"
replace "$W/node.slow" "$bin"; replace "$gw" "$gw"
check "replaced: old binary deleted" "$bin \\(deleted\\)" "$(readlink "/proc/$spid/exe")"
check "replaced: status" 0 "$(cmd main status)"
check "replaced: start" 0 "$(SEERR_START_WAIT=3 cmd main start)"
check "replaced: old processes stopped" "no no" "$(alive "$spid") $(alive "$gpid")"
spid="$(cat "$W/var/seerr.pid")" gpid="$(cat "$W/var/gateway.pid")"
check "replaced: new Seerr runs" "$bin" "$(readlink "/proc/$spid/exe")"
check "replaced: new gateway runs" "$gw" "$(readlink "/proc/$gpid/exe")"
check "healthy: start again" 0 "$(cmd main start)"
check "healthy: not restarted" "$spid $gpid" "$(cat "$W/var/seerr.pid") $(cat "$W/var/gateway.pid")"
replace "$W/node.slow" "$bin"; replace "$gw" "$gw"
check "replaced: stop" 0 "$(cmd main stop)"
check "replaced: both processes stopped" "no no" "$(alive "$spid") $(alive "$gpid")"

cp -p "$W/node.dead" "$bin"
check "dead process: start fails" 1 "$(SEERR_START_WAIT=3 cmd main start)"
check "dead process: reason" "Seerr did not start\\..*" "$(cat "$W/err")"
check "dead process: no gateway" no "$([ -e "$W/var/gateway.pid" ] && echo yes || echo no)"
check "dead process: status" 3 "$(cmd main status)"

# Logs: cut at start above 5 MB, never through a symlink nor while running.
big_log() { { head -c 6000000 /dev/zero | tr '\0' x; echo; echo "last line"; } > "$1"; }
size() { stat -c %s "$1"; }
big_log "$W/var/seerr.out"; big_log "$W/var/gateway.log"
check "big logs: start" 1 "$(SEERR_START_WAIT=3 cmd main start)"
check "big logs: last MB kept" "1048576 1048576" "$(size "$W/var/seerr.out") $(size "$W/var/gateway.log")"
check "big logs: end kept" "last line" "$(tail -n 1 "$W/var/seerr.out")"
mkdir "$W/nomktemp" && printf '#!/bin/bash\nexit 1\n' > "$W/nomktemp/mktemp" && chmod 755 "$W/nomktemp/mktemp"
big_log "$W/var/seerr.out"; before="$(size "$W/var/seerr.out")"
check "no temporary file: start" 1 "$(PATH="$W/nomktemp:$PATH" SEERR_START_WAIT=3 cmd main start)"
check "no temporary file: log left alone" "$before" "$(size "$W/var/seerr.out")"
head -c 5000000 /dev/zero > "$W/var/seerr.out"
check "log under 5 MB: start" 1 "$(SEERR_START_WAIT=3 cmd main start)"
check "log under 5 MB: left alone" 5000000 "$(size "$W/var/seerr.out")"
big_log "$W/target"; before="$(size "$W/target")"
ln -sf "$W/target" "$W/var/seerr.out"
check "symlinked log: start" 1 "$(SEERR_START_WAIT=3 cmd main start)"
check "symlinked log: target untouched" "$before" "$(size "$W/target")"
check "symlinked log: link removed" no "$([ -L "$W/var/seerr.out" ] && echo yes || echo no)"
replace "$W/node.slow" "$bin"
check "running: start" 0 "$(SEERR_START_WAIT=3 cmd main start)"
big_log "$W/var/seerr.out"; before="$(size "$W/var/seerr.out")"
check "running: start again" 0 "$(cmd main start)"
check "running: log left alone" "$before" "$(size "$W/var/seerr.out")"
check "running: stop" 0 "$(cmd main stop)"
rm -f "$W/target" "$W/var/seerr.out" "$W/var/gateway.log"

# Shared folder missing: no start, unless Seerr has a database in TRIM_PKGVAR and
# never ran on the share (no marker).
marker="$W/var/data-in-share"
marked() { [ -e "$marker" ] && echo yes || echo no; }
config_dir() { tr '\0' '\n' < "/proc/$(cat "$W/var/seerr.pid")/environ" | sed -n 's/^CONFIG_DIRECTORY=//p'; }
# node.slow turns into bash when it runs: put it back before each start.
no_share() { replace "$W/node.slow" "$bin"; TRIM_DATA_SHARE_PATHS="$W/none/$SHARE" SEERR_START_WAIT=3 cmd main start; }
share_refused() { # name, db and logs folders in TRIM_PKGVAR (default: none)
  check "$1: start refused" 1 "$(no_share)"
  check "$1: reason" 'The Seerr shared folder is missing\. Check that its disk or volume is back and that the folder is still named "Seerr", then start Seerr again\.' "$(cat "$W/err")"
  check "$1: nothing runs" "" "$(running)"
  check "$1: status" 3 "$(cmd main status)"
  check "$1: no data folder created" "${2:-no no}" "$([ -e "$W/var/db" ] && echo yes || echo no) $([ -e "$W/var/logs" ] && echo yes || echo no)"
}
rm -f "$W/err" "$marker" # the starts above were on the share
share_refused "no share"
check "no share: no marker" no "$(marked)"
replace "$W/node.slow" "$bin"
check "share present: start" 0 "$(SEERR_START_WAIT=3 cmd main start)"
check "share present: data in the share" "$W/share/$SHARE" "$(config_dir)"
check "share present: marker written" yes "$(marked)"
# Seerr died, its gateway still runs: the refusal stops it too.
spid="$(cat "$W/var/seerr.pid")" gpid="$(cat "$W/var/gateway.pid")"
kill -KILL "$spid"
for _ in {1..50}; do [ "$(running)" = "$gpid" ] && break; sleep 0.2; done
check "no share, gateway left: only the gateway runs" "$gpid" "$(running)"
rm -f "$W/err"
share_refused "no share, gateway left"
mkdir "$W/var/db" && touch "$W/var/db/db.sqlite3"
rm -f "$W/err"
share_refused "no share, leftover database in TRIM_PKGVAR" "yes no"
ln -sfn "$W/none/marker" "$marker"
rm -f "$W/err"
share_refused "no share, leftover database, marker is a broken symlink" "yes no"
rm -f "$marker"
check "no share, database in TRIM_PKGVAR: start" 0 "$(no_share)"
check "no share, database in TRIM_PKGVAR: status" 0 "$(cmd main status)"
check "no share, database in TRIM_PKGVAR: used" "$W/var" "$(config_dir)"
check "no share, database in TRIM_PKGVAR: the gateway answers" 502 "$(wait_code 502 sock "http://x$PREFIX/")"
check "no share, database in TRIM_PKGVAR: stop" 0 "$(cmd main stop)"
rm -f "$W/var/db/db.sqlite3"
rmdir "$W/var/db" "$W/var/logs"
replace "$W/node.slow" "$bin"
check "share path with a trailing slash: start" 0 "$(TRIM_DATA_SHARE_PATHS="$W/share/$SHARE/" SEERR_START_WAIT=3 cmd main start)"
check "share path with a trailing slash: data in the share" "$W/share/$SHARE" "$(config_dir)"
check "share path with a trailing slash: stop" 0 "$(cmd main stop)"

mv -f "$W/node.real" "$bin"
rm -f "$W/err"
check "port missing from the form" 0 "$(cmd config_callback)"
check "port missing from the form: saved port kept" "$PORT" "$(sed -n 's/^port=//p' "$W/var/settings")"
# --- End of start and stop.

r="$(cmd main start)"; check start 0 "$r"; [ "$r" = 0 ] || { dump; note "$(dump | tail -n 40)"; }
check status 0 "$(cmd main status)"
check "socket answers" "$OK" "$(wait_code "$OK" sock "http://x$PREFIX/")"
check "localhost port answers" "$OK" "$(wait_code "$OK" code "http://127.0.0.1:$PORT$PREFIX/")"
check "LAN blocked" 000 "$(code "http://$lan:$PORT$PREFIX/")"
check "redirect keeps the prefix" "$PREFIX/setup" "$(curl -s -m 5 -o /dev/null -D - --unix-socket "$W/app/app.sock" "http://x$PREFIX/" | tr -d '\r' | sed -n 's/^[Ll]ocation: //p')"
check "setup page" 200 "$(sock "http://x$PREFIX/setup")"
# href="/" alone is Next.js's own preconnect link: it loads nothing.
check "no unprefixed URL in the page" "" "$(curl -s -m 5 --unix-socket "$W/app/app.sock" "http://x$PREFIX/setup" | grep -oE '(src|href)="/[^"]*"' | grep -vE "=\"($PREFIX/[^\"]*|/)\"" | sort -u | tr '\n' ' ')"
asset="$(curl -s -m 5 --unix-socket "$W/app/app.sock" "http://x$PREFIX/setup" | grep -oE "$PREFIX/_next/static/[^\"]*\.js" | head -n 1)"
check "script file" 200 "$(sock "http://x${asset:-/missing}")"
check "logo" 200 "$(sock "http://x$PREFIX/logo_stacked.svg")"
check "API with the prefix" 200 "$(sock "http://x$PREFIX/api/v1/status")"
check "API without the prefix" 200 "$(code "http://127.0.0.1:$PORT/api/v1/status")"
# The only page the service worker opens (click on a notification): relative to sw.js.
sw="$(curl -s -m 5 --unix-socket "$W/app/app.sock" "http://x$PREFIX/sw.js")"
check "notification opens under the prefix" "1 1" "$(grep -c 'openWindow(' <<< "$sw") $(grep -cF "openWindow(notificationData.actionUrl.replace(/^\//, ''))" <<< "$sw")"
location() { curl -s -m 5 -o /dev/null -D - "$@" | tr -d '\r' | sed -n 's/^[Ll]ocation: //p'; }
check "API docs redirect, socket" "$PREFIX/api-docs/" "$(location --unix-socket "$W/app/app.sock" "http://x$PREFIX/api-docs")"
check "API docs redirect, port" "$PREFIX/api-docs/" "$(location "http://127.0.0.1:$PORT$PREFIX/api-docs")"
check "API docs redirect, port without the prefix" "$PREFIX/api-docs/" "$(location "http://127.0.0.1:$PORT/api-docs")"
check "API docs page" 200 "$(sock "http://x$PREFIX/api-docs/")"
check "database in the shared folder" yes "$([ -s "$W/share/$SHARE/db/db.sqlite3" ] && echo yes || echo no)"
check "CSP header" 1 "$(curl -s -m 5 -o /dev/null -D - -H 'Accept: text/html' --unix-socket "$W/app/app.sock" "http://x$PREFIX/" | grep -ci '^content-security-policy:')"
check "desktop entry is a window" 1 "$(grep -c '"type": "iframe"' "$W/app/ui/config")"

check "External access on" 0 "$(wizard_port=$PORT wizard_port_access=true cmd config_callback)"
check "LAN open" "$OK" "$(wait_code "$OK" code "http://$lan:$PORT$PREFIX/")"

check "External access off" 0 "$(wizard_port=$PORT wizard_port_access=false cmd config_callback)"
check "LAN closed again" 000 "$(wait_code 000 code "http://$lan:$PORT$PREFIX/")"
check "localhost port still answers" "$OK" "$(wait_code "$OK" code "http://127.0.0.1:$PORT$PREFIX/")"
# The gateway closes the port before it opens it again: the 000 above may come
# from that gap. Now that the new listener answers, look at the LAN again.
check "LAN still closed" 000 "$(code "http://$lan:$PORT$PREFIX/")"
check "desktop entry still a window" 1 "$(grep -c '"type": "iframe"' "$W/app/ui/config")"

check "port 80 refused" 1 "$(wizard_port=80 cmd config_callback)"
other_start "$BUSY"
before="$(saved)"
refused() { # port, message
  rm -f "$W/err"
  check "port $1 refused" 1 "$(wizard_port=$1 wizard_port_access=true cmd config_callback)"
  check "port $1: reason" "$2" "$(cat "$W/err")"
  check "port $1: settings kept" "$before" "$(saved)"
  check "port $1: desktop entry kept" "type: iframe " "$(entry)"
}
refused "$BUSY" "Port $BUSY is already used on the NAS\\..*"
refused 45055 "Port 45055 is used internally by Seerr\\..*"
other_stop
echo keep > "$W/target"
mv "$W/var/settings" "$W/settings.bak" && ln -s "$W/target" "$W/var/settings"
# A free port: the gateway still listens on $PORT, refused before any write.
check "symlinked settings refused" 1 "$(wizard_port=$((PORT + 1)) cmd config_callback)"
check "symlinked settings: reason" "Cannot write .*" "$(cat "$W/err")"
check "symlinked settings: link not replaced" yes "$([ -L "$W/var/settings" ] && echo yes || echo no)"
rm -f "$W/var/settings" && mv "$W/settings.bak" "$W/var/settings"

# status reads the PID files, which stop deletes: look at the processes and the
# ports themselves. The checks before stop prove that the ones after can fail.
spid="$(cat "$W/var/seerr.pid")" gpid="$(cat "$W/var/gateway.pid")"
check "before stop: both processes run" "yes yes" "$(alive "$spid") $(alive "$gpid")"
check "before stop: both found in the test folder" 2 "$(running | grep -cxE "$spid|$gpid")"
check "before stop: ports 45055 and $PORT taken" "yes yes" "$(listening 45055) $(listening "$PORT")"
check stop 0 "$(cmd main stop)"
check "status after stop" 3 "$(cmd main status)"
check "socket removed" no "$([ -e "$W/app/app.sock" ] && echo yes || echo no)"
check "after stop: both processes stopped" "no no" "$(alive "$spid") $(alive "$gpid")"
check "after stop: nothing else runs" "" "$(running)"
check "after stop: ports 45055 and $PORT free" "no no" "$(listening 45055) $(listening "$PORT")"

r="$(cmd main start)"; check "start after stop" 0 "$r"; [ "$r" = 0 ] || dump
check "start after stop: status" 0 "$(cmd main status)"
check "start after stop: new processes" yes "$([ "$(cat "$W/var/seerr.pid")" != "$spid" ] && [ "$(cat "$W/var/gateway.pid")" != "$gpid" ] && echo yes || echo no)"
check "start after stop: socket answers" "$OK" "$(wait_code "$OK" sock "http://x$PREFIX/")"
check "stop again" 0 "$(cmd main stop)"
check "stop again: nothing runs" "" "$(running)"

# Seerr's internal port taken by another program: no start, and the reason.
other_start 45055
rm -f "$W/err"
check "port 45055 taken: start fails" 1 "$(cmd main start)"
check "port 45055 taken: reason" "Port 45055 is already used and Seerr needs it\\..*" "$(cat "$W/err")"
check "port 45055 taken: nothing started" "" "$(running)"
check "port 45055 taken: status" 3 "$(cmd main status)"
check "port 45055 taken: the other program still runs" yes "$(alive "$other")"
other_stop

# Upgrade from a version that had the "Desktop icon opens" setting: the desktop
# entry stays the one of the package, and the old value goes at the next save.
# FygoOS also runs install_callback, without the form values: not a byte of the
# settings may change.
printf 'port_access=true\nport=%s\nopen_mode=tab\n' "$PORT" > "$W/var/settings"
before="$(saved)"
cp "$W/var/settings" "$W/settings.before"
check "upgrade: install_callback" 0 "$(TRIM_APP_STATUS=UPGRADE cmd install_callback)"
check "upgrade: install_callback leaves the settings untouched" same "$(cmp -s "$W/settings.before" "$W/var/settings" && echo same || echo "changed: $(saved)")"
rm -f "$W/var/settings"
check "upgrade without settings: install_callback" 0 "$(TRIM_APP_STATUS=UPGRADE cmd install_callback)"
check "upgrade without settings: defaults written" "port_access=false port=5055 " "$(saved)"
cp "$W/settings.before" "$W/var/settings"
entry_kept() { cmp -s "$W/entry.package" "$W/app/ui/config" && echo same || echo changed; }
check "upgrade" 0 "$(cmd upgrade_callback)"
check "upgrade: desktop entry of the package" same "$(entry_kept)"
check "upgrade: settings kept" "$before" "$(saved)"
check "save after the upgrade" 0 "$(wizard_port_access=false cmd config_callback)"
check "save after the upgrade: open_mode gone, port kept" "port_access=false port=$PORT " "$(saved)"
check "save after the upgrade: desktop entry of the package" same "$(entry_kept)"

# The user's port taken by another program at start: the window still works, and
# the gateway takes the port once it is free.
other_start "$PORT"
rm -f "$W/var/gateway.log"
check "port $PORT taken: start" 0 "$(cmd main start)"
check "port $PORT taken: socket answers" "$OK" "$(wait_code "$OK" sock "http://x$PREFIX/")"
check "port $PORT taken: logged" 1 "$(grep -c "cannot listen on 127\.0\.0\.1:$PORT: .*address already in use" "$W/var/gateway.log")"
other_stop
check "port $PORT free again: it answers" "$OK" "$(wait_code "$OK" code "http://127.0.0.1:$PORT$PREFIX/")"
check "port $PORT free again: stop" 0 "$(cmd main stop)"

# ---- Uninstall: keep or delete the data ----
# The script only deletes in /vol<n> and /var/apps. The deletions are tested on a
# copy where these two paths are moved into $U: it cannot delete anything
# outside $U, and the shipped script needs no test setting.
U="$(readlink -f -- "$W")/uninstall"
[[ "$W" = /?* && "$U" =~ ^/[A-Za-z0-9._/-]+/uninstall$ ]] || { echo "FAIL unexpected test folder '$U'"; exit 1; }
UVAR="$U/vol1/@appdata/seerr" USHARE="$U/vol1/@appshare/Seerr"
mkdir -p "$U/links" "$U/bad" "$U/vol1/Movies" "$U/vol1/@appcenter/seerr"
cp -r "$W/pkg/cmd" "$U/cmd"
sed -i "s#^    /vol\[0-9\]\*/?\*|/var/apps/?\*/?\*) ;;#    $U/vol[0-9]*/?*|$U/var/apps/?*/?*) ;;#" "$U/cmd/uninstall_callback"
[ "$(grep -cF "    $U/vol[0-9]*/?*|$U/var/apps/?*/?*) ;;" "$U/cmd/uninstall_callback")" = 1 ] \
  || { echo "FAIL cannot move the uninstall test into $U"; exit 1; }
ln -s "$UVAR" "$U/links/var"
ln -s "$USHARE" "$U/links/Seerr"
ln -s "$U/vol1/Movies" "$U/bad/Seerr"
fill() { # put the data back: 1 file in $UVAR, 3 in $USHARE, 3 elsewhere
  mkdir -p "$UVAR" "$USHARE/db"
  touch "$UVAR/settings" "$USHARE/settings.json" "$USHARE/.hidden" "$USHARE/db/db.sqlite3" \
    "$U/vol1/Movies/film.mkv" "$U/vol1/@appcenter/seerr/app" "$U/vol1/other"
  ln -sfn "$U/vol1/Movies" "$USHARE/movies"
}
left() { echo "$(find "$UVAR" -type f | wc -l) $(find "$USHARE" -type f | wc -l) $(find "$U/vol1/Movies" "$U/vol1/@appcenter" "$U/vol1/other" -type f | wc -l)"; }
uninstall() { # script folder, wizard value, TRIM_PKGVAR, share paths: exit code, number of messages
  local r
  rm -f "$U/err"
  wizard_delete_data="$2" TRIM_PKGVAR="$3" TRIM_DATA_SHARE_PATHS="$4" TRIM_TEMP_LOGFILE="$U/err" \
    bash "$1/uninstall_callback" >/dev/null 2>&1
  r=$?
  echo "$r $(cat "$U/err" 2>/dev/null | wc -l)"
}
for keep in false ""; do
  fill
  check "uninstall, keep ('$keep')" "0 0" "$(uninstall "$U/cmd" "$keep" "$UVAR" "$USHARE")"
  check "data kept" "1 3 3" "$(left)"
done
check "shipped uninstall refuses other places" "0 2" "$(uninstall "$W/pkg/cmd" true "$UVAR" "$USHARE")"
check "nothing deleted" "1 3 3" "$(left)"
check "uninstall, delete" "0 0" "$(uninstall "$U/cmd" true "$UVAR" "$USHARE")"
check "only the data deleted" "0 0 3" "$(left)"
check "data folders empty but kept" 0 "$(find "$UVAR" "$USHARE" -mindepth 1 | wc -l)"
fill
check "uninstall, delete, share path with a trailing slash" "0 0" "$(uninstall "$U/cmd" true "$UVAR" "$USHARE/")"
check "only the data deleted" "0 0 3" "$(left)"
check "data folders empty but kept" 0 "$(find "$UVAR" "$USHARE" -mindepth 1 | wc -l)"
fill
check "uninstall, delete through symlinks" "0 0" "$(uninstall "$U/cmd" true "$U/links/var" "$U/links/Seerr")"
check "only the data deleted" "0 0 3" "$(left)"
fill
check "uninstall, share links to a movie folder" "0 1" "$(uninstall "$U/cmd" true "$UVAR" "$U/bad/Seerr")"
check "refusal reported" 1 "$(grep -cxF "Not a Seerr data folder, nothing deleted there: $U/vol1/Movies" "$U/err")"
check "movies kept" "0 3 3" "$(left)"
fill
check "uninstall, share links to a movie folder, trailing slash" "0 1" "$(uninstall "$U/cmd" true "$UVAR" "$U/bad/Seerr/")"
check "refusal reported" 1 "$(grep -cxF "Not a Seerr data folder, nothing deleted there: $U/vol1/Movies" "$U/err")"
check "movies kept" "0 3 3" "$(left)"
fill
check "uninstall, no shared folder" "0 1" "$(uninstall "$U/cmd" true "$UVAR" "$U/none/Seerr")"
check "missing share reported" 1 "$(grep -c '^Seerr shared folder not found' "$U/err")"
check "only TRIM_PKGVAR emptied" "0 3 3" "$(left)"
for var in "" "vol1/@appdata/seerr" "$U/vol1" "$U/vol1/@appcenter/seerr"; do
  fill
  check "uninstall, wrong TRIM_PKGVAR '${var#"$U"}'" "0 1" "$(cd "$U" && uninstall "$U/cmd" true "$var" "$USHARE")"
  check "only the share emptied" "1 0 3" "$(left)"
done
# ---- End of uninstall ----

if [ "$fails" -eq 0 ]; then echo "All checks passed."; else dump; echo "$fails check(s) failed."; exit 1; fi
