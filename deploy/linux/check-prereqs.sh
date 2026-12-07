#!/usr/bin/env bash
# Lucida prerequisites check for a Linux server WITHOUT internet and WITHOUT root.
#
#   ./check-prereqs.sh                       check everything, write a report file
#   ./check-prereqs.sh --package FILE        also check this offline package (default: the
#                                            Lucida-*-linux-x86_64.tar.gz next to this script)
#   ./check-prereqs.sh --quick               skip the slow package test (about one minute)
#   ./check-prereqs.sh --port N --prefix DIR --data DIR   the values you will install with
#
# Run it as your normal account (no sudo). It changes nothing, installs nothing, and makes no
# network connection. Every line is one of:
#   OK      ready
#   WARN    Lucida works, but not as well (read the advice)
#   FAIL    must be fixed before installing
# and FAIL/WARN lines say WHO fixes it: [you] or [admin] (someone with root on this server).
# At the end it writes lucida-prereq-report-<server>-<date>.txt in the current folder: send that
# file to whoever supports you, or hand the [admin] list to your administrator.
# Exit code: 0 all OK, 1 warnings only, 2 at least one FAIL.
set -uo pipefail
export LC_ALL=C

PORT=8443
APP="$HOME/.local/opt/lucida"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}/lucida"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/lucida-install"
PACKAGE=""
QUICK=0
REPORT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --port) PORT="$2"; shift 2 ;;
    --prefix) APP="$2"; shift 2 ;;
    --data) DATA="$2"; shift 2 ;;
    --package) PACKAGE="$2"; shift 2 ;;
    --quick) QUICK=1; shift ;;
    --report) REPORT="$2"; shift 2 ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
done
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
host="$(hostname 2>/dev/null || uname -n)"
REPORT="${REPORT:-$PWD/lucida-prereq-report-$host-$(date +%Y%m%d-%H%M).txt}"

if [ -t 1 ]; then G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; B=$'\033[1m'; N=$'\033[0m'; else G=; Y=; R=; B=; N=; fi
worst=0; n_ok=0; n_warn=0; n_fail=0
LOG=""; ADMIN_LIST=""; YOU_LIST=""
rec()     { LOG="$LOG$1"$'\n'; }
section() { printf '\n%s== %s%s\n' "$B" "$1" "$N"; rec ""; rec "== $1"; }
ok()   { printf '  %sOK%s    %s\n' "$G" "$N" "$1"; rec "  OK    $1"; n_ok=$((n_ok+1)); }
info() { printf '  %sINFO%s  %s\n' "" "" "$1"; rec "  INFO  $1"; }
# warn|fail WHO TEXT [HOW]   WHO = you | admin
warn() {
  printf '  %sWARN%s  [%s] %s\n' "$Y" "$N" "$1" "$2"; rec "  WARN  [$1] $2"
  [ -n "${3:-}" ] && { printf '          -> %s\n' "$3"; rec "          -> $3"; }
  item "$1" "WARN: $2${3:+  ->  $3}"; n_warn=$((n_warn+1)); [ $worst -lt 1 ] && worst=1
}
fail() {
  printf '  %sFAIL%s  [%s] %s\n' "$R" "$N" "$1" "$2"; rec "  FAIL  [$1] $2"
  [ -n "${3:-}" ] && { printf '          -> %s\n' "$3"; rec "          -> $3"; }
  item "$1" "FAIL: $2${3:+  ->  $3}"; n_fail=$((n_fail+1)); worst=2
}
item() { if [ "$1" = admin ]; then ADMIN_LIST="$ADMIN_LIST  - $2"$'\n'; else YOU_LIST="$YOU_LIST  - $2"$'\n'; fi; }
ver_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]; }
have() { command -v "$1" >/dev/null 2>&1; }
free_gb() { local p="$1"; while [ ! -d "$p" ]; do p="$(dirname "$p")"; done; df -Pk "$p" 2>/dev/null | awk 'NR==2 {print int($4/1024/1024)}'; }
existing_parent() { local p="$1"; while [ ! -d "$p" ]; do p="$(dirname "$p")"; done; printf '%s' "$p"; }

