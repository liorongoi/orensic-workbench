#!/usr/bin/env bash
# Install, upgrade or repair Lucida on Linux WITHOUT root: everything goes in your own home folder
# and Lucida runs under your own account. No sudo, no system packages, no system files changed.
#
#   ./install-user.sh                    install from the offline package next to this script
#   ./install-user.sh --package FILE     install from this offline package (Lucida-*-linux-x86_64.tar.gz,
#                                        its .part files, or a folder it was unpacked to)
#   ./install-user.sh --local-only       serve only this computer (http://127.0.0.1), not the network
#   ./install-user.sh --help             every option
#
# OFFLINE BY DEFAULT: this script never opens a network connection unless you pass --online.
# Where it gets Lucida, in this order:
#   1. --package; or the package this script sits in (next to a payload/ folder); or a
#      Lucida-*-linux-x86_64.tar.gz (or its .part00, .part01, ... pieces) in the same folder as
#      this script or in the current folder. Everything is inside: Python, every library, the
#      CUDA and cuDNN libraries, FFmpeg, the AI models and the web interface. No internet.
#   2. only with --online: the Lucida source this script sits in (a git checkout), or the source of
#      --ref downloaded from GitHub; then it fetches a private Python 3.12 (uv), every Python
#      library, ONNX Runtime for CUDA 12 with the CUDA and cuDNN libraries, a static FFmpeg, and
#      Node.js to build the web interface.
#
# Defaults: programs in ~/.local/opt/lucida, settings in ~/.config/lucida/workbench.ini, case data
# in ~/.local/share/lucida, command ~/.local/bin/lucida, HTTPS on port 8443 for browsers on the
# network with sign-in, a systemd user service (or a background process where there is none).
# Upgrading keeps the settings and the case data. What needs an administrator (the NVIDIA driver,
# opening the firewall, starting at boot) is checked and reported, never changed.
set -euo pipefail

DEFAULT_REF="main"           # branches or tags tried in turn when no package or source is at hand
REPO="liorongoi/orensic-workbench"
UV_VERSION="0.13.6"          # pins the python-build-standalone release uv downloads (and checks)
PYTHON_SERIES="3.12"
ORT_GPU_VERSION="1.26.0"     # the last ONNX Runtime release built for CUDA 12 (driver R525 or newer)
NODE_SERIES="22"
# Static FFmpeg: BtbN's GPL build of the newest release branch (found through the GitHub API), then
# these in order if the API cannot be reached.
FFMPEG_BASE="https://github.com/BtbN/FFmpeg-Builds/releases/download/latest"
FFMPEG_FALLBACKS="$FFMPEG_BASE/ffmpeg-n8.1-latest-linux64-gpl-8.1.tar.xz
$FFMPEG_BASE/ffmpeg-n8.0-latest-linux64-gpl-8.0.tar.xz
$FFMPEG_BASE/ffmpeg-n7.1-latest-linux64-gpl-7.1.tar.xz
$FFMPEG_BASE/ffmpeg-master-latest-linux64-gpl.tar.xz
https://johnvansickle.com/ffmpeg/releases/ffmpeg-release-amd64-static.tar.xz"

XDG_DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
XDG_CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
APP="$HOME/.local/opt/lucida"
DATA="$XDG_DATA/lucida"
IMPORT=""
BIN="$HOME/.local/bin"
CONF_DIR="$XDG_CONF/lucida"
CONF="$CONF_DIR/workbench.ini"
UNIT_DIR="$XDG_CONF/systemd/user"
PORT=8443
NETWORK=lab
AUTH=accounts
HOSTS=""
PACKAGE=""
ONLINE=0
REF=""
SOURCE=""
GPU=1
SERVICE=auto
START=1
SELFTEST=1
ASSUME_YES=0
KEEP_CACHE=0
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/lucida-install"

usage() { sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; cat <<USAGE

Options:
  --package FILE|DIR  the offline package (default: the one next to this script)
  --online            allow internet downloads (building from source, or --package https://...)
  --source DIR        build from this Lucida source folder (needs --online for the downloads)
  --ref REF           with --online: the branch or tag to download from GitHub (default $DEFAULT_REF)
  --prefix DIR        programs folder (default ~/.local/opt/lucida)
  --data DIR          case data folder (default ~/.local/share/lucida); kept on upgrade and uninstall
  --import DIR        folder batch jobs and agents may read from (default <data>/import)
  --bin DIR           where the lucida command goes (default ~/.local/bin)
  --port N            port browsers connect to (default $PORT; 1024 or above without root)
  --hostname NAMES    extra names or addresses for the certificate, comma-separated
  --local-only        listen on 127.0.0.1 only, over plain HTTP
  --no-sign-in        do not require accounts
  --cpu-only          build with the CPU ONNX Runtime (smaller download; no NVIDIA libraries)
  --service MODE      auto (default), systemd (a systemd user service), background (lucida start), none
  --no-start          install, but do not start Lucida
  --skip-selftest     do not run the acceptance self-test at the end
  --keep-cache        keep the downloads in $CACHE for a faster reinstall
  -y, --yes           do not ask before continuing past warnings
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --package) PACKAGE="$2"; shift 2 ;;
    --online) ONLINE=1; shift ;;
    --source) SOURCE="$2"; shift 2 ;;
    --ref) REF="$2"; shift 2 ;;
    --prefix) APP="$2"; shift 2 ;;
    --data) DATA="$2"; shift 2 ;;
    --import) IMPORT="$2"; shift 2 ;;
    --bin) BIN="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --hostname) HOSTS="$2"; shift 2 ;;
    --local-only) NETWORK=local; shift ;;
    --no-sign-in) AUTH=none; shift ;;
    --cpu-only) GPU=0; shift ;;
    --service) SERVICE="$2"; shift 2 ;;
    --no-start) START=0; shift ;;
    --skip-selftest) SELFTEST=0; shift ;;
    --keep-cache) KEEP_CACHE=1; shift ;;
    -y|--yes) ASSUME_YES=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
