
#!/usr/bin/env bash
#
# BINGE bootstrap
#
# Generates:
#   streaming/configs/AU-binge.conf
#   streaming/icons/AU-binge.ico
#   streaming/launchers/AU-binge.desktop
#
# Run from anywhere:
#   bash bootstrap/australia/binge.sh
#

set -Eeuo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

APP_ID="AU-binge"
APP_NAME="BINGE"
APP_URL="https://binge.com.au/"
APP_BROWSER="chrome"

ICON_URL="https://www.google.com/s2/favicons?domain=binge.com.au&sz=256"

# ---------------------------------------------------------------------------
# Repository paths
# ---------------------------------------------------------------------------

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"

CONFIG_DIR="${REPO_ROOT}/streaming/configs"
ICON_DIR="${REPO_ROOT}/streaming/icons"
LAUNCHER_DIR="${REPO_ROOT}/streaming/launchers"

CONFIG_FILE="${CONFIG_DIR}/${APP_ID}.conf"
ICON_FILE="${ICON_DIR}/${APP_ID}.ico"
LAUNCHER_FILE="${LAUNCHER_DIR}/${APP_ID}.desktop"

# ---------------------------------------------------------------------------
# Dependencies
# ---------------------------------------------------------------------------

for command in curl file convert; do
    if ! command -v "${command}" >/dev/null 2>&1; then
        echo "ERROR: Required command '${command}' is not installed."
        exit 1
    fi
done

# ---------------------------------------------------------------------------
# Create directories
# ---------------------------------------------------------------------------

mkdir -p \
    "${CONFIG_DIR}" \
    "${ICON_DIR}" \
    "${LAUNCHER_DIR}"

# ---------------------------------------------------------------------------
# Generate application configuration
# ---------------------------------------------------------------------------

echo "Creating ${CONFIG_FILE}"

cat > "${CONFIG_FILE}" <<EOF
APP_ID="${APP_ID}"
APP_NAME="${APP_NAME}"
APP_URL="${APP_URL}"
APP_BROWSER="${APP_BROWSER}"
EOF

# ---------------------------------------------------------------------------
# Download and generate icon
# ---------------------------------------------------------------------------

echo "Downloading BINGE icon..."

TEMP_ICON="$(mktemp --suffix=.png)"

cleanup() {
    rm -f "${TEMP_ICON}"
}

trap cleanup EXIT

curl \
    --fail \
    --location \
    --silent \
    --show-error \
    "${ICON_URL}" \
    --output "${TEMP_ICON}"

if ! file "${TEMP_ICON}" | grep -qiE 'PNG image|JPEG image|Web/P image'; then
    echo "ERROR: Downloaded icon is not a recognised image."
    file "${TEMP_ICON}"
    exit 1
fi

echo "Generating multi-resolution ICO..."

convert "${TEMP_ICON}" \
    -define icon:auto-resize=256,128,64,48,32,16 \
    "${ICON_FILE}"

if ! file "${ICON_FILE}" | grep -qi 'MS Windows icon resource'; then
    echo "ERROR: Generated icon is not a valid ICO file."
    file "${ICON_FILE}"
    exit 1
fi

# ---------------------------------------------------------------------------
# Generate desktop launcher
# ---------------------------------------------------------------------------

echo "Creating ${LAUNCHER_FILE}"

cat > "${LAUNCHER_FILE}" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=${APP_NAME}
Comment=Watch ${APP_NAME}
Exec=dv-streaming ${APP_ID}
Icon=/opt/dv/share/icons/${APP_ID}.ico
Terminal=false
Categories=AudioVideo;Video;
StartupNotify=true
EOF

# ---------------------------------------------------------------------------
# Validate desktop launcher
# ---------------------------------------------------------------------------

if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "${LAUNCHER_FILE}"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

echo
echo "BINGE bootstrap completed successfully."
echo
echo "Generated files:"
echo "  ${CONFIG_FILE}"
echo "  ${ICON_FILE}"
echo "  ${LAUNCHER_FILE}"
echo
echo "Next steps:"
echo "  git add bootstrap/australia/binge.sh"
echo "  git add streaming/configs/${APP_ID}.conf"
echo "  git add streaming/icons/${APP_ID}.ico"
echo "  git add streaming/launchers/${APP_ID}.desktop"
echo "  git commit -m \"Add BINGE streaming app\""
echo "  git push"
