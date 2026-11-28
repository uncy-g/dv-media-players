
#!/usr/bin/env bash
#
# disney-plus.sh
#
# i-fi.tv - Disney+ application asset generator
#
# Creates or refreshes:
#   streaming/configs/GL-disney-plus.conf
#   streaming/icons/GL-disney-plus.ico
#   streaming/launchers/GL-disney-plus.desktop
#
# Run from any directory:
#   bash bootstrap/disney-plus.sh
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

APP_ID="GL-disney-plus"
APP_NAME="Disney+"
APP_URL="https://www.disneyplus.com/en-au"
APP_BROWSER="chrome"

# Official Disney+ 180x180 PNG icon.
ICON_URL="https://static-assets.bamgrid.com/product/disneyplus/favicons/disPlus-favicon-180x180.7d56f648dc95f591721935193bc827cb.png"

CONFIG_FILE="${CONFIG_DIR}/${APP_ID}.conf"
ICON_FILE="${ICON_DIR}/${APP_ID}.ico"
LAUNCHER_FILE="${LAUNCHER_DIR}/${APP_ID}.desktop"

TEMP_ICON=""

# ----------------------------------------------------------------------
# Output and error handling
# ----------------------------------------------------------------------

echo
echo "======================================"
echo " i-fi.tv - Disney+ Asset Generator"
echo "======================================"
echo

die() {
    echo "ERROR: $*" >&2
    exit 1
}

cleanup() {
    if [[ -n "${TEMP_ICON:-}" ]]; then
        rm -f "${TEMP_ICON}"
    fi
}

trap cleanup EXIT
trap 'echo "ERROR: Asset generation failed at line ${LINENO}." >&2' ERR

# ----------------------------------------------------------------------
# Check dependencies
# ----------------------------------------------------------------------

for dependency in curl file convert; do
    command -v "${dependency}" >/dev/null 2>&1 ||
        die "${dependency} is required but is not installed."
done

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

echo "Creating Disney+ configuration..."

cat > "${CONFIG_FILE}" <<EOF
# i-fi.tv streaming application configuration
#
# Application: Disney+
# ID: ${APP_ID}

APP_ID="${APP_ID}"
APP_NAME="${APP_NAME}"
APP_URL="${APP_URL}"
APP_BROWSER="${APP_BROWSER}"
EOF

chmod 644 "${CONFIG_FILE}"

echo "  ${CONFIG_FILE}"

# ----------------------------------------------------------------------
# Download and convert application icon
# ----------------------------------------------------------------------

echo
echo "Downloading Disney+ icon..."

TEMP_ICON="$(mktemp "${ICON_DIR}/.${APP_ID}.XXXXXX")"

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

file_type="$(file -b "${TEMP_ICON}")"

echo "  Downloaded: ${file_type}"

# Convert the downloaded PNG into a multi-resolution ICO.
convert "${TEMP_ICON}" \
    -define icon:auto-resize=256,128,64,48,32,16 \
    "${ICON_FILE}"

[[ -s "${ICON_FILE}" ]] ||
    die "Icon conversion failed."

# Verify the generated ICO.
file_type="$(file -b "${ICON_FILE}")"

[[ "${file_type}" == *"icon"* || "${file_type}" == *"ICO"* ]] ||
    die "Generated icon is not a valid ICO image: ${file_type}"

rm -f "${TEMP_ICON}"
TEMP_ICON=""

chmod 644 "${ICON_FILE}"

echo "  ${ICON_FILE}"
echo "  ${file_type}"

# ----------------------------------------------------------------------
# Generate desktop launcher
# ----------------------------------------------------------------------

echo
echo "Creating Disney+ desktop launcher..."

cat > "${LAUNCHER_FILE}" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=${APP_NAME}
Comment=Watch Disney+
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
echo " Disney+ assets refreshed"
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
echo "  git add bootstrap/disney-plus.sh streaming/"
echo "  git commit -m \"Add Disney+ application assets\""
echo "  git push origin main"
echo
