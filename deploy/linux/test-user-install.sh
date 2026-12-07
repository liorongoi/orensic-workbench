#!/usr/bin/env bash
# Install the Linux package WITHOUT root and check it end to end (used by CI). Run as an ordinary
# user: install-user.sh from the package, HTTPS with the CA, self-test, upgrade keeps settings,
# data and certificate, uninstall keeps the data, reinstall, uninstall --purge.
#
#   deploy/linux/test-user-install.sh dist/Lucida-<version>-linux-x86_64.tar.gz [--service MODE]
set -euo pipefail
tarball="$(readlink -f "${1:?usage: test-user-install.sh <package.tar.gz> [--service MODE]}")"; shift
[ "$(id -u)" != 0 ] || { echo "run as an ordinary user, not root" >&2; exit 1; }
work="$(mktemp -d)"
export PATH="$HOME/.local/bin:$PATH"
step() { printf '\n== %s\n' "$*"; }
fail() { echo "TEST FAILED: $*" >&2; lucida log 2>/dev/null | tail -60 >&2 || true; exit 1; }
data="$HOME/.local/share/lucida"; conf="$HOME/.config/lucida/workbench.ini"; ca="$data/tls/workbench-ca.crt"

tar -C "$work" -xzf "$tarball"
pkg="$(echo "$work"/Lucida-*-linux-x86_64)"

step "Prerequisites check (no root, no network)"
"$pkg/check-prereqs.sh" --quick --report "$work/prereq-report.txt" || true
grep -q '^== Summary' "$work/prereq-report.txt" || fail "check-prereqs.sh wrote no report"

# The server this is for has no internet at all: install and self-test inside a network namespace
# with only the loopback interface (the runner's sudo creates it; everything else runs as this user).
if command -v unshare >/dev/null && sudo -n true 2>/dev/null; then
  step "Install and self-test with NO network (only loopback), then remove"
  nonet() { sudo -n unshare -n -- sh -c 'ip link set lo up 2>/dev/null || true; u="$1"; shift; exec sudo -n -u "$u" -- "$@"' \
    sh "$(id -un)" env HOME="$HOME" PATH="$PATH" "$@"; }
  if nonet python3 -c "import socket; socket.create_connection(('1.1.1.1', 443), 3)" 2>/dev/null; then
    fail "the namespace still reaches the internet"
  fi
  nonet "$pkg/install-user.sh" --yes --service none --skip-selftest || fail "offline install"
  nonet "$HOME/.local/bin/lucida" selftest || fail "offline self-test"
  "$HOME/.local/bin/lucida" uninstall --purge --yes
else
  echo "(no unshare or passwordless sudo here: the no-network install step is skipped)"
fi

step "Install without root"
"$pkg/install-user.sh" --yes "$@"
lucida status || fail "not running"
[ "$(stat -c %a "$data")" = 700 ] || fail "data folder mode is not 700"
[ "$(stat -c %a "$conf")" = 600 ] || fail "settings mode is not 600"
pid="$(pgrep -u "$(id -u)" -f 'workbench_launcher.py run' | head -1)"
[ -n "$pid" ] || fail "no Lucida process owned by $(id -un)"
grep -q '^auth = accounts' "$conf" || fail "sign-in not on by default"

step "HTTPS with the certificate authority"
port="$(sed -n 's/^port *= *//p' "$conf")"
curl -fsS --cacert "$ca" "https://127.0.0.1:$port/api/health" | grep -q '"ok":true' || fail "health"
curl -fsS --cacert "$ca" "https://127.0.0.1:$port/" | grep -q '<title>Lucida</title>' || fail "UI not served"
lucida verify-install || fail "installed files"

step "Upgrade in place keeps settings, data and certificate"
echo "; test marker" >> "$conf"; touch "$data/keep-me"
fp="$(sha256sum "$ca" | cut -d' ' -f1)"
"$pkg/install-user.sh" --yes --skip-selftest "$@"
grep -q '; test marker' "$conf" || fail "settings lost"
[ -f "$data/keep-me" ] || fail "data lost"
[ "$(sha256sum "$ca" | cut -d' ' -f1)" = "$fp" ] || fail "certificate authority changed"
curl -fsS --cacert "$ca" "https://127.0.0.1:$port/api/health" >/dev/null || fail "not running after upgrade"

step "Uninstall keeps the data; reinstall; uninstall --purge"
lucida uninstall
[ ! -e "$HOME/.local/opt/lucida" ] || fail "programs still there"
[ ! -e "$HOME/.local/bin/lucida" ] || fail "command still there"
[ ! -e "$HOME/.config/systemd/user/lucida.service" ] || fail "user service still there"
! pgrep -u "$(id -u)" -f 'workbench_launcher.py run' >/dev/null || fail "still running after uninstall"
[ -f "$data/keep-me" ] || fail "data removed without --purge"
"$pkg/install-user.sh" --yes --skip-selftest "$@"
[ -f "$data/keep-me" ] || fail "reinstall lost data"
"$HOME/.local/bin/lucida" uninstall --purge --yes
[ ! -e "$data" ] && [ ! -e "$conf" ] || fail "data or settings left after --purge"

rm -rf "$work"
echo
echo "All installation-without-root tests passed."
