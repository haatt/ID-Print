#!/usr/bin/env bash
# IDPrintServer — Inicia PHP + Caddy en macOS
# Uso: bash start_server.sh <ruta_a_Resources>

set -euo pipefail

RESOURCES="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
APP_DIR="${RESOURCES}/app"
BIN_DIR="${APP_DIR}/bin"
PHP="${BIN_DIR}/php"
CADDY="${BIN_DIR}/caddy"
PHP_INI="${APP_DIR}/php-conf/php.ini"
CADDYFILE="${APP_DIR}/Caddyfile"
PUBLIC_DIR="${APP_DIR}/public"
LOG_DIR="${APP_DIR}/logs"
PIDS_DIR="${APP_DIR}/pids"

# Directorio de datos del usuario (persiste entre actualizaciones del .app)
DATA_DIR="${HOME}/Library/Application Support/IDPrintServer"

mkdir -p "${LOG_DIR}" "${PIDS_DIR}" "${DATA_DIR}"

# Copiar la base de datos inicial al directorio de usuario en el primer arranque
DB_BUNDLE="${APP_DIR}/public/nprint/data/inclouddb.sqlite"
DB_USER="${DATA_DIR}/inclouddb.sqlite"
if [ ! -f "${DB_USER}" ] && [ -f "${DB_BUNDLE}" ]; then
    cp "${DB_BUNDLE}" "${DB_USER}"
fi

# Exportar ruta de la base de datos para PHP
export IDPRINT_DB_PATH="${DB_USER}"

# Asegurar permisos de ejecución en los binarios
chmod +x "${PHP}" "${CADDY}"

# Quitar cuarentena de macOS (Gatekeeper) en los binarios bundleados
xattr -dr com.apple.quarantine "${PHP}" "${CADDY}" 2>/dev/null || true

# Iniciar servidor PHP en loopback solamente (Caddy actúa como proxy público)
"${PHP}" -c "${PHP_INI}" -S 127.0.0.1:8080 -t "${PUBLIC_DIR}" \
    >> "${LOG_DIR}/php.log" 2>&1 &
echo $! > "${PIDS_DIR}/php.pid"

# Iniciar Caddy
"${CADDY}" run --config "${CADDYFILE}" --adapter caddyfile \
    >> "${LOG_DIR}/caddy.log" 2>&1 &
echo $! > "${PIDS_DIR}/caddy.pid"

echo "started"