printf '%sLucida prerequisites check%s (no root, no network)\n' "$B" "$N"
printf 'Server %s, user %s, %s\n' "$host" "$(id -un)" "$(date '+%Y-%m-%d %H:%M %Z')"
rec "Lucida prerequisites check"
rec "Server: $host    User: $(id -un) (uid $(id -u))    Date: $(date '+%Y-%m-%d %H:%M %Z')"
rec "Install to: $APP    Case data: $DATA    Port: $PORT"

# ------------------------------------------------------------------------------------------------
section "1. Operating system"
if [ -r /etc/os-release ]; then
  . /etc/os-release
  case "${ID:-}:${VERSION_ID:-}" in
    ubuntu:22.04|ubuntu:24.04|ubuntu:26.04) ok "operating system: $PRETTY_NAME" ;;
    rhel:9*|rhel:10*|rocky:9*|rocky:10*|almalinux:9*|almalinux:10*|ol:9*|ol:10*|centos:9|centos:10) ok "operating system: $PRETTY_NAME" ;;
    *) warn admin "operating system ${PRETTY_NAME:-unknown} is not one Lucida is tested on (Ubuntu 22.04/24.04, Red Hat 9/10); it usually works if the C library check below passes" ;;
  esac
else
  warn admin "cannot read /etc/os-release, so the Linux distribution is unknown"
fi
info "kernel $(uname -r)"
[ "$(uname -m)" = x86_64 ] && ok "processor architecture: x86_64" \
  || fail admin "processor architecture is $(uname -m); this package is built for x86_64 (Intel/AMD 64-bit) only"
glibc="$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}')"
if [ -n "$glibc" ] && ver_ge "$glibc" 2.34; then ok "C library: glibc $glibc (2.34 or newer needed)"
else fail admin "C library glibc ${glibc:-unknown} is too old; 2.34 or newer is needed" "the server needs Ubuntu 22.04+ or Red Hat 9+ (Red Hat 8 and Ubuntu 20.04 are too old)"; fi

# ------------------------------------------------------------------------------------------------
section "2. Your account and folders"
if [ "$(id -u)" = 0 ]; then
  warn you "you are running as root; the no-root installer must run as a normal account" "log in as your own user and run this check again"
else
  ok "running as an ordinary account: $(id -un)"
fi
if [ -n "${HOME:-}" ] && [ -d "$HOME" ] && [ -w "$HOME" ]; then ok "home folder $HOME is writable"
else fail admin "your home folder (${HOME:-not set}) is missing or not writable" "an administrator fixes the home folder's ownership"; fi
for pair in "programs:$APP" "case data:$DATA" "temporary unpack:$CACHE"; do
  label="${pair%%:*}"; dir="${pair#*:}"; par="$(existing_parent "$dir")"
  if [ -w "$par" ]; then ok "can create the $label folder $dir"
  else fail you "cannot write to $par, so $dir cannot be created" "choose another place (install-user.sh --prefix DIR / --data DIR) or ask an administrator for a writable folder"; fi
done
# Programs must be allowed to run from the programs folder (a home on a noexec mount breaks Lucida).
par="$(existing_parent "$APP")"
if [ -w "$par" ]; then
  t="$(mktemp "$par/.lucida-exec-test.XXXXXX" 2>/dev/null)"
  if [ -n "$t" ]; then
    printf '#!/bin/sh\nexit 0\n' > "$t"; chmod +x "$t"
    if "$t" 2>/dev/null; then ok "programs can run from $par (not mounted noexec)"
    else fail admin "programs cannot run from $par (the disk is mounted noexec)" "install somewhere executable with --prefix, or an administrator remounts it without noexec"; fi
    rm -f "$t"
  fi