done

say()  { printf '\n\033[1m== %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32mOK\033[0m    %s\n' "$*"; }
warn() { printf '  \033[33mWARN\033[0m  %s\n' "$*"; }
admin(){ printf '  \033[36mADMIN\033[0m %s\n' "$*"; ADMIN_NOTES="${ADMIN_NOTES}  - $*"$'\n'; }
die()  { printf '\n\033[31mInstallation stopped:\033[0m %s\n' "$*" >&2; exit 1; }
ADMIN_NOTES=""

# ---------------------------------------------------------------------------------------------
# Basic checks: an ordinary account, sane paths, the tools every Linux has
# ---------------------------------------------------------------------------------------------
if [ "$(id -u)" = 0 ]; then
  die "this installer is for an ordinary account (no root). As root, use install.sh from the offline package, which installs a system service."
fi
[ -n "${HOME:-}" ] && [ -d "$HOME" ] && [ -w "$HOME" ] || die "your home folder (\$HOME) is not set or not writable"
case "$PORT" in ''|*[!0-9]*) die "--port must be a number" ;; esac
[ "$PORT" -ge 1 ] && [ "$PORT" -le 65535 ] || die "--port must be between 1 and 65535"
case "$SERVICE" in auto|systemd|background|none) ;; *) die "--service must be auto, systemd, background or none" ;; esac
abspath() { case "$1" in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$PWD" "$1" ;; esac; }
APP="$(abspath "$APP")"; DATA="$(abspath "$DATA")"; BIN="$(abspath "$BIN")"
IMPORT="$(abspath "${IMPORT:-$DATA/import}")"
for d in "$APP" "$DATA"; do
  case "${d%/}" in ""|/|"$HOME"|/usr|/usr/*|/etc|/etc/*|/bin|/sbin|/lib*|/boot*|/proc*|/sys*|/dev*|/tmp|/var|/opt|/home) die "refusing to use $d" ;; esac
done
case "$DATA/" in "$APP/"*) die "the case data folder must not be inside the programs folder (an upgrade replaces the programs folder)" ;; esac
for t in tar gzip sha256sum awk sed; do command -v $t >/dev/null || die "the command $t is missing; it is part of every standard Linux, ask an administrator to add it"; done
fetch() {  # fetch URL FILE
  [ $ONLINE = 1 ] || die "internal: a download was attempted without --online"
  if command -v curl >/dev/null; then curl -fL --retry 4 --connect-timeout 20 -sS -o "$2" "$1"
  elif command -v wget >/dev/null; then wget -q --tries=4 -O "$2" "$1"
  else die "neither curl nor wget is installed, so nothing can be downloaded; use --package with the offline package instead"; fi
}
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
mkdir -p "$CACHE"
WORK="$(mktemp -d "$CACHE/work.XXXXXX")"
cleanup() { rm -rf "$WORK"; [ $KEEP_CACHE = 1 ] || rm -rf "$CACHE/downloads"; }
trap cleanup EXIT

# ---------------------------------------------------------------------------------------------
# Where Lucida comes from
# ---------------------------------------------------------------------------------------------
MODE=""
PKG=""
FROM_TARBALL=0
# No --package: look for the offline package beside this script, then in the current folder.
if [ -z "$PACKAGE" ] && [ -z "$SOURCE" ] && [ -z "$REF" ] && [ ! -d "$HERE/payload" ]; then
  for d in "$HERE" "$PWD"; do
    found="$(ls -1 "$d"/Lucida-*-linux-x86_64.tar.gz "$d"/Lucida-*-linux-x86_64.tar.gz.part00 2>/dev/null \
      | sed 's/\.part00$//' | sort -uV | tail -1 || true)"
    if [ -n "$found" ]; then PACKAGE="$found"; break; fi
  done
fi
# A package larger than 2 GB may come in pieces (.part00, .part01, ...): join them first.
if [ -n "$PACKAGE" ] && [ ! -e "$PACKAGE" ] && [ -f "$PACKAGE.part00" ]; then
  say "Joining the package pieces"
  cat "$PACKAGE".part[0-9][0-9] > "$WORK/$(basename "$PACKAGE")" || die "could not join $PACKAGE.part* (is the disk full?)"
  [ -f "$PACKAGE.sha256" ] && cp "$PACKAGE.sha256" "$WORK/"
  ok "joined $(ls "$PACKAGE".part[0-9][0-9] | wc -l) pieces"
  PACKAGE="$WORK/$(basename "$PACKAGE")"
fi
if [ -n "$PACKAGE" ]; then
  MODE=package
  case "$PACKAGE" in
    http://*|https://*)
      [ $ONLINE = 1 ] || die "--package $PACKAGE is an internet address; this server is offline. Copy the package file here and use --package FILE (or add --online if this computer has internet)"
      say "Downloading the package"
      fetch "$PACKAGE" "$WORK/package.tar.gz" || die "could not download $PACKAGE"
      if fetch "$PACKAGE.sha256" "$WORK/package.sha256" 2>/dev/null; then
        [ "$(cut -d' ' -f1 "$WORK/package.sha256")" = "$(sha256sum "$WORK/package.tar.gz" | cut -d' ' -f1)" ] \
          || die "the download does not match its published SHA-256; try again"
        ok "downloaded; matches its published SHA-256"
      else
        warn "no .sha256 published next to the package; the files inside are still checked"
      fi
      PACKAGE="$WORK/package.tar.gz" ;;
  esac
  if [ -d "$PACKAGE" ]; then
    PKG="$(cd "$PACKAGE" && pwd)"
  elif [ -f "$PACKAGE" ]; then
    if [ -f "$PACKAGE.sha256" ]; then
      (cd "$(dirname "$PACKAGE")" && sha256sum --quiet -c "$(basename "$PACKAGE").sha256") \
        || die "$PACKAGE does not match $PACKAGE.sha256; download it again"
      ok "$(basename "$PACKAGE") matches its .sha256"
    fi
    say "Unpacking the package"
    tar -C "$WORK" -xzf "$PACKAGE" || die "could not unpack $PACKAGE (is the disk full? it needs about 8 GB in $CACHE)"
    FROM_TARBALL=1
    PKG="$(find "$WORK" -mindepth 1 -maxdepth 2 -type d -name payload -printf '%h\n' | head -1)"
  else
    die "--package: $PACKAGE not found"
  fi
  [ -n "$PKG" ] && [ -d "$PKG/payload" ] || die "$PACKAGE is not a Lucida Linux package (no payload folder)"
elif [ -z "$SOURCE" ] && [ -z "$REF" ] && [ -d "$HERE/payload" ]; then
  MODE=package; PKG="$HERE"
else
  if [ $ONLINE = 0 ]; then
    die "no offline package found. Put Lucida-<version>-linux-x86_64.tar.gz (or its .part00, .part01, ... pieces)
in the same folder as this script ($HERE), or name it with --package FILE.
(To build from source on a computer WITH internet, add --online.)"
  fi
  MODE=source
  if [ -z "$SOURCE" ] && [ -z "$REF" ] && [ -f "$HERE/../../backend/pyproject.toml" ]; then
    SOURCE="$(cd "$HERE/../.." && pwd)"
  fi
fi

if [ $MODE = package ]; then
  VERSION="$(sed -n '1s/^Lucida \([^ ]*\).*/\1/p' "$PKG/payload/BUILDINFO.txt")"
  say "Lucida $VERSION from the offline package: checking its files"
  if [ -f "$PKG/PACKAGE.SHA256SUMS" ]; then
    (cd "$PKG" && sha256sum --quiet -c PACKAGE.SHA256SUMS) || die "the package files are damaged (PACKAGE.SHA256SUMS); download it again"
  fi
  (cd "$PKG/payload" && sha256sum --quiet -c SHA256SUMS) || die "the package files are damaged (payload/SHA256SUMS); download it again"
  ok "every file matches its SHA-256"
  [ -f "$PKG/payload/uninstall-user.sh" ] && grep -q USER_INSTALL "$PKG/payload/bin/lucida" \
    || die "this package is older than the installation without root; use a newer package, or run this script without --package to build from source"
fi

# ---------------------------------------------------------------------------------------------
# Checks: nothing changed yet
# ---------------------------------------------------------------------------------------------
say "Checking this computer"
mem_gb=$(( $(awk '/MemTotal/ {print $2}' /proc/meminfo) / 1024 / 1024 ))
threads=$(nproc)
[ "$(uname -m)" = x86_64 ] && ok "processor architecture: x86_64" || die "processor architecture $(uname -m): Lucida for Linux is built for x86_64"
glibc="$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}')"
if [ -n "$glibc" ] && [ "$(printf '%s\n2.34\n' "$glibc" | sort -V | head -1)" = 2.34 ]; then ok "C library: glibc $glibc"
else die "C library: glibc ${glibc:-unknown}; 2.34 or newer is needed (Ubuntu 22.04 or newer, Red Hat 9 or newer)"; fi
ok "memory: ${mem_gb} GB, ${threads} processor threads"
[ $mem_gb -ge 30 ] || warn "64 GB of memory is recommended; with ${mem_gb} GB only smaller cases are practical"
probe="$APP"; while [ ! -d "$probe" ]; do probe="$(dirname "$probe")"; done
need_gb=8; [ $MODE = source ] && need_gb=14
free_gb=$(( $(df -Pk "$probe" | awk 'NR==2 {print $4}') / 1024 / 1024 ))
[ $free_gb -ge $need_gb ] && ok "free disk for programs ($probe): ${free_gb} GB" \
  || die "free disk for programs ($probe): ${free_gb} GB; at least $need_gb GB is needed (choose another place with --prefix)"
probe="$DATA"; while [ ! -d "$probe" ]; do probe="$(dirname "$probe")"; done
dfree=$(( $(df -Pk "$probe" | awk 'NR==2 {print $4}') / 1024 / 1024 ))
[ $dfree -ge 50 ] && ok "free disk for case data ($probe): ${dfree} GB" \
  || warn "free disk for case data ($probe): ${dfree} GB; evidence and derived video need room (put the data elsewhere with --data)"
if [ "$PORT" -lt 1024 ]; then
  start="$(cat /proc/sys/net/ipv4/ip_unprivileged_port_start 2>/dev/null || echo 1024)"
  [ "$PORT" -ge "$start" ] || die "port $PORT is below 1024, which only root may open; use 1024 or above (default 8443)"
fi
if command -v ss >/dev/null && ss -Hltn "sport = :$PORT" 2>/dev/null | grep -q .; then
  if [ -x "$BIN/lucida" ] && "$BIN/lucida" status >/dev/null 2>&1; then ok "port $PORT is used by your running Lucida (stopped for the upgrade)"
  else die "port $PORT is already in use by another program; choose another with --port"; fi
else
  ok "port $PORT is free"
fi

# Things only an administrator can change: reported, never attempted.
GPU_OK=0
if command -v nvidia-smi >/dev/null && nvidia-smi >/dev/null 2>&1; then
  drv="$(nvidia-smi --query-gpu=driver_version --format=csv,noheader | head -1)"
  gname="$(nvidia-smi --query-gpu=name --format=csv,noheader | head -1)"
  ok "NVIDIA driver $drv; card $gname"
  if [ "$(printf '%s\n525\n' "$drv" | sort -V | head -1)" != 525 ]; then
    admin "the NVIDIA driver $drv is too old for CUDA 12 (525 or newer is needed; 550+ recommended); models run on the CPU until it is updated"
  else
    GPU_OK=1
    [ "$(printf '%s\n550\n' "$drv" | sort -V | head -1)" = 550 ] \
      || warn "driver $drv works, but 550 or newer is recommended for the L40S (an administrator updates it)"
  fi
  case "$gname" in *L40S*) ok "the card is an NVIDIA L40S (48 GB): two GPU jobs at once, CUDA 12 and cuDNN 9 kernels for its Ada architecture" ;; esac
  mig="$(nvidia-smi --query-gpu=mig.mode.current --format=csv,noheader 2>/dev/null | head -1)"
  [ "$mig" = Enabled ] && warn "MIG mode is on; Lucida uses the first GPU instance only"
  bad=""
  for n in /dev/nvidiactl /dev/nvidia0 /dev/nvidia-uvm; do
    if [ ! -e "$n" ]; then bad="$bad $n (missing)"; elif [ ! -r "$n" ] || [ ! -w "$n" ]; then bad="$bad $n (no access)"; fi
  done
  if [ -z "$bad" ]; then ok "you can open the graphics card devices"
  else
    GPU_OK=0
    case "$bad" in *missing*) admin "graphics card device$bad: an administrator runs once after each boot 'sudo nvidia-modprobe -u -c=0', or permanently 'sudo systemctl enable --now nvidia-persistenced'" ;;
      *) admin "graphics card device$bad: an administrator adds you to the card's groups: sudo usermod -aG video,render $(id -un) (then log out and in)" ;; esac
  fi
  pm="$(nvidia-smi --query-gpu=persistence_mode --format=csv,noheader | head -1)"
  [ "$pm" = Enabled ] || warn "GPU persistence mode is off (the first model load after idle is slower; an administrator can enable nvidia-persistenced)"
