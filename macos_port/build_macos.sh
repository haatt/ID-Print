#!/usr/bin/env bash
# =============================================================================
# build_macos.sh — Ensambla y empaqueta IDPrintServer.app para macOS
#
# Prerrequisitos:
#   - Python 3.10+ con pip
#   - Acceso a internet (para descargar Caddy y PHP)
#   - Xcode Command Line Tools (para sips / iconutil / lipo)
#
# Uso:
#   bash macos_port/build_macos.sh [--arch arm64|x86_64|universal]
#
# Resultado:
#   macos_port/gui/dist/IDPrintServer.app
# =============================================================================
set -euo pipefail

# ── Parámetros ────────────────────────────────────────────────────────────────
ARCH="arm64"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --arch) ARCH="$2"; shift 2 ;;
        *)      echo "Opción desconocida: $1"; exit 1 ;;
    esac
done

# ── Rutas ─────────────────────────────────────────────────────────────────────
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${PROJECT_ROOT}/macos_build"
APP_DIR="${BUILD_DIR}/app"
BIN_DIR="${APP_DIR}/bin"

# ── Versiones fijadas ─────────────────────────────────────────────────────────
CADDY_VERSION="2.9.1"
# PHP: se usa el CLI estático de shivammathur para macOS.
# Descarga manual si el script no puede resolverlo automáticamente.
PHP_VERSION="8.3"

echo "============================================="
echo "  IDPrintServer — Build macOS (arch: ${ARCH})"
echo "============================================="

# ── 1. Limpiar build anterior ─────────────────────────────────────────────────
echo ""
echo "==> [1/7] Limpiando build anterior..."
rm -rf "${BUILD_DIR}" \
       "${PROJECT_ROOT}/macos_port/gui/dist" \
       "${PROJECT_ROOT}/macos_port/gui/build"

mkdir -p "${BIN_DIR}" \
         "${APP_DIR}/php-conf" \
         "${APP_DIR}/scripts" \
         "${APP_DIR}/logs" \
         "${APP_DIR}/pids" \
         "${APP_DIR}/icons"

# ── 2. Descargar Caddy ────────────────────────────────────────────────────────
echo ""
echo "==> [2/7] Descargando Caddy ${CADDY_VERSION}..."

download_caddy() {
    local cpu="$1"   # arm64 o amd64
    local dest="$2"
    local url="https://github.com/caddyserver/caddy/releases/download/v${CADDY_VERSION}/caddy_${CADDY_VERSION}_mac_${cpu}.tar.gz"
    echo "    Descargando: ${url}"
    curl -fsSL "${url}" | tar -xz -C /tmp caddy
    mv /tmp/caddy "${dest}"
    chmod +x "${dest}"
}

if [ "${ARCH}" = "universal" ]; then
    download_caddy "arm64" "/tmp/caddy_arm64"
    download_caddy "amd64" "/tmp/caddy_amd64"
    lipo -create -output "${BIN_DIR}/caddy" /tmp/caddy_arm64 /tmp/caddy_amd64
    rm /tmp/caddy_arm64 /tmp/caddy_amd64
    chmod +x "${BIN_DIR}/caddy"
    echo "    Universal binary creado con lipo."
elif [ "${ARCH}" = "x86_64" ]; then
    download_caddy "amd64" "${BIN_DIR}/caddy"
else
    download_caddy "arm64" "${BIN_DIR}/caddy"
fi

# ── 3. Obtener PHP CLI para macOS ─────────────────────────────────────────────
echo ""
echo "==> [3/7] Obteniendo PHP ${PHP_VERSION} para macOS (${ARCH})..."

# Intentar obtener PHP vía Homebrew si está instalado
if command -v brew &>/dev/null; then
    echo "    Homebrew detectado. Instalando/usando php@${PHP_VERSION}..."
    brew install "shivammathur/php/php@${PHP_VERSION}" 2>/dev/null || \
    brew install "php@${PHP_VERSION}" 2>/dev/null || true

    PHP_BREW="$(brew --prefix "php@${PHP_VERSION}" 2>/dev/null || brew --prefix php)/bin/php"
    if [ -f "${PHP_BREW}" ]; then
        cp "${PHP_BREW}" "${BIN_DIR}/php"
        chmod +x "${BIN_DIR}/php"
        echo "    PHP copiado desde: ${PHP_BREW}"
    else
        echo "    ADVERTENCIA: No se encontró el binario PHP de Homebrew."
        echo "    Intentando con el PHP del sistema..."
        PHP_SYS="$(command -v php || true)"
        if [ -n "${PHP_SYS}" ]; then
            cp "${PHP_SYS}" "${BIN_DIR}/php"
            chmod +x "${BIN_DIR}/php"
            echo "    PHP del sistema copiado desde: ${PHP_SYS}"
        else
            echo "    ERROR: No se encontró PHP. Instálalo con: brew install php"
            exit 1
        fi
    fi
