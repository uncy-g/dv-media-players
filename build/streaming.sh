
#!/usr/bin/env bash
#
# streaming.sh
#
# i-fi.tv - Streaming Applications
#
# Installs a generic streaming runtime and deploys configured applications.
#
# Repository structure:
#
#   streaming/
#     configs/
#       GL-netflix.conf
#       GL-prime-video.conf
#     icons/
#       GL-netflix.ico
#       GL-prime-video.ico
#     launchers/
#       GL-netflix.desktop
#       GL-prime-video.desktop
#
# Installed structure:
#
#   /opt/dv/bin/dv-streaming
#   /opt/dv/etc/dv-media-player/streaming/
#   /opt/dv/share/icons/
#   /usr/local/bin/dv-streaming
#   /usr/share/applications/
#

set -Eeuo pipefail

# ----------------------------------------------------------------------
# Configuration
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

SOURCE_DIR="${REPO_ROOT}/streaming"
SOURCE_CONFIG_DIR="${SOURCE_DIR}/configs"
SOURCE_ICON_DIR="${SOURCE_DIR}/icons"
SOURCE_LAUNCHER_DIR="${SOURCE_DIR}/launchers"

DV_ROOT="/opt/dv"
BIN_DIR="${DV_ROOT}/bin"
CONFIG_DIR="${DV_ROOT}/etc/dv-media-player/streaming"
ICON_DIR="${DV_ROOT}/share/icons"

SYSTEM_BIN_DIR="/usr/local/bin"
APPLICATION_DIR="/usr/share/applications"

USER_NAME="leonardo"

RUNTIME="${BIN_DIR}/dv-streaming"
RUNTIME_LINK="${SYSTEM_BIN_DIR}/dv-streaming"

# ----------------------------------------------------------------------
# Output and error handling
# ----------------------------------------------------------------------

heading() {
    echo
    echo "======================================"
    echo " i-fi.tv - Streaming Applications"
    echo "======================================"
    echo
}

die() {
    echo "ERROR: $*" >&2
    exit 1
}

trap 'echo "ERROR: Installation failed at line ${LINENO}." >&2' ERR

heading

# ----------------------------------------------------------------------
# Check execution environment
# ----------------------------------------------------------------------

if [[ "${EUID}" -ne 0 ]]; then
    die "Run this script using sudo."
fi

for dir in \
    "${SOURCE_CONFIG_DIR}" \
    "${SOURCE_ICON_DIR}" \
    "${SOURCE_LAUNCHER_DIR}"
do
    [[ -d "${dir}" ]] || die "Missing source directory: ${dir}"
done

id "${USER_NAME}" >/dev/null 2>&1 ||
    die "User '${USER_NAME}' does not exist."

USER_HOME="$(getent passwd "${USER_NAME}" | cut -d: -f6)"
DESKTOP_DIR="${USER_HOME}/Desktop"

[[ -n "${USER_HOME}" ]] || die "Cannot determine home directory."

# ----------------------------------------------------------------------
# Discover application configurations
# ----------------------------------------------------------------------

echo "Checking application assets..."
echo

shopt -s nullglob

