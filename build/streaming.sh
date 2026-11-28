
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
#     streaming-sample.conf
#     configs/
#     icons/
#     launchers/
#
# Installed structure:
#
#   /opt/dv/bin/
#       dv-streaming
#       dv-netflix
#       dv-prime-video
#       dv-paramount-plus
#
#   /opt/dv/etc/dv-media-player/streaming/
#       streaming.conf
#       streaming-sample.conf
#       GL-netflix.conf
#       AU-stan.conf
#       AU-binge.conf
#
#   /opt/dv/share/icons/
#
#   /usr/local/bin/
#       dv-netflix
#       dv-prime-video
#       dv-paramount-plus
#
# ----------------------------------------------------------------------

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

[[ -n "${USER_HOME}" ]] || die "Cannot determine home directory."

USER_UID="$(id -u "${USER_NAME}")"
USER_GID="$(id -g "${USER_NAME}")"

DESKTOP_DIR="${USER_HOME}/Desktop"

# ----------------------------------------------------------------------
# XFCE launcher trust
# ----------------------------------------------------------------------

trust_desktop_launcher() {
    local launcher="$1"
    local checksum
    local runtime_dir
    local session_bus

    echo "  Trusting: $(basename "${launcher}")"

    chmod 755 "${launcher}"
    chown "${USER_NAME}:${USER_NAME}" "${launcher}"

    checksum="$(sha256sum "${launcher}" | awk '{print $1}')"

    runtime_dir="/run/user/${USER_UID}"
    session_bus="${runtime_dir}/bus"

    if [[ ! -S "${session_bus}" ]]; then
        echo "WARNING: User session bus not available."
        echo "         Cannot set XFCE trust metadata now."
        echo "         Run the following when Leonardo is logged in:"
        echo
        echo "         gio set -t string \"${launcher}\" metadata::trusted true"
        echo "         gio set -t string \"${launcher}\" metadata::xfce-exe-checksum \"${checksum}\""
        echo
        return 0
    fi

    if ! command -v gio >/dev/null 2>&1; then
        echo "WARNING: gio is unavailable; cannot set XFCE trust metadata."
        return 0
    fi

    runuser -u "${USER_NAME}" -- env \
        HOME="${USER_HOME}" \
        USER="${USER_NAME}" \
        LOGNAME="${USER_NAME}" \
        XDG_RUNTIME_DIR="${runtime_dir}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=${session_bus}" \
        gio set -t string "${launcher}" metadata::trusted true

    runuser -u "${USER_NAME}" -- env \
        HOME="${USER_HOME}" \
        USER="${USER_NAME}" \
        LOGNAME="${USER_NAME}" \
        XDG_RUNTIME_DIR="${runtime_dir}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=${session_bus}" \
        gio set -t string "${launcher}" metadata::xfce-exe-checksum "${checksum}"

    echo "    XFCE trust metadata set."
}

# ----------------------------------------------------------------------
# Discover and validate application configurations
# ----------------------------------------------------------------------

echo "Checking application assets..."
echo

shopt -s nullglob

