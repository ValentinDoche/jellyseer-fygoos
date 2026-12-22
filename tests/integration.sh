#!/bin/bash
# Integration test: install and run the built package the way FygoOS does,
# then check the socket, the localhost port, External access and the desktop
# entry. Used by the release workflow; also runs in WSL.
#   tests/integration.sh [package.fpk]
set -u
APP=seerr PREFIX=/app/seerr PORT=15055 SHARE=Seerr OK="200|307" # 307: Seerr setup redirect
PKG="${1:-dist/seerr.fpk}"
W="$(mktemp -d)"
fails=0

# In GitHub Actions, also show the failure on the run's page.
note() { [ -z "${GITHUB_ACTIONS:-}" ] || echo "::error::$(echo "$1" | head -c 3000 | sed 's/%/%25/g' | sed ':a;N;$!ba;s/\n/%0A/g')"; }
check() { # name, expected (regex), actual
  if [[ "$3" =~ ^($2)$ ]]; then echo "ok   $1 ($3)"; else echo "FAIL $1: got '$3', want '$2'"; fails=$((fails + 1)); note "FAIL $1: got '$3', want '$2'"; fi
}
code() { curl -s -m 5 -o /dev/null -w '%{http_code}' "$@"; }
sock() { code --unix-socket "$W/app/app.sock" "$@"; }
dump() { echo "--- error file"; cat "$W/err" 2>/dev/null; echo "--- logs"; tail -n 30 "$W"/var/*.log "$W"/var/*.out 2>/dev/null; }
cleanup() { bash "$W/pkg/cmd/main" stop >/dev/null 2>&1; rm -rf "$W"; }
trap cleanup EXIT

mkdir -p "$W/pkg" "$W/app" "$W/var"
tar -xzf "$PKG" -C "$W/pkg" && tar -xzf "$W/pkg/app.tgz" -C "$W/app" || { echo "FAIL cannot extract $PKG"; exit 1; }
export TRIM_APPDEST="$W/app" TRIM_PKGVAR="$W/var" TRIM_TEMP_LOGFILE="$W/err" TRIM_APPNAME="$APP"
if [ -n "$SHARE" ]; then
  mkdir -p "$W/share/$SHARE"
  export TRIM_DATA_SHARE_PATHS="$W/share/$SHARE"
fi
lan="$(hostname -I | awk '{print $1}')"
cmd() { bash "$W/pkg/cmd/$1" "${@:2}" >/dev/null 2>&1; echo $?; }

check "no CRLF in cmd/*" 0 "$(grep -l $'\r' "$W"/pkg/cmd/* | wc -l)"
check "cmd/main is executable" yes "$([ -x "$W/pkg/cmd/main" ] && echo yes || echo no)"

check install_callback 0 "$(wizard_port=$PORT wizard_port_access=false cmd install_callback)"
r="$(cmd main start)"; check start 0 "$r"; [ "$r" = 0 ] || { dump; note "$(dump | tail -n 40)"; }
check status 0 "$(cmd main status)"
sleep 2
check "socket answers" "$OK" "$(sock "http://x$PREFIX/")"
check "localhost port answers" "$OK" "$(code "http://127.0.0.1:$PORT$PREFIX/")"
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
check "database in the shared folder" yes "$([ -s "$W/share/$SHARE/db/db.sqlite3" ] && echo yes || echo no)"
check "CSP header" 1 "$(curl -s -m 5 -o /dev/null -D - -H 'Accept: text/html' --unix-socket "$W/app/app.sock" "http://x$PREFIX/" | grep -ci '^content-security-policy:')"
check "desktop entry is a window" 1 "$(grep -c '"type": "iframe"' "$W/app/ui/config")"

check "External access on" 0 "$(wizard_port=$PORT wizard_port_access=true wizard_open_mode=tab cmd config_callback)"
sleep 6
check "LAN open" "$OK" "$(code "http://$lan:$PORT$PREFIX/")"
check "desktop entry is a tab" 1 "$(grep -c '"type": "url"' "$W/app/ui/config")"

check "External access off" 0 "$(wizard_port=$PORT wizard_port_access=false wizard_open_mode=tab cmd config_callback)"
sleep 6
check "LAN closed again" 000 "$(code "http://$lan:$PORT$PREFIX/")"
check "desktop entry back to window" 1 "$(grep -c '"type": "iframe"' "$W/app/ui/config")"

check "port 80 refused" 1 "$(wizard_port=80 cmd config_callback)"
echo keep > "$W/target"
mv "$W/var/settings" "$W/settings.bak" && ln -s "$W/target" "$W/var/settings"
check "symlinked settings refused" 1 "$(wizard_port=$PORT cmd config_callback)"
check "symlink target untouched" keep "$(cat "$W/target")"
rm -f "$W/var/settings" && mv "$W/settings.bak" "$W/var/settings"

check stop 0 "$(cmd main stop)"
check "status after stop" 3 "$(cmd main status)"
check "socket removed" no "$([ -e "$W/app/app.sock" ] && echo yes || echo no)"

if [ "$fails" -eq 0 ]; then echo "All checks passed."; else dump; echo "$fails check(s) failed."; exit 1; fi