fi
if have quota; then
  q="$(quota -q 2>/dev/null || true)"
  [ -n "$q" ] && warn admin "disk quota reached or close: $q" "Lucida needs about 10 GB for programs and much more for case data"
fi

# ------------------------------------------------------------------------------------------------
section "3. Disk space, memory and processor"
g="$(free_gb "$APP")"
if [ "${g:-0}" -ge 12 ]; then ok "free disk for programs ($(existing_parent "$APP")): $g GB (12 GB needed: unpack + install)"
else fail you "free disk for programs ($(existing_parent "$APP")): ${g:-?} GB; 12 GB is needed during installation" "free space, or install elsewhere with --prefix DIR (and set XDG_CACHE_HOME to a folder with room)"; fi
g2="$(free_gb "$CACHE")"
[ "$(existing_parent "$CACHE")" != "$(existing_parent "$APP")" ] && info "free disk for the temporary unpack ($(existing_parent "$CACHE")): ${g2:-?} GB (about 8 GB used during installation)"
g="$(free_gb "$DATA")"
if [ "${g:-0}" -ge 200 ]; then ok "free disk for case data ($(existing_parent "$DATA")): $g GB"
elif [ "${g:-0}" -ge 50 ]; then warn you "free disk for case data: $g GB (evidence and derived video need room; 500 GB is comfortable)" "put case data on a bigger disk with --data DIR"
else fail you "free disk for case data: ${g:-?} GB; at least 50 GB is needed" "put case data on a bigger disk with --data DIR"; fi
mem_gb=$(( $(awk '/MemTotal/ {print $2}' /proc/meminfo) / 1024 / 1024 ))
if [ $mem_gb -ge 60 ]; then ok "memory: $mem_gb GB"
elif [ $mem_gb -ge 15 ]; then warn admin "memory: $mem_gb GB (64 GB recommended; long videos are refused sooner)"
else fail admin "memory: $mem_gb GB; 16 GB is the minimum, 64 GB recommended"; fi
cpu="$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ *//')"
ok "processor: $(nproc) threads ($cpu)"
flags="$(grep -m1 '^flags' /proc/cpuinfo)"
miss=""; for f in sse4_2 popcnt ssse3; do echo "$flags" | grep -qw "$f" || miss="$miss $f"; done
[ -z "$miss" ] && ok "processor instructions: SSE4.2 and POPCNT present" \
  || fail admin "the processor lacks:$miss (the bundled libraries need an x86-64-v2 processor, 2009 or newer)"
echo "$flags" | grep -qw avx2 && ok "processor instructions: AVX2 present (fast CPU fallback)" \
  || warn admin "no AVX2: Lucida works, but anything that runs on the CPU is slower"
nofile="$(ulimit -Hn)"
if [ "$nofile" = unlimited ] || [ "$nofile" -ge 4096 ]; then ok "open-files limit: up to $nofile"
else warn admin "open-files limit is $nofile (4096 or more recommended for big video jobs)" "an administrator raises nofile in /etc/security/limits.conf"; fi
vlim="$(ulimit -v)"; [ "$vlim" = unlimited ] || warn admin "virtual memory is limited to $vlim KB (ulimit -v); the GPU libraries need it unlimited"

# ------------------------------------------------------------------------------------------------
section "4. Standard commands the installer uses"
missing=""
for c in bash sh tar gzip sha256sum awk sed grep find sort head tail cut wc mkdir cp mv rm ln chmod stat \
         readlink dirname basename mktemp df id nproc getconf seq ls cat date kill nohup sleep touch tr uname; do
  have "$c" || missing="$missing $c"
done
[ -z "$missing" ] && ok "all standard commands are present" \
  || fail admin "missing commands:$missing" "an administrator installs them from the operating system's own DVD/repository (coreutils, tar, gzip, sed, gawk, findutils)"