CONFIG_FILES=("${SOURCE_CONFIG_DIR}"/*.conf)

(( ${#CONFIG_FILES[@]} > 0 )) ||
    die "No application configuration files found."

declare -a APP_IDS=()
declare -A APP_COMMANDS=()

for config_file in "${CONFIG_FILES[@]}"; do

    filename="$(basename "${config_file}")"
    app_id="${filename%.conf}"

    [[ "${app_id}" =~ ^(GL|AU|US|UK|NZ)-[a-z0-9-]+$ ]] ||
        die "Invalid application ID: ${app_id}"

    icon_file="${SOURCE_ICON_DIR}/${app_id}.ico"
    launcher_file="${SOURCE_LAUNCHER_DIR}/${app_id}.desktop"

    [[ -s "${icon_file}" ]] ||
        die "Missing application icon: ${icon_file}"

    [[ -s "${launcher_file}" ]] ||
        die "Missing desktop launcher: ${launcher_file}"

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

    command_name="dv-${app_id#*-}"

    [[ -z "${APP_COMMANDS[${command_name}]+x}" ]] ||
        die "Duplicate command name: ${command_name}"

    APP_COMMANDS["${command_name}"]="${app_id}"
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
# Internal generic kiosk launcher for streaming applications.
#
# Player configuration:
#   /opt/dv/etc/dv-media-player/streaming/streaming.conf
#
# Application configurations:
#   /opt/dv/etc/dv-media-player/streaming/APP_ID.conf
#
# Chrome uses the user's normal default profile.
# Firefox retains an application-specific profile.
#
# ----------------------------------------------------------------------

set -Eeuo pipefail

CONFIG_DIR="/opt/dv/etc/dv-media-player/streaming"
PLAYER_CONFIG="${CONFIG_DIR}/streaming.conf"

usage() {
    cat <<'EOF'
Internal streaming runtime.

Usage:
  dv-streaming APP_ID [OPTIONS]

Options:
  --screen OUTPUT       XRandR output name, e.g. VGA-1
  --browser BROWSER     chrome or firefox
  --exec COMMAND        Execute command after browser exits
  -h, --help            Display help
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

# ----------------------------------------------------------------------
# Load optional player configuration
# ----------------------------------------------------------------------

DEFAULT_SCREEN=""
DEFAULT_BROWSER=""

if [[ -f "${PLAYER_CONFIG}" ]]; then
    echo "Loading player configuration: ${PLAYER_CONFIG}"

    # shellcheck source=/dev/null
    source "${PLAYER_CONFIG}"
fi

# ----------------------------------------------------------------------
# Load application configuration
# ----------------------------------------------------------------------

CONFIG_FILE="${CONFIG_DIR}/${APP_ID}.conf"

[[ -f "${CONFIG_FILE}" ]] || {
    echo "ERROR: Configuration not found: ${CONFIG_FILE}" >&2
    exit 1
}

unset APP_ID APP_NAME APP_URL APP_BROWSER

# shellcheck source=/dev/null
source "${CONFIG_FILE}"

: "${APP_ID:?APP_ID missing}"
: "${APP_NAME:?APP_NAME missing}"
: "${APP_URL:?APP_URL missing}"

# ----------------------------------------------------------------------
# Resolve defaults
# ----------------------------------------------------------------------

# Screen precedence:
#   1. Command-line --screen
#   2. Player DEFAULT_SCREEN
#   3. No screen selection (existing behaviour)
#
# Browser precedence:
#   1. Command-line --browser
#   2. Player DEFAULT_BROWSER
#   3. Application APP_BROWSER
#   4. chrome

SCREEN="${DEFAULT_SCREEN:-}"
BROWSER="${DEFAULT_BROWSER:-${APP_BROWSER:-chrome}}"
AFTER_COMMAND=""

# ----------------------------------------------------------------------
# Process command-line arguments
# ----------------------------------------------------------------------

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

# ----------------------------------------------------------------------
# Resolve browser
# ----------------------------------------------------------------------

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
# Resolve monitor geometry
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
# Browser profile
# ----------------------------------------------------------------------

if [[ "${BROWSER}" == "firefox" ]]; then
    # Keep Firefox profiles separate by application.
    PROFILE_DIR="${HOME}/.config/dv-streaming/${APP_ID}"
    mkdir -p "${PROFILE_DIR}"
fi

echo
echo "Application: ${APP_NAME}"
echo "ID:          ${APP_ID}"
echo "URL:         ${APP_URL}"
echo "Browser:     ${BROWSER}"

if [[ -n "${SCREEN}" ]]; then
    echo "Screen:      ${SCREEN}"
fi

if [[ "${BROWSER}" == "chrome" ]]; then
    echo "Profile:     Default Chrome profile"
else
    echo "Profile:     ${PROFILE_DIR}"
fi

echo

# ----------------------------------------------------------------------
# Launch browser
# ----------------------------------------------------------------------

case "${BROWSER}" in
    chrome)

        # No --user-data-dir argument:
        # Chrome uses its normal default profile, sharing cookies,
        # passwords, account sessions and Chrome Sync.

        "${BROWSER_BIN}" \
            --kiosk \
            --app="${APP_URL}" \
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

# Remove old public generic command link.
rm -f "${SYSTEM_BIN_DIR}/dv-streaming"

# ----------------------------------------------------------------------
# Deploy application configurations
# ----------------------------------------------------------------------

echo
echo "Installing application configurations..."

for config_file in "${CONFIG_FILES[@]}"; do

    install -m 644 \
        "${config_file}" \
        "${CONFIG_DIR}/"

    echo "  $(basename "${config_file}")"
done

# ----------------------------------------------------------------------
# Deploy icons
# ----------------------------------------------------------------------

echo
echo "Installing application icons..."

for app_id in "${APP_IDS[@]}"; do

    install -m 644 \
        "${SOURCE_ICON_DIR}/${app_id}.ico" \
        "${ICON_DIR}/${app_id}.ico"

    echo "  ${app_id}.ico"
done

# ----------------------------------------------------------------------
# Deploy application launchers and wrappers
# ----------------------------------------------------------------------

echo
echo "Installing application commands and desktop launchers..."

for app_id in "${APP_IDS[@]}"; do

    command_name="dv-${app_id#*-}"

    launcher_source="${SOURCE_LAUNCHER_DIR}/${app_id}.desktop"
    system_launcher="${APPLICATION_DIR}/${app_id}.desktop"
    user_launcher="${DESKTOP_DIR}/${app_id}.desktop"

    # Create the application-specific runtime wrapper.
    cat > "${BIN_DIR}/${command_name}" <<EOF
#!/usr/bin/env bash
exec /opt/dv/bin/dv-streaming ${app_id} "\$@"
EOF

    chmod 755 "${BIN_DIR}/${command_name}"

    # Expose the application command.
    ln -sfn \
        "${BIN_DIR}/${command_name}" \
        "${SYSTEM_BIN_DIR}/${command_name}"

    # Prepare the desktop launcher with the correct command.
    TEMP_LAUNCHER="$(mktemp --suffix=.desktop)"

    sed "s|^Exec=.*|Exec=${command_name}|" \
        "${launcher_source}" > "${TEMP_LAUNCHER}"

    desktop-file-validate "${TEMP_LAUNCHER}" ||
        die "Invalid desktop launcher: ${app_id}"

    # Install system-wide launcher.
    install -m 644 \
        "${TEMP_LAUNCHER}" \
        "${system_launcher}"

    # Install desktop shortcut.
    install -m 755 \
        "${TEMP_LAUNCHER}" \
        "${user_launcher}"

    rm -f "${TEMP_LAUNCHER}"

    # Set ownership before applying XFCE trust metadata.
    chown "${USER_NAME}:${USER_NAME}" "${user_launcher}"

    trust_desktop_launcher "${user_launcher}"

    echo "  Command:  ${command_name}"
    echo "  Launcher: ${app_id}"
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

echo "Internal runtime:"
echo "  ${RUNTIME}"

echo
echo "Application commands:"

for command_name in "${!APP_COMMANDS[@]}"; do
    echo "  ${command_name}"
done

echo
echo "Chrome profile:"
echo "  Default user profile (shared)"

echo
echo "Configuration directory:"
echo "  ${CONFIG_DIR}"

echo "Player configuration:"
echo "  ${CONFIG_DIR}/streaming.conf"

if [[ -f "${CONFIG_DIR}/streaming.conf" ]]; then
    echo "  Present (left unchanged)"
else
    echo "  Not present (optional)"
fi

echo
echo "Icons:         ${ICON_DIR}"
echo "Applications:  ${APPLICATION_DIR}"
echo "Shortcuts:     ${DESKTOP_DIR}"

echo
echo "Examples:"
echo "  dv-netflix"
echo "  dv-stan"
echo "  dv-binge"
echo "  dv-netflix --screen VGA-1"
echo "  dv-netflix --browser firefox --screen LVDS-1"
echo "  dv-netflix --exec kodi"

echo