elif command -v nvidia-smi >/dev/null; then
  admin "nvidia-smi cannot talk to the NVIDIA driver (a reboot after a driver install is needed, or the Secure Boot key is not enrolled); models run on the CPU"
elif [ -e /proc/driver/nvidia/version ] || { command -v lspci >/dev/null && lspci | grep -i nvidia | grep -qiE 'vga|3d|display'; }; then
  admin "an NVIDIA card is present but its driver is not installed; an administrator installs it (R525 or newer, 550+ recommended); models run on the CPU until then"
else
  warn "no NVIDIA graphics card or driver found: Lucida works, with the models on the CPU"
fi
[ $GPU = 0 ] && warn "--cpu-only: the models will run on the CPU"

if [ $ASSUME_YES = 0 ] && [ -t 0 ] && [ -n "$ADMIN_NOTES" ]; then
  read -r -p "  Some items need an administrator (ADMIN above); Lucida works meanwhile. Continue? [Y/n] " a
  case "$a" in n|N|no|NO) die "stopped at your request" ;; esac
fi

# ---------------------------------------------------------------------------------------------
# Build the programs (source mode): every download goes in your cache, every file in your home
# ---------------------------------------------------------------------------------------------
STAGE="$WORK/app"
if [ $MODE = source ]; then
  DL="$CACHE/downloads"; mkdir -p "$DL"
  if [ -z "$SOURCE" ]; then
    say "Downloading the Lucida source"
    got=""
    for r in ${REF:-$DEFAULT_REF}; do
      if fetch "https://codeload.github.com/$REPO/tar.gz/$r" "$WORK/source.tar.gz" 2>/dev/null; then got="$r"; break; fi
    done
    [ -n "$got" ] || die "could not download the source of ${REF:-$DEFAULT_REF} from github.com (no internet? use --package with the offline package)"
    REF="$got"
    mkdir -p "$WORK/source" && tar -C "$WORK/source" --strip-components=1 -xzf "$WORK/source.tar.gz"
    SOURCE="$WORK/source"
    ok "downloaded $REF"
  fi
  SOURCE="$(cd "$SOURCE" && pwd)"
  [ -f "$SOURCE/backend/pyproject.toml" ] || die "$SOURCE is not the Lucida source (no backend/pyproject.toml)"
  [ -f "$SOURCE/deploy/linux/lucida" ] && grep -q USER_INSTALL "$SOURCE/deploy/linux/lucida" \
    || die "this Lucida version ($SOURCE) has no Linux support without root yet; use --ref with a newer branch"
  VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$SOURCE/backend/pyproject.toml" | head -1)"
  commit="$(git -C "$SOURCE" rev-parse HEAD 2>/dev/null || echo "${REF:-local source}")"

  say "Lucida $VERSION: private Python $PYTHON_SERIES"
  uvdir="$DL/uv-$UV_VERSION"
  if [ ! -x "$uvdir/uv" ]; then
    f="uv-x86_64-unknown-linux-gnu.tar.gz"
    fetch "https://github.com/astral-sh/uv/releases/download/$UV_VERSION/$f" "$WORK/$f" || die "could not download uv"
    fetch "https://github.com/astral-sh/uv/releases/download/$UV_VERSION/$f.sha256" "$WORK/$f.sha256" || die "could not download uv's SHA-256"
    [ "$(awk '{print $1}' "$WORK/$f.sha256")" = "$(sha256sum "$WORK/$f" | cut -d' ' -f1)" ] || die "uv does not match its published SHA-256"
    mkdir -p "$uvdir" && tar -C "$uvdir" --strip-components=1 -xzf "$WORK/$f"
  fi
  UV="$uvdir/uv"
  export UV_PYTHON_INSTALL_DIR="$WORK/uv-python" UV_CACHE_DIR="$DL/uv-cache" UV_NO_CONFIG=1
  "$UV" python install --no-bin "$PYTHON_SERIES" >/dev/null 2>&1 || "$UV" python install --no-bin "$PYTHON_SERIES"
  uvpy="$("$UV" python find --managed-python "$PYTHON_SERIES")"
  pyroot="$(cd "$(dirname "$(readlink -f "$uvpy")")/.." && pwd)"
  mkdir -p "$STAGE"
  cp -a "$pyroot" "$STAGE/python"
  find "$STAGE/python/lib" -maxdepth 2 -name EXTERNALLY-MANAGED -delete
  PY="$STAGE/python/bin/python3"
  python_full="$("$PY" -c 'import sys; print(sys.version.split()[0])')"
  ok "Python $python_full (python-build-standalone, checked by uv $UV_VERSION)"

  say "Python libraries$( [ $GPU = 1 ] && echo ", ONNX Runtime $ORT_GPU_VERSION for CUDA 12 with the CUDA and cuDNN libraries" ) (several GB)"
  mapfile -t deps < <("$UV" run --no-project --python "$PY" --with packaging python -I - "$SOURCE/backend/pyproject.toml" "$GPU" <<'PY'
import sys, tomllib
from packaging.requirements import Requirement
env = {"sys_platform": "linux", "platform_system": "Linux", "python_version": "3.12", "implementation_name": "cpython",
       "platform_machine": "x86_64", "os_name": "posix", "extra": ""}
for spec in tomllib.load(open(sys.argv[1], "rb"))["project"]["dependencies"]:
    r = Requirement(spec)
    if r.marker and not r.marker.evaluate(env):
        continue
    if r.name.lower() == "onnxruntime" and sys.argv[2] == "1":
        continue  # replaced by onnxruntime-gpu, which provides the same module
    r.marker = None
    print(str(r))
PY
)
  [ ${#deps[@]} -gt 0 ] || die "could not read the dependency list from pyproject.toml"
  ort=(); [ $GPU = 1 ] && ort=("onnxruntime-gpu[cuda,cudnn]==$ORT_GPU_VERSION")
  "$UV" pip install --quiet --python "$PY" --break-system-packages --only-binary=:all: --link-mode=copy \
      "${deps[@]}" "${ort[@]}" || die "installing the Python libraries failed (see above)"
  "$UV" pip install --quiet --python "$PY" --break-system-packages --no-deps --reinstall --link-mode=copy \
      --no-build-isolation-package lucida-forensic "$SOURCE/backend" 2>/dev/null \
    || "$UV" pip install --quiet --python "$PY" --break-system-packages --no-deps --reinstall --link-mode=copy "$SOURCE/backend" \
    || die "installing Lucida itself failed (see above)"
  "$PY" -I -c "import onnxruntime as o, forensic, cv2, numpy; print('  ONNX Runtime', o.__version__, ', '.join(o.get_available_providers()))"
  if [ $GPU = 1 ]; then
    "$PY" -I -c "import onnxruntime as o, sys; sys.exit('CUDAExecutionProvider' not in o.get_available_providers())" \
      || die "the GPU build of ONNX Runtime did not install"
  fi
  ok "every library installed in the private Python"

  say "FFmpeg (static build)"
  mkdir -p "$STAGE/ffmpeg"
  ff_src=""
  newest=""
  if fetch "https://api.github.com/repos/BtbN/FFmpeg-Builds/releases/latest" "$WORK/ff.json" 2>/dev/null; then
    newest="$(grep -o '"browser_download_url": *"[^"]*ffmpeg-n[0-9.]*-latest-linux64-gpl-[0-9.]*\.tar\.xz"' "$WORK/ff.json" \
      | sed 's/.*"\(https[^"]*\)"/\1/' | sort -V | tail -1 || true)"
  fi
  FFMPEG_URLS="$newest${newest:+$'\n'}$FFMPEG_FALLBACKS"
  while read -r u; do
    [ -n "$u" ] || continue
    f="$DL/$(basename "$u")"
    if [ -s "$f" ] || fetch "$u" "$f.part" 2>/dev/null; then
      [ -s "$f" ] || mv "$f.part" "$f"
      rm -rf "$WORK/ff" && mkdir -p "$WORK/ff"
      if tar -C "$WORK/ff" -xJf "$f" 2>/dev/null; then ff_src="$u"; break; fi
      rm -f "$f"
    fi
    rm -f "$f.part"
  done <<< "$FFMPEG_URLS"
  [ -n "$ff_src" ] || die "could not download a static FFmpeg (tried: $(echo $FFMPEG_URLS))"
  for b in ffmpeg ffprobe; do
    src="$(find "$WORK/ff" -type f -name "$b" -perm -u+x | head -1)"
    [ -n "$src" ] || die "$b is missing from the FFmpeg download"
    install -m 0755 "$src" "$STAGE/ffmpeg/$b"
  done
  find "$WORK/ff" -maxdepth 3 -type f \( -iname 'LICENSE*' -o -iname 'COPYING*' -o -iname 'README*' \) -exec cp {} "$STAGE/ffmpeg/" \;
  ff_version="$("$STAGE/ffmpeg/ffmpeg" -hide_banner -version | head -1)"
  ff_sha="$(sha256sum "$f" | cut -d' ' -f1)"
  ok "$ff_version"

  say "Web interface"
  node_bin=""
  if command -v node >/dev/null && [ "$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)" -ge 20 ]; then
    node_bin="$(dirname "$(command -v node)")"; ok "using your Node.js $(node --version)"
  else
    sums="$WORK/node-sums.txt"
    fetch "https://nodejs.org/dist/latest-v$NODE_SERIES.x/SHASUMS256.txt" "$sums" || die "could not reach nodejs.org"
    nf="$(awk '/linux-x64\.tar\.xz$/ {print $2}' "$sums" | head -1)"
    [ -n "$nf" ] || die "no Node.js $NODE_SERIES for linux-x64 listed on nodejs.org"
    if [ ! -s "$DL/$nf" ]; then fetch "https://nodejs.org/dist/latest-v$NODE_SERIES.x/$nf" "$DL/$nf" || die "could not download $nf"; fi
    [ "$(awk -v f="$nf" '$2 == f {print $1}' "$sums")" = "$(sha256sum "$DL/$nf" | cut -d' ' -f1)" ] || { rm -f "$DL/$nf"; die "Node.js does not match its SHA-256; run again"; }
    mkdir -p "$WORK/node" && tar -C "$WORK/node" --strip-components=1 -xJf "$DL/$nf"
    node_bin="$WORK/node/bin"; ok "Node.js ${nf%-linux-x64.tar.xz} (used for the build only, not installed)"
  fi
  # The help pages import README.md and docs/ from the source, so they are copied alongside.
  mkdir -p "$WORK/tree"
  cp -a "$SOURCE/frontend" "$SOURCE/docs" "$SOURCE/README.md" "$WORK/tree/"
  rm -rf "$WORK/tree/frontend/node_modules" "$WORK/tree/frontend/dist"
  (cd "$WORK/tree/frontend" && PATH="$node_bin:$PATH" npm_config_cache="$DL/npm-cache" npm ci --no-audit --no-fund --loglevel=error >/dev/null \
     && PATH="$node_bin:$PATH" npm run build --silent >/dev/null) || die "building the web interface failed"
  mkdir -p "$STAGE/frontend" && cp -r "$WORK/tree/frontend/dist" "$STAGE/frontend/dist"
  ok "built"

  say "Launcher, commands, docs"
  mkdir -p "$STAGE/launcher" "$STAGE/bin" "$STAGE/docs" "$STAGE/licences" "$STAGE/systemd"
  cp "$SOURCE/deploy/windows/launcher/workbench_launcher.py" "$STAGE/launcher/"
  install -m 0755 "$SOURCE/deploy/linux/lucida" "$STAGE/bin/lucida"
  install -m 0755 "$SOURCE/deploy/linux/check-server.sh" "$STAGE/bin/check-server.sh"
  install -m 0755 "$SOURCE/deploy/linux/check-prereqs.sh" "$STAGE/bin/check-prereqs.sh"
  install -m 0755 "$SOURCE/deploy/linux/uninstall-user.sh" "$STAGE/uninstall-user.sh"
  cp "$SOURCE/deploy/linux/lucida-user.service" "$STAGE/systemd/lucida-user.service"
  cp "$SOURCE/README.md" "$STAGE/docs/" && cp -r "$SOURCE/docs/." "$STAGE/docs/"
  "$PY" -I -c "
import importlib.metadata as m
print('Python packages installed with Lucida (name, version)'); print()
for d in sorted(m.distributions(), key=lambda d: d.metadata['Name'].lower()):
    print('%-32s %s' % (d.metadata['Name'], d.version))" > "$STAGE/licences/python-packages.txt"
  cp "$STAGE/python/lib/python$PYTHON_SERIES/LICENSE.txt" "$STAGE/licences/python-LICENSE.txt" 2>/dev/null || true
  "$PY" -I -m compileall -f -q -j 0 --invalidation-mode unchecked-hash "$STAGE/python/lib" >/dev/null 2>&1 || true
  "$PY" -I -m compileall -f -q --invalidation-mode unchecked-hash "$STAGE/launcher" >/dev/null 2>&1 || true
  cat > "$STAGE/BUILDINFO.txt" <<INFO
Lucida $VERSION for Linux x86_64 ($( [ $GPU = 1 ] && echo "NVIDIA GPU through CUDA 12" || echo "CPU only" )), built by install-user.sh without root
Built:    $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(uname -n), $(. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-Linux}")
Commit:   $commit
Python:   $python_full, python-build-standalone via uv $UV_VERSION
ONNX:     $( [ $GPU = 1 ] && echo "onnxruntime-gpu $ORT_GPU_VERSION (CUDA 12, cuDNN 9; needs NVIDIA driver R525 or newer)" || echo "onnxruntime (CPU)" )
FFmpeg:   $ff_version, from $ff_src, sha256 $ff_sha
INFO
  "$PY" -I - "$STAGE" <<'PY'
import hashlib, os, sys
root = sys.argv[1]
lines, sizes = [], []
for d, dirs, files in os.walk(root):
    for f in files:
        p = os.path.join(d, f)
        rel = os.path.relpath(p, root)
        if rel in ("SHA256SUMS", "FILESIZES") or (os.path.islink(p) and not os.path.exists(p)):
            continue
        h = hashlib.sha256()
        with open(p, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
        lines.append(f"{h.hexdigest()}  {rel}")
        sizes.append(f"{os.path.getsize(p)}  {rel}")
key = lambda l: l.split("  ", 1)[1]
open(os.path.join(root, "SHA256SUMS"), "w").write("\n".join(sorted(lines, key=key)) + "\n")
open(os.path.join(root, "FILESIZES"), "w").write("\n".join(sorted(sizes, key=key)) + "\n")
print(f"  {len(lines)} files recorded in SHA256SUMS")
PY
else
  STAGE="$PKG/payload"
fi

# ---------------------------------------------------------------------------------------------
# Install: stop the old one, replace the programs, keep settings and data
# ---------------------------------------------------------------------------------------------
if [ -x "$APP/bin/lucida" ] && [ -f "$APP/.lucida-user-install" ]; then
  if "$APP/bin/lucida" status >/dev/null 2>&1; then
    say "Stopping the running Lucida for the upgrade"
    "$APP/bin/lucida" stop >/dev/null 2>&1 || true
    ok "stopped"
  fi
fi

say "Programs in $APP"
if [ -e "$APP" ]; then
  [ -f "$APP/.lucida-user-install" ] || [ -z "$(ls -A "$APP")" ] || die "$APP exists and is not a Lucida installation; choose another --prefix"
  old="$(head -1 "$APP/BUILDINFO.txt" 2>/dev/null || true)"
  [ -n "$old" ] && ok "replacing: $old"
fi
mkdir -p "$(dirname "$APP")"
new="$APP.new.$$"
rm -rf "$new"
if [ $MODE = source ] || [ $FROM_TARBALL = 1 ]; then mv "$STAGE" "$new"; else cp -a "$STAGE/." "$new/" 2>/dev/null || { mkdir -p "$new" && cp -a "$STAGE/." "$new/"; }; fi
# Clear the old runtime, so no file from an older version is left behind.
rm -rf "$APP"
mv "$new" "$APP"
touch "$APP/.lucida-user-install" "$APP/.lucida-install"
chmod -R go-w "$APP"
mkdir -p "$BIN"
ln -sfn "$APP/bin/lucida" "$BIN/lucida"
ok "installed $(wc -l < "$APP/SHA256SUMS") files; command: $BIN/lucida"
case ":$PATH:" in
  *":$BIN:"*) ;;
  *)
    line="export PATH=\"$BIN:\$PATH\"  # added by Lucida install-user.sh"
    if ! grep -qsF "$line" "$HOME/.profile"; then printf '\n%s\n' "$line" >> "$HOME/.profile"; fi
    if [ -f "$HOME/.bashrc" ] && ! grep -qsF "$line" "$HOME/.bashrc"; then printf '\n%s\n' "$line" >> "$HOME/.bashrc"; fi
    warn "$BIN was not on your PATH; added it to ~/.profile (open a new terminal, or type: export PATH=\"$BIN:\$PATH\")" ;;
