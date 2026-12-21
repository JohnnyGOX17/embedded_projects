#!/usr/bin/env bash
# Run a command with Vivado 2025.1's environment: sources $VIVADO_SETTINGS (from .env) unless vivado is already on PATH.
set -eo pipefail
if ! command -v vivado >/dev/null; then
    [[ -f "${VIVADO_SETTINGS:-}" ]] || { echo "vivado is not on PATH and VIVADO_SETTINGS='${VIVADO_SETTINGS:-}' is not a file; set it in .env" >&2; exit 1; }
    source "$VIVADO_SETTINGS" >/dev/null
fi
exec "$@"
