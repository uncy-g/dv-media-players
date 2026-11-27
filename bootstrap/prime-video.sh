
#!/usr/bin/env bash
#
# prime-video.sh
#
# i-fi.tv - Prime Video application asset generator
#
# Creates or refreshes:
#   streaming/configs/GL-prime-video.conf
#   streaming/icons/GL-prime-video.ico
#   streaming/launchers/GL-prime-video.desktop
#

set -Eeuo pipefail

# ----------------------------------------------------------------------
# Paths
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

STREAMING_DIR="${REPO_ROOT}/streaming"

CONFIG_DIR="${STREAMING_DIR}/configs"
ICON_DIR="${STREAMING_DIR}/icons"
LAUNCHER_DIR="${STREAMING_DIR}/launchers"

APP_ID="GL-prime-video"
APP_NAME="Prime Video"
APP_URL="https://www.primevideo.com/"
APP_BROWSER="chrome"

ICON_URL="https://www.primevideo.com/favicon.ico"

CONFIG_FILE="${CONFIG_DIR}/${APP_ID}.conf"
ICON_FILE="${ICON_DIR}/${APP_ID}.ico"
LAUNCHER_FILE="${LAUNCHER_DIR}/${APP_ID}.desktop"

# ----------------------------------------------------------------------
# Output and error handling
# ----------------------------------------------------------------------

echo
echo "======================================"
echo " i-fi.tv - Prime Video Asset Generator"
echo "======================================"
echo

die() {
    echo "ERROR: $*" >&2
    exit 1
}

trap 'echo "ERROR: Asset generation failed at line ${LINENO}." >&2' ERR

# ----------------------------------------------------------------------
# Check dependencies
# ----------------------------------------------------------------------

command -v curl >/dev/null 2>&1 ||
    die "curl is required but is not installed."

# ----------------------------------------------------------------------
# Create directories
# ----------------------------------------------------------------------

mkdir -p \
    "${CONFIG_DIR}" \
    "${ICON_DIR}" \
    "${LAUNCHER_DIR}"

# ----------------------------------------------------------------------
# Generate application configuration
# ----------------------------------------------------------------------

echo "Creating Prime Video configuration..."

cat > "${CONFIG_FILE}" <<EOF
# i-fi.tv streaming application configuration
#
# Application: Prime Video
# ID: ${APP_ID}

APP_ID="${APP_ID}"
APP_NAME="${APP_NAME}"
APP_URL="${APP_URL}"
APP_BROWSER="${APP_BROWSER}"
EOF

chmod 644 "${CONFIG_FILE}"

echo "  ${CONFIG_FILE}"

# ----------------------------------------------------------------------
# Download application icon
# ----------------------------------------------------------------------

echo
echo "Downloading Prime Video icon..."

TEMP_ICON="$(mktemp "${ICON_DIR}/.GL-prime-video.XXXXXX")"

cleanup() {
    [[ -n "${TEMP_ICON:-}" ]] && rm -f "${TEMP_ICON}"
}

trap cleanup EXIT

curl \
    --fail \
    --location \
    --silent \
    --show-error \
    --retry 3 \
    --retry-delay 2 \
    "${ICON_URL}" \
    --output "${TEMP_ICON}"

[[ -s "${TEMP_ICON}" ]] ||
    die "Downloaded icon is empty."

# Validate ICO file signature: 00 00 01 00
ICON_SIGNATURE="$(od -An -tx1 -N4 "${TEMP_ICON}" | tr -d ' \n')"

[[ "${ICON_SIGNATURE}" == "00000100" ]] ||
    die "Downloaded file is not a valid ICO image."

mv -f "${TEMP_ICON}" "${ICON_FILE}"
TEMP_ICON=""

chmod 644 "${ICON_FILE}"

echo "  ${ICON_FILE}"

# ----------------------------------------------------------------------
# Generate desktop launcher
# ----------------------------------------------------------------------

echo
echo "Creating Prime Video desktop launcher..."

cat > "${LAUNCHER_FILE}" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=${APP_NAME}
Comment=Watch Prime Video
Exec=dv-streaming ${APP_ID}
Icon=/opt/dv/share/icons/${APP_ID}.ico
Terminal=false
Categories=AudioVideo;Video;
StartupNotify=true
EOF

chmod 755 "${LAUNCHER_FILE}"

echo "  ${LAUNCHER_FILE}"

# ----------------------------------------------------------------------
# Validate desktop launcher
# ----------------------------------------------------------------------

if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "${LAUNCHER_FILE}" ||
        die "Desktop launcher validation failed."
fi

# ----------------------------------------------------------------------
# Complete
# ----------------------------------------------------------------------

echo
echo "======================================"
echo " Prime Video assets refreshed"
echo "======================================"
echo
echo "Application: ${APP_NAME}"
echo "ID:          ${APP_ID}"
echo
echo "Generated files:"
echo "  ${CONFIG_FILE}"
echo "  ${ICON_FILE}"
echo "  ${LAUNCHER_FILE}"
echo
