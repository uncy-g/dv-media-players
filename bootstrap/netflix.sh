
#!/usr/bin/env bash
#
# netflix.sh
#
# i-fi.tv - Netflix application asset generator
#
# Creates or refreshes:
#   streaming/configs/GL-netflix.conf
#   streaming/icons/GL-netflix.ico
#   streaming/launchers/GL-netflix.desktop
#
# Run from any directory:
#   bash bootstrap/netflix.sh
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

APP_ID="GL-netflix"
APP_NAME="Netflix"
APP_URL="https://www.netflix.com/"
APP_BROWSER="chrome"

ICON_URL="https://assets.nflxext.com/us/ffe/siteui/common/icons/nficon2023.ico"

CONFIG_FILE="${CONFIG_DIR}/${APP_ID}.conf"
ICON_FILE="${ICON_DIR}/${APP_ID}.ico"
LAUNCHER_FILE="${LAUNCHER_DIR}/${APP_ID}.desktop"

# ----------------------------------------------------------------------
# Output and error handling
# ----------------------------------------------------------------------

echo
echo "======================================"
echo " i-fi.tv - Netflix Asset Generator"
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

echo "Creating Netflix configuration..."

cat > "${CONFIG_FILE}" <<EOF
# i-fi.tv streaming application configuration
#
# Application: Netflix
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
echo "Downloading Netflix icon..."

TEMP_ICON="$(mktemp "${ICON_DIR}/.GL-netflix.XXXXXX")"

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

# Verify that the downloaded file is an ICO image.
file_type="$(file -b "${TEMP_ICON}")"

[[ "${file_type}" == *"icon"* || "${file_type}" == *"ICO"* ]] ||
    die "Downloaded file does not appear to be a valid ICO image: ${file_type}"

mv -f "${TEMP_ICON}" "${ICON_FILE}"
TEMP_ICON=""

chmod 644 "${ICON_FILE}"

echo "  ${ICON_FILE}"

# ----------------------------------------------------------------------
# Generate desktop launcher
# ----------------------------------------------------------------------

echo
echo "Creating Netflix desktop launcher..."

cat > "${LAUNCHER_FILE}" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=${APP_NAME}
Comment=Watch Netflix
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
echo " Netflix assets refreshed"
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
echo "Next steps:"
echo "  git status"
echo "  git add bootstrap/netflix.sh streaming/"
echo "  git commit -m \"Refresh Netflix application assets\""
echo "  git push origin main"
echo
