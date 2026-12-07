#!/usr/bin/env bash
# Remove a Lucida installed without root (install-user.sh). Needs no root either.
#
#   lucida uninstall              remove the programs, the command and the user service;
#                                 KEEP the case data and the settings
#   lucida uninstall --purge      also delete the case data and the settings (asks twice;
#                                 add --yes to skip the questions)
#
# The same script also works on its own, from the folder with the installer:
#   bash uninstall-user.sh [--purge] [--prefix DIR]
# It finds the installation in ~/.local/opt/lucida (or where the lucida command points).
set -euo pipefail
APP="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
prefix=""
args=()
while [ $# -gt 0 ]; do
  case "$1" in --prefix) prefix="$2"; shift 2 ;; *) args+=("$1"); shift ;; esac
done
set -- "${args[@]+"${args[@]}"}"
if [ -n "$prefix" ]; then APP="$prefix"
elif [ ! -f "$APP/.lucida-user-install" ]; then
  # Run from outside an installation: look where install-user.sh puts it.
  APP="$HOME/.local/opt/lucida"
  if [ ! -f "$APP/.lucida-user-install" ] && [ -L "$HOME/.local/bin/lucida" ]; then
    APP="$(cd "$(dirname "$(readlink -f "$HOME/.local/bin/lucida")")/.." && pwd)"
  fi
fi
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/lucida/workbench.ini"
UNIT="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/lucida.service"
purge=0; yes=0
for a in "$@"; do
  case "$a" in
    --purge) purge=1 ;;
    -y|--yes) yes=1 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $a" >&2; exit 2 ;;
  esac
done
[ -f "$APP/.lucida-user-install" ] || { echo "No Lucida installation without root found at $APP (use --prefix DIR if you installed it elsewhere). Nothing was removed." >&2; exit 1; }
echo "Removing Lucida: $(head -1 "$APP/BUILDINFO.txt" 2>/dev/null || echo "$APP")"
data="${XDG_DATA_HOME:-$HOME/.local/share}/lucida"
if [ -f "$CONF" ]; then d="$(sed -n 's/^data_dir *= *//p' "$CONF" | head -1)"; [ -n "$d" ] && data="$d"; fi

if [ $purge = 1 ] && [ $yes = 0 ]; then
  echo "This deletes ALL case data in $data (evidence, derived files, audit log, accounts)."
  read -r -p "Type DELETE to confirm: " a; [ "$a" = DELETE ] || { echo "Nothing was removed."; exit 1; }
  read -r -p "Are you sure? Back it up first with: lucida backup --output <file> [y/N] " a
  case "$a" in y|Y|yes) ;; *) echo "Nothing was removed."; exit 1 ;; esac
elif [ $yes = 0 ] && [ -t 0 ]; then
  read -r -p "Remove the Lucida programs from $APP? Your cases and settings are kept. [y/N] " a
  case "$a" in y|Y|yes) ;; *) echo "Nothing was removed."; exit 1 ;; esac
fi

"$APP/bin/lucida" stop >/dev/null 2>&1 || true
pkill -u "$(id -u)" -f "$APP/launcher/workbench_launcher.py" 2>/dev/null || true
if [ -f "$UNIT" ]; then
  systemctl --user disable --now lucida >/dev/null 2>&1 || true
  rm -f "$UNIT"
  systemctl --user daemon-reload 2>/dev/null || true
  echo "Removed the lucida user service"
fi
if command -v crontab >/dev/null && crontab -l 2>/dev/null | grep -q '# Lucida$'; then
  crontab -l 2>/dev/null | grep -v '# Lucida$' | crontab - && echo "Removed the @reboot entry from your crontab"
fi
for f in "$HOME/.local/bin/lucida" $(command -v lucida 2>/dev/null || true); do
  [ -L "$f" ] && [ "$(readlink -f "$f")" = "$APP/bin/lucida" ] && rm -f "$f" && echo "Removed the command $f"
done
for rc in "$HOME/.profile" "$HOME/.bashrc"; do
  [ -f "$rc" ] && grep -q '# added by Lucida install-user.sh$' "$rc" && sed -i '/# added by Lucida install-user.sh$/d' "$rc"
done
cd /
rm -rf "$APP"
echo "Removed $APP"

if [ $purge = 1 ]; then
  case "${data%/}" in ""|/|"$HOME"|/home|/var|/opt|/usr|/etc|/tmp) echo "Refusing to delete $data; remove it yourself." >&2 ;;
    *) rm -rf "$data"; echo "Deleted the case data in $data" ;;
  esac
  rm -rf "$(dirname "$CONF")" && echo "Deleted the settings in $(dirname "$CONF")"
else
  echo "Kept the case data in $data and the settings in $CONF (reinstalling picks them up again)."
fi
echo
echo "Lucida is uninstalled."