CONFIG_FILES=("${SOURCE_CONFIG_DIR}"/*.conf)

(( ${#CONFIG_FILES[@]} > 0 )) ||
    die "No application configuration files found."

declare -a APP_IDS=()

for config_file in "${CONFIG_FILES[@]}"; do

    filename="$(basename "${config_file}")"
    app_id="${filename%.conf}"

    # Application IDs must use the agreed naming convention.
    [[ "${app_id}" =~ ^(GL|AU|US|UK|NZ)-[a-z0-9-]+$ ]] ||
        die "Invalid application ID: ${app_id}"

    icon_file="${SOURCE_ICON_DIR}/${app_id}.ico"
    launcher_file="${SOURCE_LAUNCHER_DIR}/${app_id}.desktop"

    [[ -s "${icon_file}" ]] ||
        die "Missing application icon: ${icon_file}"

    [[ -s "${launcher_file}" ]] ||
        die "Missing desktop launcher: ${launcher_file}"

    # Load the application configuration.
    # These files are trusted scripts maintained in our repository.
    unset APP_ID APP_NAME APP_URL APP_BROWSER
    # shellcheck source=/dev/null
    source "${config_file}"

    [[ "${APP_ID:-}" == "${app_id}" ]] ||
        die "APP_ID mismatch in ${config_file}"

    [[ -n "${APP_NAME:-}" ]] ||
        die "APP_NAME missing in ${config_file}"

    [[ "${APP_URL:-}" =~ ^https?:// ]] ||
        die "Invalid APP_URL in ${config_file}"

    APP_BROWSER="${APP_BROWSER:-chrome}"

    [[ "${APP_BROWSER}" == "chrome" ||
       "${APP_BROWSER}" == "firefox" ]] ||
        die "Unsupported browser in ${config_file}"

    APP_IDS+=("${app_id}")

    echo "  Found: ${APP_NAME} (${app_id})"
done

# ----------------------------------------------------------------------
# Install dependencies
# ----------------------------------------------------------------------

echo
echo "Installing dependencies..."

apt-get update

apt-get install -y \
    firefox-esr \
    libglib2.0-bin \
    desktop-file-utils \
    x11-xserver-utils

# Chrome is installed separately by the core Chrome build script.

# ----------------------------------------------------------------------
# Create directories
# ----------------------------------------------------------------------

echo
echo "Creating directories..."

mkdir -p \
    "${BIN_DIR}" \
    "${CONFIG_DIR}" \
    "${ICON_DIR}" \
    "${SYSTEM_BIN_DIR}" \
    "${APPLICATION_DIR}" \
    "${DESKTOP_DIR}"

# ----------------------------------------------------------------------
# Install generic streaming runtime
# ----------------------------------------------------------------------

echo
echo "Installing generic streaming runtime..."

cat > "${RUNTIME}" <<'RUNTIME_EOF'
#!/usr/bin/env bash
#
# dv-streaming
#
# Generic kiosk launcher for streaming applications.
#
# Usage:
#   dv-streaming APP_ID [OPTIONS]
#
# Options:
#   --screen OUTPUT
#   --browser chrome|firefox
#   --exec COMMAND
#

set -Eeuo pipefail

CONFIG_DIR="/opt/dv/etc/dv-media-player/streaming"

usage() {
    cat <<'EOF'
Usage:
  dv-streaming APP_ID [OPTIONS]

Options:
  --screen OUTPUT       XRandR output name, e.g. VGA-1
  --browser BROWSER     chrome or firefox
  --exec COMMAND        Execute command after browser exits
  -h, --help            Display this help

Examples:
  dv-streaming GL-netflix
  dv-streaming GL-netflix --screen VGA-1
  dv-streaming GL-netflix --browser firefox --screen LVDS-1
  dv-streaming GL-netflix --exec kodi
EOF
}

[[ $# -ge 1 ]] || {
    usage
    exit 1
}

APP_ID="$1"
shift

[[ "${APP_ID}" =~ ^(GL|AU|US|UK|NZ)-[a-z0-9-]+$ ]] || {
    echo "ERROR: Invalid application ID: ${APP_ID}" >&2
    exit 1
}

CONFIG_FILE="${CONFIG_DIR}/${APP_ID}.conf"

[[ -f "${CONFIG_FILE}" ]] || {
    echo "ERROR: Configuration not found: ${CONFIG_FILE}" >&2
    exit 1
}

# Application configuration is trusted repository content.
unset APP_ID APP_NAME APP_URL APP_BROWSER
# shellcheck source=/dev/null
source "${CONFIG_FILE}"

: "${APP_ID:?APP_ID missing}"
: "${APP_NAME:?APP_NAME missing}"
: "${APP_URL:?APP_URL missing}"

BROWSER="${APP_BROWSER:-chrome}"
SCREEN=""
AFTER_COMMAND=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --screen)
            [[ $# -ge 2 ]] || {
                echo "ERROR: --screen requires an output name." >&2
                exit 1
            }
            SCREEN="$2"
            shift 2
            ;;
        --browser)
            [[ $# -ge 2 ]] || {
                echo "ERROR: --browser requires a value." >&2
                exit 1
            }
            BROWSER="$2"
            shift 2
            ;;
        --exec)
            [[ $# -ge 2 ]] || {
                echo "ERROR: --exec requires a command." >&2
                exit 1
            }
            AFTER_COMMAND="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown option: $1" >&2
            usage
            exit 1
            ;;
    esac
done

case "${BROWSER}" in
    chrome)
        BROWSER_BIN="$(
            command -v google-chrome ||
            command -v google-chrome-stable ||
            true
        )"
        ;;
    firefox)
        BROWSER_BIN="$(
            command -v firefox-esr ||
            command -v firefox ||
            true
        )"
        ;;
    *)
        echo "ERROR: Unsupported browser: ${BROWSER}" >&2
        exit 1
        ;;
esac

[[ -n "${BROWSER_BIN}" ]] || {
    echo "ERROR: Browser '${BROWSER}' is not installed." >&2
    exit 1
}

[[ -n "${DISPLAY:-}" ]] || {
    echo "ERROR: No X11 DISPLAY available." >&2
    exit 1
}

# ----------------------------------------------------------------------
# Resolve selected monitor geometry
# ----------------------------------------------------------------------

WINDOW_POSITION=()
WINDOW_SIZE=()

if [[ -n "${SCREEN}" ]]; then

    command -v xrandr >/dev/null 2>&1 || {
        echo "ERROR: xrandr is not installed." >&2
        exit 1
    }

    GEOMETRY="$(
        xrandr --query | awk -v output="${SCREEN}" '
            $1 == output && $2 == "connected" {
                for (i = 3; i <= NF; i++) {
                    if ($i ~ /^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$/) {
                        print $i
                        exit
                    }
                }
            }
        '
    )"

    [[ -n "${GEOMETRY}" ]] || {
        echo "ERROR: No active geometry found for ${SCREEN}." >&2
        exit 1
    }

    RESOLUTION="${GEOMETRY%%+*}"
    POSITION="${GEOMETRY#*+}"

    X_POS="${POSITION%%+*}"
    Y_POS="${POSITION#*+}"

    WIDTH="${RESOLUTION%x*}"
    HEIGHT="${RESOLUTION#*x}"

    WINDOW_POSITION=(--window-position="${X_POS},${Y_POS}")
    WINDOW_SIZE=(--window-size="${WIDTH},${HEIGHT}")

    echo "Display: ${SCREEN} (${WIDTH}x${HEIGHT}+${X_POS}+${Y_POS})"
fi

# ----------------------------------------------------------------------
# Application browser profile
# ----------------------------------------------------------------------

PROFILE_DIR="${HOME}/.config/dv-streaming/${APP_ID}"

mkdir -p "${PROFILE_DIR}"

echo
echo "Application: ${APP_NAME}"
echo "ID:          ${APP_ID}"
echo "URL:         ${APP_URL}"
echo "Browser:     ${BROWSER}"
echo

# ----------------------------------------------------------------------
# Launch browser
# ----------------------------------------------------------------------

case "${BROWSER}" in

    chrome)

        "${BROWSER_BIN}" \
            --kiosk \
            --app="${APP_URL}" \
            --user-data-dir="${PROFILE_DIR}" \
            --password-store=basic \
            --no-first-run \
            --disable-session-crashed-bubble \
            "${WINDOW_POSITION[@]}" \
            "${WINDOW_SIZE[@]}" &

        BROWSER_PID=$!
        ;;

    firefox)

        "${BROWSER_BIN}" \
            --kiosk \
            --profile "${PROFILE_DIR}" \
            "${APP_URL}" &

        BROWSER_PID=$!
        ;;

esac

wait "${BROWSER_PID}" || true

# ----------------------------------------------------------------------
# Optional post-browser command
# ----------------------------------------------------------------------

if [[ -n "${AFTER_COMMAND}" ]]; then
    echo "Executing post-browser command..."
    bash -lc "${AFTER_COMMAND}"
fi
RUNTIME_EOF

chmod 755 "${RUNTIME}"

ln -sfn "${RUNTIME}" "${RUNTIME_LINK}"

# ----------------------------------------------------------------------
# Deploy application configurations
# ----------------------------------------------------------------------

echo
echo "Installing application configurations..."

for config_file in "${CONFIG_FILES[@]}"; do
    install -m 644 "${config_file}" "${CONFIG_DIR}/"
    echo "  $(basename "${config_file}")"
done

# ----------------------------------------------------------------------
# Deploy icons
# ----------------------------------------------------------------------

echo
echo "Installing application icons..."

for app_id in "${APP_IDS[@]}"; do

    icon_file="${SOURCE_ICON_DIR}/${app_id}.ico"

    install -m 644 \
        "${icon_file}" \
        "${ICON_DIR}/${app_id}.ico"

    echo "  ${app_id}.ico"
done

# ----------------------------------------------------------------------
# Deploy desktop launchers
# ----------------------------------------------------------------------

echo
echo "Installing desktop applications..."

for app_id in "${APP_IDS[@]}"; do

    launcher_file="${SOURCE_LAUNCHER_DIR}/${app_id}.desktop"

    desktop_validate_output="$(
        desktop-file-validate "${launcher_file}" 2>&1
    )" || die "Invalid desktop launcher ${app_id}: ${desktop_validate_output}"

    install -m 644 \
        "${launcher_file}" \
        "${APPLICATION_DIR}/${app_id}.desktop"

    install -m 755 \
        "${launcher_file}" \
        "${DESKTOP_DIR}/${app_id}.desktop"

    chown "${USER_NAME}:${USER_NAME}" \
        "${DESKTOP_DIR}/${app_id}.desktop"

    echo "  ${app_id}"
done

# ----------------------------------------------------------------------
# Refresh desktop database
# ----------------------------------------------------------------------

echo
echo "Refreshing desktop database..."

update-desktop-database "${APPLICATION_DIR}" || true

# ----------------------------------------------------------------------
# Complete
# ----------------------------------------------------------------------

echo
echo "======================================"
echo " Streaming installation complete"
echo "======================================"
echo
echo "Runtime:       ${RUNTIME}"
echo "Command:       ${RUNTIME_LINK}"
echo "Configuration: ${CONFIG_DIR}"
echo "Icons:         ${ICON_DIR}"
echo "Applications:  ${APPLICATION_DIR}"
echo "Shortcuts:     ${DESKTOP_DIR}"
echo
echo "Installed applications:"

for app_id in "${APP_IDS[@]}"; do
    echo "  ${app_id}"
done

echo
echo "Examples:"
echo "  dv-streaming GL-netflix"
echo "  dv-streaming GL-netflix --screen VGA-1"
echo "  dv-streaming GL-netflix --browser firefox --screen LVDS-1"
echo "  dv-streaming GL-netflix --exec kodi"
echo
