#!/bin/bash
set -euo pipefail

export TMPDIR="${XDG_RUNTIME_DIR}/app/${FLATPAK_ID}"
mkdir -p "${TMPDIR}"

LARK_DIR="/app/extra/lark"
export LARK_WRAPPER="${LARK_DIR}/bytedance-lark"

if [[ -n "${LD_LIBRARY_PATH:-}" ]]; then
  export LD_LIBRARY_PATH="${LARK_DIR}:${LARK_DIR}/lib:${LD_LIBRARY_PATH}"
else
  export LD_LIBRARY_PATH="${LARK_DIR}:${LARK_DIR}/lib"
fi

export GNOME_DISABLE_CRASH_DIALOG=SET_BY_GOOGLE_CHROME
export CHROME_DESKTOP="com.larksuite.suite.desktop"

# With the Wayland socket, Electron runs as a native Wayland client, and
# Chromium only accepts input method commits there when the Wayland IME is
# enabled explicitly. Without it, fcitx5 takes the keys and nothing lands.
args=()
if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
  args+=(--enable-wayland-ime --wayland-text-input-version=3)
fi

exec zypak-wrapper "${LARK_DIR}/lark" "${args[@]}" "$@"
