#!/usr/bin/env bash
# Build the full edition and install for the current Linux desktop user.
set -euo pipefail

die() {
  printf 'StreamClock: %s\n' "$*" >&2
  exit 1
}

[[ $# == 0 || ( $# == 1 && $1 == --update ) ]] || die "usage: $0 [--update]"
[[ $(uname -s) == Linux ]] || die "this installer is for Linux"
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

bin_dir=${STREAM_CLOCK_BIN_DIR:-"$HOME/.local/bin"}
data_home=${XDG_DATA_HOME:-"$HOME/.local/share"}
for dir in "$bin_dir" "$data_home"; do
  [[ "$dir" == /* ]] || die "install paths must be absolute"
  # Do not let desktop launchers reinterpret quotes, escapes or field codes.
  case "$dir" in
    *[$'\r\n\t']*|*'%'*|*'"'*|*\\*|*'$'*|*'`'*) die "unsupported desktop entry path: $dir" ;;
  esac
done
binary="$bin_dir/stream-clock"
icon="$data_home/stream-clock/icon_1024.png"
desktop="$data_home/applications/stream-clock.desktop"

# Read the exact executable Cargo produced, even with a custom target directory.
built=$(cargo build --release --locked --message-format=json-render-diagnostics |
  python3 -c '
import json, sys
for line in sys.stdin:
    row = json.loads(line)
    if row["reason"] == "compiler-artifact" and row["target"]["name"] == "stream-clock" and row["executable"]:
        print(row["executable"])
')
[[ -x "$built" && -f "$built" ]] || die "could not locate the built executable"
[[ $(LC_ALL=C file -b -- "$built") == *ELF*executable* ]] || die "expected a Linux executable"

mkdir -p -- "$bin_dir" "${icon%/*}" "${desktop%/*}"
staged=()
cleanup() {
  rm -f -- "${staged[@]}"
}
trap cleanup EXIT
staged+=("$(mktemp "$bin_dir/.stream-clock.XXXXXXXX")")
staged+=("$(mktemp "${icon%/*}/.stream-clock.XXXXXXXX")")
staged+=("$(mktemp "${desktop%/*}/.stream-clock.XXXXXXXX.desktop")")
install -m 0755 -- "$built" "${staged[0]}"
install -m 0644 -- assets/icon/icon_1024.png "${staged[1]}"
cat >"${staged[2]}" <<EOF
[Desktop Entry]
Type=Application
Name=StreamClock
Comment=Digital clock overlay with stopwatch and timecode support
Comment[ja]=配信用時計・ストップウォッチ
Exec="$binary"
Icon=$icon
Terminal=false
Categories=Utility;
StartupWMClass=stream-clock
X-StreamClock-Installer=1
EOF
chmod 0644 -- "${staged[2]}"
if command -v desktop-file-validate >/dev/null; then
  desktop-file-validate "${staged[2]}"
fi

# Check every destination before publishing anything. Preserve app.ron and
# never follow symlinks or overwrite an unrelated installation on update.
dest=("$binary" "$icon" "$desktop")
for i in "${!dest[@]}"; do
  path=${dest[i]}
  [[ ! -L "$path" && ( ! -e "$path" || -f "$path" ) ]] || die "unexpected destination: $path"
  if [[ -e "$path" ]] && ! cmp -s -- "${staged[i]}" "$path"; then
    if [[ ${1:-} != --update || ! -f "$desktop" || -L "$desktop" ]] ||
       ! grep -Fxq 'X-StreamClock-Installer=1' "$desktop" ||
       ! grep -Fxq "Exec=\"$binary\"" "$desktop" ||
       ! grep -Fxq "Icon=$icon" "$desktop"; then
      die "refusing to overwrite $path (use --update for a previous installation)"
    fi
  fi
done
for i in "${!dest[@]}"; do
  path=${dest[i]}
  if [[ ! -e "$path" ]]; then
    ln -T -- "${staged[i]}" "$path"
  elif ! cmp -s -- "${staged[i]}" "$path"; then
    [[ ${1:-} == --update ]] || die "destination changed: $path"
    mv -T --backup=numbered -- "${staged[i]}" "$path"
  fi
done
printf 'Installed %s\nKDE menu entry: %s\n' "$binary" "$desktop"