opt_missing=""
for c in ss pgrep hostname timeout; do have "$c" || opt_missing="$opt_missing $c"; done
[ -z "$opt_missing" ] && ok "helper commands present (ss, pgrep, hostname, timeout)" \
  || warn admin "helper commands missing:$opt_missing (Lucida works; some checks and status messages are skipped)" "iproute / iproute2, procps, hostname, coreutils packages"
have nvidia-smi && ok "nvidia-smi is present" || true

# ------------------------------------------------------------------------------------------------
section "5. NVIDIA graphics card, driver and CUDA"
GPU_FOUND=0
if have lspci; then
  card="$(lspci -nn 2>/dev/null | grep -i nvidia | grep -Ei 'vga|3d|display' | head -1 | sed 's/^[^ ]* //')"
  [ -n "$card" ] && { ok "graphics card on the PCI bus: $card"; GPU_FOUND=1; } || warn admin "no NVIDIA card seen on the PCI bus (the AI models will run on the CPU)"
elif [ -e /proc/driver/nvidia/version ]; then GPU_FOUND=1
else info "lspci not installed; the PCI bus was not listed"; fi
if lsmod 2>/dev/null | grep -q '^nouveau'; then
  fail admin "the open-source 'nouveau' driver is loaded instead of the NVIDIA driver" "an administrator installs the NVIDIA driver (R550 or newer), which disables nouveau, and reboots"
fi
DRV=""
if have nvidia-smi && nvidia-smi >/dev/null 2>&1; then
  DRV="$(nvidia-smi --query-gpu=driver_version --format=csv,noheader | head -1)"
  gname="$(nvidia-smi --query-gpu=name --format=csv,noheader | head -1)"
  gmem="$(nvidia-smi --query-gpu=memory.total --format=csv,noheader | head -1)"
  gfree="$(nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits | head -1 | tr -dc 0-9)"
  cuda="$(nvidia-smi | sed -n 's/.*CUDA Version: *\([0-9.]*\).*/\1/p' | head -1)"
  ok "GPU: $gname ($gmem), $(nvidia-smi -L | wc -l) card(s)"
  if ver_ge "$DRV" 550; then ok "NVIDIA driver $DRV (550 or newer recommended)"
  elif ver_ge "$DRV" 525; then warn admin "NVIDIA driver $DRV works but is old; 550 or newer is recommended for the L40S"
  else fail admin "NVIDIA driver $DRV is too old: CUDA 12 needs 525 or newer" "an administrator installs NVIDIA driver R550+ (offline .run installer or the distribution's package)"; fi
  if [ -n "$cuda" ] && ver_ge "$cuda" 12.0; then ok "driver supports CUDA $cuda (Lucida bundles CUDA 12 and cuDNN 9 itself; no CUDA toolkit needed)"
  else fail admin "the driver supports CUDA ${cuda:-unknown}; Lucida needs CUDA 12 support" "update the NVIDIA driver to R550+"; fi
  case "$gname" in *L40S*) ok "the card is an NVIDIA L40S, as this package is tuned for" ;; esac
  [ -n "$gfree" ] && [ "$gfree" -lt 8000 ] && warn you "only $gfree MB of GPU memory is free now (other programs use the card); Lucida needs about 8 GB" "check with: nvidia-smi"
  mig="$(nvidia-smi --query-gpu=mig.mode.current --format=csv,noheader 2>/dev/null | head -1)"
  [ "$mig" = Enabled ] && warn admin "MIG mode is on; Lucida uses the first GPU slice only"
  pm="$(nvidia-smi --query-gpu=persistence_mode --format=csv,noheader | head -1)"
  [ "$pm" = Enabled ] && ok "GPU persistence mode is on" \
    || warn admin "GPU persistence mode is off (first model load after idle is slower)" "sudo systemctl enable --now nvidia-persistenced"
elif have nvidia-smi; then
  fail admin "nvidia-smi is installed but cannot talk to the driver" "an administrator reboots after the driver install; with Secure Boot on, the driver's key must be enrolled"