esac

say "Settings in $CONF"
mkdir -p "$CONF_DIR" && chmod 0700 "$CONF_DIR"
if [ -f "$CONF" ]; then
  ok "kept your existing settings (upgrade)"
  DATA="$(sed -n 's/^data_dir *= *//p' "$CONF" | head -1)"; DATA="${DATA:-$XDG_DATA/lucida}"
  IMPORT="$(sed -n 's/^import_dir *= *//p' "$CONF" | head -1)"; IMPORT="${IMPORT:-$DATA/import}"
  PORT="$(sed -n 's/^port *= *//p' "$CONF" | head -1)"; PORT="${PORT:-8443}"
  NETWORK="$(sed -n 's/^network *= *//p' "$CONF" | head -1)"; NETWORK="${NETWORK:-local}"
else
  workers=$(( mem_gb / 16 )); [ $workers -lt 1 ] && workers=1
  half=$(( threads / 2 )); [ $half -lt 1 ] && half=1
  [ $workers -gt $half ] && workers=$half
  gpu_mb=0
  if [ $GPU_OK = 1 ]; then gpu_mb=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits | head -1 | tr -dc 0-9); fi
  gpu_jobs=1; [ "${gpu_mb:-0}" -ge 40000 ] && gpu_jobs=2
  {
    echo "; Lucida settings (installation without root). Restart after a change: lucida restart"
    echo "; Every key is described in $APP/docs/deployment.md."
    echo "[workbench]"
    echo "data_dir = $DATA"
    echo "import_dir = $IMPORT"
    echo "port = $PORT"
    echo "; lab = browsers on other computers connect over HTTPS; local = this computer only"
    echo "network = $NETWORK"
    [ "$NETWORK" = local ] && echo "host = 127.0.0.1"
    echo "; accounts = sign-in with roles and per-case membership (the first visitor creates the administrator)"
    [ "$AUTH" = accounts ] && echo "auth = accounts" || echo "; auth = accounts"
    [ -n "$HOSTS" ] && echo "allowed_hosts = $HOSTS" || echo "; allowed_hosts = lucida.lab.local"
    echo "; Sized for this computer: ${mem_gb} GB RAM, ${threads} threads, GPU memory ${gpu_mb} MB"
    echo "job_workers = $workers"
    echo "gpu_jobs = $gpu_jobs"
    echo "ai_device = auto"
  } > "$CONF"
  chmod 0600 "$CONF"
  ok "wrote $CONF (job_workers = $workers, gpu_jobs = $gpu_jobs)"