else
    # Sin Homebrew: usar PHP del sistema si está disponible
    PHP_SYS="$(command -v php || true)"
    if [ -n "${PHP_SYS}" ]; then
        cp "${PHP_SYS}" "${BIN_DIR}/php"
        chmod +x "${BIN_DIR}/php"
        echo "    PHP del sistema usado: ${PHP_SYS}"
        echo "    NOTA: Para una versión más actualizada, instala Homebrew y php@${PHP_VERSION}."
    else
        echo "    ERROR: No se encontró PHP en el sistema."
        echo "    Instala Homebrew: https://brew.sh y luego: brew install php"
        exit 1
    fi
fi

echo "    PHP version: $(${BIN_DIR}/php --version | head -1)"

# ── 4. Crear php.ini para macOS ───────────────────────────────────────────────
echo ""
echo "==> [4/7] Creando php.ini..."
cat > "${APP_DIR}/php-conf/php.ini" << 'INIEOF'
[PHP]
; IDPrintServer macOS — configuración mínima
default_charset = "UTF-8"
date.timezone = "America/Mexico_City"
memory_limit = 128M
max_execution_time = 30
error_reporting = E_ALL & ~E_DEPRECATED & ~E_STRICT
display_errors = Off
log_errors = On
INIEOF

# ── 5. Copiar payload del servidor ────────────────────────────────────────────
echo ""
echo "==> [5/7] Copiando archivos del servidor..."

# public/ (app PHP + frontend)
cp -r "${PROJECT_ROOT}/public" "${APP_DIR}/public"

# Caddyfile y certificados
cp    "${PROJECT_ROOT}/Caddyfile"   "${APP_DIR}/Caddyfile"
cp -r "${PROJECT_ROOT}/cert"        "${APP_DIR}/cert"

# Scripts de shell
cp "${PROJECT_ROOT}/macos_port/scripts/start_server.sh" "${APP_DIR}/scripts/"
cp "${PROJECT_ROOT}/macos_port/scripts/stop_server.sh"  "${APP_DIR}/scripts/"
chmod +x "${APP_DIR}/scripts/"*.sh

# Íconos
if ls "${PROJECT_ROOT}/icons/"*.png &>/dev/null 2>&1; then
    cp "${PROJECT_ROOT}/icons/"*.png "${APP_DIR}/icons/" 2>/dev/null || true
fi
[ -f "${PROJECT_ROOT}/icon.png" ] && cp "${PROJECT_ROOT}/icon.png" "${APP_DIR}/icons/"

echo "    Hecho."

# ── 6. Convertir ícono a .icns ────────────────────────────────────────────────
echo ""
echo "==> [6/7] Generando IDPrintServer.icns..."
ICON_SRC="${PROJECT_ROOT}/icon.png"
ICONSET="${BUILD_DIR}/IDPrintServer.iconset"
mkdir -p "${ICONSET}"

for size in 16 32 64 128 256 512; do
    sips -z ${size} ${size} "${ICON_SRC}" \
         --out "${ICONSET}/icon_${size}x${size}.png"      > /dev/null
    sips -z $((size*2)) $((size*2)) "${ICON_SRC}" \
         --out "${ICONSET}/icon_${size}x${size}@2x.png"   > /dev/null
done
iconutil -c icns "${ICONSET}" -o "${BUILD_DIR}/IDPrintServer.icns"
echo "    Ícono generado: ${BUILD_DIR}/IDPrintServer.icns"

# ── 7. Compilar .app con PyInstaller ─────────────────────────────────────────
echo ""
echo "==> [7/7] Compilando .app con PyInstaller..."
pip3 install --quiet pyinstaller

cd "${PROJECT_ROOT}/macos_port/gui"
pyinstaller IDPrintServer.spec

echo ""
echo "============================================="
echo "  ¡Build completado!"
echo "  .app: ${PROJECT_ROOT}/macos_port/gui/dist/IDPrintServer.app"
echo ""
echo "  Para distribuir (comprimido):"
echo "    cd macos_port/gui/dist"
echo "    zip -r IDPrintServer-mac.zip IDPrintServer.app"
echo ""
echo "  NOTA: La primera vez que abras el .app, haz"
echo "  clic derecho → Abrir (Gatekeeper requiere esto"
echo "  para apps sin firma de Apple Developer)."
echo "============================================="