elif [ $GPU_FOUND = 1 ]; then
  fail admin "an NVIDIA card is present but the NVIDIA driver is not installed (models would run on the CPU, much slower)" "an administrator installs NVIDIA driver R550 or newer"
else
  warn admin "no NVIDIA driver or card found: Lucida works, but every AI model runs on the CPU"
fi
if [ -n "$DRV" ]; then
  bad=""
  for d in /dev/nvidiactl /dev/nvidia0 /dev/nvidia-uvm; do
    if [ ! -e "$d" ]; then bad="$bad $d(missing)"; elif [ ! -r "$d" ] || [ ! -w "$d" ]; then bad="$bad $d(no permission)"; fi
  done
  if [ -z "$bad" ]; then ok "your account can open the GPU devices (/dev/nvidiactl, /dev/nvidia0, /dev/nvidia-uvm)"
  else case "$bad" in
    *missing*) fail admin "GPU device files:$bad" "an administrator runs: sudo nvidia-modprobe -u -c=0  (or enables nvidia-persistenced so it happens at every boot)" ;;
    *) fail admin "GPU device files:$bad" "an administrator runs: sudo usermod -aG video,render $(id -un)   then you log out and back in" ;;
  esac; fi
  # ONNX Runtime loads libcuda.so.1, which comes with the NVIDIA driver (not with Lucida).
  if { have ldconfig && ldconfig -p 2>/dev/null | grep -q 'libcuda\.so\.1'; } || ls /usr/lib/x86_64-linux-gnu/libcuda.so.1 /usr/lib64/libcuda.so.1 >/dev/null 2>&1; then
    ok "the driver's CUDA library libcuda.so.1 is installed"
  else
    fail admin "libcuda.so.1 (part of the NVIDIA driver) was not found" "the NVIDIA driver install is incomplete; an administrator reinstalls it including the CUDA user-space library"
  fi
fi

# ------------------------------------------------------------------------------------------------
section "6. Running Lucida in the background"
if systemctl --user show-environment >/dev/null 2>&1; then
  ok "your systemd user service manager works (Lucida runs as a user service)"
  linger="$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null || true)"
  [ "$linger" = yes ] && ok "lingering is on: Lucida keeps running after you log out and starts at boot" \
    || warn admin "lingering is off: Lucida stops when you log out and does not start after a reboot" "an administrator runs once: sudo loginctl enable-linger $(id -un)"
elif have crontab; then
  warn you "no systemd user manager here (common after 'su'); Lucida will run as a background process and start at boot through your crontab" "log in directly (ssh or console), not with su, to get the user service manager"
else
  warn admin "no systemd user manager and no crontab: Lucida runs, but you must start it after every reboot (lucida start)"
fi

# ------------------------------------------------------------------------------------------------
section "7. Network port and access from examiner PCs (local network only)"
case "$PORT" in ''|*[!0-9]*) fail you "--port must be a number" ;; esac
if [ "$PORT" -lt 1024 ]; then
  start="$(cat /proc/sys/net/ipv4/ip_unprivileged_port_start 2>/dev/null || echo 1024)"
  [ "$PORT" -ge "$start" ] && ok "port $PORT is below 1024 but this server allows it" \
    || fail you "port $PORT is below 1024, which only root may open" "use the default 8443 or any port 1024-65535 (--port)"
else ok "port $PORT does not need root"; fi
if have ss; then
  if ss -Hltn "sport = :$PORT" 2>/dev/null | grep -q .; then
    if pgrep -u "$(id -u)" -f 'workbench_launcher.py run' >/dev/null 2>&1; then ok "port $PORT is used by your own running Lucida (the installer stops it for the upgrade)"
    else fail you "port $PORT is already used by another program" "choose another port: install-user.sh --port 8444  (and run this check with --port 8444)"; fi
  else ok "port $PORT is free"; fi
else info "ss not installed; port $PORT was not checked"; fi
addrs="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -v ':' | grep . | tr '\n' ' ')"
[ -n "$addrs" ] && ok "network addresses examiners can use: $addrs" \
  || warn admin "no IPv4 address found; examiner PCs need one to reach Lucida (this server alone can still use it)"