fi

say "Case data in $DATA"
mkdir -p "$DATA" "$IMPORT" "$DATA/logs"
chmod 0700 "$DATA"
ok "only your account can open it; copy files to import into $IMPORT"

# ---------------------------------------------------------------------------------------------
# How Lucida runs: a systemd user service, or a background process
# ---------------------------------------------------------------------------------------------
UNIT="$UNIT_DIR/lucida.service"
have_user_systemd=0
systemctl --user show-environment >/dev/null 2>&1 && have_user_systemd=1
if [ "$SERVICE" = auto ]; then
  [ $have_user_systemd = 1 ] && SERVICE=systemd || SERVICE=background
fi
[ "$SERVICE" = systemd ] && [ $have_user_systemd = 0 ] && die "--service systemd: your systemd user service manager is not running (log in directly or over ssh rather than with su; or use --service background)"
say "Running Lucida"
if [ "$SERVICE" = systemd ]; then
  mkdir -p "$UNIT_DIR"
  sed -e "s#@APP_DIR@#$APP#g" -e "s#@CONFIG@#$CONF#g" "$APP/systemd/lucida-user.service" > "$UNIT"
  systemctl --user daemon-reload
  systemctl --user enable lucida >/dev/null 2>&1
  ok "systemd user service: $UNIT (enabled)"
  linger="$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null || true)"
  if [ "$linger" != yes ]; then
    loginctl enable-linger "$(id -un)" </dev/null >/dev/null 2>&1 || true
    linger="$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null || true)"
  fi
  if [ "$linger" = yes ]; then ok "lingering is on: Lucida keeps running after you log out, and starts at boot"
  else admin "lingering is off, so Lucida stops when you log out and does not start at boot; an administrator turns it on once with: sudo loginctl enable-linger $(id -un)"; fi
