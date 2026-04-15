#!/usr/bin/env bash
# IDPrintServer — Detiene PHP + Caddy en macOS
# Uso: bash stop_server.sh <ruta_a_Resources>

RESOURCES="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
PIDS_DIR="${RESOURCES}/app/pids"

stop_pid() {
    local pidfile="$1"
    if [ -f "${pidfile}" ]; then
        local pid
        pid=$(cat "${pidfile}")
        if kill -0 "${pid}" 2>/dev/null; then
            kill "${pid}"
        fi
        rm -f "${pidfile}"
    fi
}

stop_pid "${PIDS_DIR}/php.pid"
stop_pid "${PIDS_DIR}/caddy.pid"

# Seguridad adicional: matar cualquier proceso residual del bundle
pkill -f "IDPrintServer.app.*php" 2>/dev/null || true
pkill -f "IDPrintServer.app.*caddy" 2>/dev/null || true

echo "stopped"