if have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then
  firewall-cmd --list-ports 2>/dev/null | grep -qw "$PORT/tcp" && ok "firewalld allows $PORT/tcp" \
    || warn admin "the firewall (firewalld) may block port $PORT from other PCs" "sudo firewall-cmd --permanent --add-port=$PORT/tcp && sudo firewall-cmd --reload"
elif grep -qs '^ENABLED=yes' /etc/ufw/ufw.conf; then
  grep -qs "^### tuple ### allow tcp $PORT " /etc/ufw/user.rules && ok "ufw allows $PORT/tcp" \
    || warn admin "the firewall (ufw) may block port $PORT from other PCs" "sudo ufw allow $PORT/tcp"
else info "no active firewalld/ufw seen (or not readable without root); if PCs cannot connect, ask the administrator to open $PORT/tcp"; fi
# Name lookups must be quick: with no internet a configured but unreachable DNS server makes every
# lookup wait. This only reads local configuration and asks the system resolver with a time limit.
if have getent && have timeout; then
  t0=$(date +%s%N); timeout 6 getent hosts "$host" >/dev/null 2>&1; rc=$?; t1=$(date +%s%N)
  ms=$(( (t1 - t0) / 1000000 ))
  if [ $rc = 0 ] && [ $ms -lt 1500 ]; then ok "the server's own name ($host) resolves quickly (${ms} ms)"
  else warn admin "looking up this server's own name ($host) is slow or fails (${ms} ms); Lucida copes, but some steps pause" "an administrator adds the server's name to /etc/hosts, e.g.: 127.0.1.1 $host"; fi
fi
if have timedatectl; then
  timedatectl show -p NTPSynchronized --value 2>/dev/null | grep -q yes && ok "the clock is synchronised" \
    || info "the clock is not synchronised (normal without internet): now $(date '+%Y-%m-%d %H:%M %Z'). If that is wrong, ask the administrator to set it (audit-log and report times come from it)"
fi
info "Lucida needs no internet: it makes no outside connection during installation or use"

# ------------------------------------------------------------------------------------------------
section "8. Security settings (information)"
if have getenforce; then se="$(getenforce 2>/dev/null)"; [ -n "$se" ] && info "SELinux: $se (a home-folder install runs as your account; no change needed)"; fi
if have mokutil; then sb="$(mokutil --sb-state 2>/dev/null | head -1)"; [ -n "$sb" ] && info "Secure Boot: $sb"; fi
if [ -f "$APP/BUILDINFO.txt" ]; then info "already installed: $(head -1 "$APP/BUILDINFO.txt") (an install upgrades it and keeps settings and cases)"; fi

# ------------------------------------------------------------------------------------------------
section "9. The offline package"
if [ -z "$PACKAGE" ]; then
  for d in "$HERE" "$PWD" "$HERE/.."; do
    PACKAGE="$(ls -1 "$d"/Lucida-*-linux-x86_64.tar.gz "$d"/Lucida-*-linux-x86_64.tar.gz.part00 2>/dev/null | sed 's/\.part00$//' | sort -uV | tail -1 || true)"
    [ -n "$PACKAGE" ] && break
  done
fi
if [ -d "$HERE/payload" ] && [ -z "$PACKAGE" ]; then
  if (cd "$HERE" && [ -f PACKAGE.SHA256SUMS ] && sha256sum --quiet -c PACKAGE.SHA256SUMS >/dev/null 2>&1); then
    if [ $QUICK = 1 ]; then ok "unpacked package found at $HERE (file check skipped with --quick)"
    elif (cd "$HERE/payload" && sha256sum --quiet -c SHA256SUMS >/dev/null 2>&1); then ok "unpacked package at $HERE: every file matches its SHA-256"
    else fail you "the unpacked package at $HERE is damaged" "copy the .tar.gz to the server again"; fi
  else fail you "the unpacked package at $HERE is damaged or incomplete" "copy the .tar.gz to the server again"; fi