else
  rm -f "$UNIT"
  [ $have_user_systemd = 1 ] && systemctl --user daemon-reload 2>/dev/null || true
  if [ "$SERVICE" = background ]; then
    ok "no user service manager here: Lucida runs as a background process (lucida start / stop / status)"
    if command -v crontab >/dev/null; then
      entry="@reboot $APP/bin/lucida start >/dev/null 2>&1  # Lucida"
      if (crontab -l 2>/dev/null | grep -v '# Lucida$'; echo "$entry") | crontab - 2>/dev/null; then ok "starts at boot through your crontab (@reboot)"
      else admin "your crontab cannot be changed, so Lucida does not start at boot; start it with: lucida start"; fi
    else
      admin "no cron here, so Lucida does not start at boot; start it after a reboot with: lucida start"
    fi
  else
    ok "--service none: start Lucida yourself with: lucida server (foreground) or lucida start"
  fi
fi

if [ "$NETWORK" = lab ]; then
  if command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd --list-ports 2>/dev/null | grep -qw "$PORT/tcp" \
      || admin "firewalld is on: for other PCs to reach Lucida an administrator opens the port: sudo firewall-cmd --permanent --add-port=$PORT/tcp && sudo firewall-cmd --reload"
  elif grep -qs '^ENABLED=yes' /etc/ufw/ufw.conf; then
    grep -qs "^### tuple ### allow tcp $PORT " /etc/ufw/user.rules \
      || admin "ufw is on: for other PCs to reach Lucida an administrator opens the port: sudo ufw allow $PORT/tcp"
  fi
