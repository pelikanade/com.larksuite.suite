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

exec zypak-wrapper "${LARK_DIR}/lark" "$@"