elif [ -z "$PACKAGE" ]; then
  fail you "the offline package Lucida-<version>-linux-x86_64.tar.gz is not next to this script or in the current folder" "copy it into the same folder as check-prereqs.sh and install-user.sh"
else
  whole="$PACKAGE"
  if [ ! -f "$PACKAGE" ] && [ -f "$PACKAGE.part00" ]; then
    info "package comes in pieces: $(ls "$PACKAGE".part[0-9][0-9] | wc -l) x .partNN (the installer joins them)"
    whole=""
  else
    ok "package found: $PACKAGE ($(( $(stat -c %s "$PACKAGE") / 1024 / 1024 )) MB)"
  fi
  if [ -f "$PACKAGE.sha256" ]; then
    want="$(awk '{print $1}' "$PACKAGE.sha256")"
    if [ -n "$whole" ]; then got="$(sha256sum "$PACKAGE" | awk '{print $1}')"
    else got="$(cat "$PACKAGE".part[0-9][0-9] | sha256sum | awk '{print $1}')"; fi
    [ "$want" = "$got" ] && ok "the package matches its .sha256 (copied without damage)" \
      || fail you "the package does NOT match its .sha256: it was damaged while copying" "copy it to the server again (in binary mode), then re-run this check"
  else
    warn you "no $(basename "$PACKAGE").sha256 next to the package, so the copy cannot be verified as a whole" "copy the .sha256 file too; the installer still checks every file inside"
  fi
  if [ $QUICK = 0 ]; then
    [ -t 1 ] && printf '  ....  testing the package archive (about a minute)\r'
    if { if [ -n "$whole" ]; then gzip -dc "$PACKAGE"; else cat "$PACKAGE".part[0-9][0-9] | gzip -dc; fi; } | tar -tf - 2>/dev/null | grep -q '/payload/BUILDINFO.txt$'; then
      ok "the archive opens and contains a Lucida payload           "
    else
      fail you "the archive cannot be read to the end (damaged or incomplete copy)" "copy it to the server again"
    fi
  fi
fi
for s in install-user.sh; do
  [ -f "$HERE/$s" ] && ok "$s is next to this script" || warn you "$s is not next to this script" "it is also inside the package; copy it next to the package"
done

# ------------------------------------------------------------------------------------------------
printf '\n%s== Summary%s\n' "$B" "$N"
summary="$n_ok OK, $n_warn warnings, $n_fail failures"
case $worst in
  0) verdict="READY: everything Lucida needs is in place. Next: bash install-user.sh" ;;
  1) verdict="READY WITH WARNINGS: you can install now (bash install-user.sh); the warnings make Lucida slower or less convenient." ;;
  *) verdict="NOT READY: fix the FAIL items first, then run this check again." ;;
esac
printf '  %s\n  %s\n' "$summary" "$verdict"
{
  echo "$LOG"
  echo "== Summary"
  echo "  $summary"
  echo "  $verdict"
  if [ -n "$ADMIN_LIST" ]; then echo; echo "== Needs an administrator (root) on this server"; printf '%s' "$ADMIN_LIST"; fi
  if [ -n "$YOU_LIST" ]; then echo; echo "== You can fix these yourself"; printf '%s' "$YOU_LIST"; fi
} > "$REPORT" 2>/dev/null && { echo; echo "  Report saved: $REPORT"; echo "  Send this file back (or give the 'administrator' part to your admin)."; } \
  || echo "  (could not write the report file $REPORT)"
if [ -n "$ADMIN_LIST" ]; then printf '\n  %sFor the administrator:%s\n%s' "$B" "$N" "$ADMIN_LIST"; fi
if [ -n "$YOU_LIST" ]; then printf '\n  %sFor you:%s\n%s' "$B" "$N" "$YOU_LIST"; fi
exit $worst