fi

if [ $START = 0 ] || [ "$SERVICE" = none ]; then
  say "Installed, not started"
  echo "  Start it with: lucida start"
else
  say "Starting Lucida"
  "$APP/bin/lucida" start >/dev/null
  scheme=http; [ "$NETWORK" = lab ] && scheme=https
  ca="$DATA/tls/workbench-ca.crt"
  up=0
  for _ in $(seq 1 120); do
    if LUCIDA_CONFIG="$CONF" "$APP/python/bin/python3" -I - "$scheme://127.0.0.1:$PORT/api/health" "$ca" <<'PY' 2>/dev/null
import os, ssl, sys, urllib.request
url, ca = sys.argv[1], sys.argv[2]
ctx = ssl.create_default_context(cafile=ca) if url.startswith("https") else None
if ctx is not None and not os.path.exists(ca):
    sys.exit(1)
urllib.request.urlopen(url, timeout=2, context=ctx).read()
PY
    then up=1; break; fi
    "$APP/bin/lucida" status >/dev/null 2>&1 || { sleep 2; "$APP/bin/lucida" status >/dev/null 2>&1 || break; }
    sleep 1
  done
  if [ $up = 0 ]; then
    if [ "$SERVICE" = systemd ]; then journalctl --user -u lucida -n 40 --no-pager 2>/dev/null || true
    else tail -n 40 "$DATA/logs/server.log" 2>/dev/null || true; fi
    die "Lucida did not answer on port $PORT (log above; also: lucida log)"
  fi
  ok "Lucida is running and answers on $scheme://127.0.0.1:$PORT"
fi

if [ $SELFTEST = 1 ]; then
  say "Acceptance self-test (a few minutes)"
  if "$APP/bin/lucida" selftest; then ok "self-test passed (log in $DATA/logs)"; else warn "the self-test FAILED; see its output above and the guide's troubleshooting section"; fi
  say "Graphics card"
  "$APP/bin/lucida" gpu || warn "the models run on the CPU (see the ADMIN items, if any)"
fi

say "Done: Lucida $VERSION, installed without root"
if [ "$NETWORK" = lab ] && [ -f "$DATA/tls/workbench-ca.crt" ]; then
  fp="$("$APP/bin/lucida" ca 2>/dev/null | sed -n 's/^SHA-256 fingerprint: *//p')"
  echo "  Open Lucida in Chrome on an examiner PC at:"
  for a in $(hostname -I 2>/dev/null); do case "$a" in *:*) ;; *) echo "      https://$a:$PORT" ;; esac; done
  echo "      https://$(timeout 3 hostname -f 2>/dev/null || hostname):$PORT"
  echo
  echo "  First install the certificate authority on each examiner PC (once):"
  echo "      $DATA/tls/workbench-ca.crt"
  echo "      SHA-256 $fp"
  [ "$AUTH" = accounts ] && echo "  The first person to open Lucida creates the administrator account."
elif [ "$NETWORK" = local ]; then
  echo "  Open http://127.0.0.1:$PORT on this computer."
fi
if [ -n "$ADMIN_NOTES" ]; then
  echo
  echo "  Lucida works now. These need an administrator (nothing was changed for them):"
  printf '%s' "$ADMIN_NOTES"
fi
echo
echo "  Commands: lucida status | start | stop | restart | log | selftest | gpu | ca | check"
echo "  Settings: $CONF    Case data: $DATA"
echo "  Uninstall: lucida uninstall   (keeps the case data unless --purge)"
