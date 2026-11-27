
#!/usr/bin/env bash
#
# streaming.sh
#
# Install streaming applications and the shared dv-streaming runtime.
#
# Repository layout:
#   streaming/
#     configs/*.conf
#     icons/*
#     launchers/*.desktop
#
# Installed layout:
#   /opt/dv/bin/dv-streaming
#   /opt/dv/etc/dv-media-player/streaming/*.conf
#   /opt/dv/share/icons/*
#   /usr/share/applications/*.desktop
#   /usr/local/bin/dv-streaming
#

set -euo pipefail

# ----------------------------------------------------------------------
# Paths and settings
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

SOURCE_DIR="${REPO_ROOT}/streaming"
SOURCE_CONFIGS="${SOURCE_DIR}/configs"
SOURCE_ICONS="${SOURCE_DIR}/icons"
SOURCE_LAUNCHERS="${SOURCE_DIR}/launchers"

DV_ROOT="/opt/dv"
BIN_DIR="${DV_ROOT}/bin"
CONFIG_DIR="${DV_ROOT}/etc/dv-media-player/streaming"
ICON_DIR="${DV_ROOT}/share/icons"

SYSTEM_LAUNCHER_DIR="/usr/share/applications"
USER_NAME="leonardo"

RUNTIME="${BIN_DIR}/dv-streaming"
LINK="/usr/local/bin/dv-streaming"

# ----------------------------------------------------------------------
# Checks
# ----------------------------------------------------------------------

if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: Run this script as root."
    echo "Example: sudo $0"
    exit 1
fi

for dir in "${SOURCE_CONFIGS}" "${SOURCE_ICONS}" "${SOURCE_LAUNCHERS}"; do
    if [[ ! -d "${dir}" ]]; then
        echo "ERROR: Missing source directory: ${dir}"
        exit 1
    fi
done

if ! id "${USER_NAME}" >/dev/null 2>&1; then
    echo "ERROR: User '${USER_NAME}' does not exist."
    exit 1
fi

USER_HOME="$(getent passwd "${USER_NAME}" | cut -d: -f6)"
DESKTOP_DIR="${USER_HOME}/Desktop"

mkdir -p \
    "${BIN_DIR}" \
    "${CONFIG_DIR}" \
    "${ICON_DIR}" \
    "${SYSTEM_LAUNCHER_DIR}" \
    "${DESKTOP_DIR}"

# ----------------------------------------------------------------------
# Dependencies
# ----------------------------------------------------------------------

echo "Installing streaming dependencies..."

apt-get update

apt-get install -y \
    x11-xserver-utils \
    desktop-file-utils

# Chrome is installed by the core Chrome build script.
# Firefox is optional and can be installed separately if required.

# ----------------------------------------------------------------------
# Generic streaming runtime
# ----------------------------------------------------------------------

echo "Installing dv-streaming runtime..."

cat > "${RUNTIME}" <<'RUNTIME_EOF'
#!/usr/bin/env bash
#
# dv-streaming
#
# Generic kiosk launcher for configured streaming applications.
#
# Usage:
#   dv-streaming APP_ID [--screen OUTPUT] [--browser chrome|firefox]
#                       [--exec COMMAND]
#

set -euo pipefail

CONFIG_DIR="/opt/dv/etc/dv-media-player/streaming"

usage() {
    cat <<'EOF'
Usage:
  dv-streaming APP_ID [OPTIONS]

Options:
  --screen OUTPUT       XRandR output name, e.g. VGA-1
  --browser BROWSER     chrome or firefox
  --exec COMMAND        Run command after browser exits
  -h, --help            Show this help

Example:
  dv-streaming GL-netflix --screen VGA-1
EOF
}

if [[ $# -lt 1 ]]; then
    usage
    exit 1
fi

APP_ID="$1"
shift

CONFIG_FILE="${CONFIG_DIR}/${APP_ID}.conf"

if [[ ! -f "${CONFIG_FILE}" ]]; then
    echo "ERROR: Application configuration not found:"
    echo "  ${CONFIG_FILE}"
    exit 1
fi

# Configuration files are maintained as trusted local application
# definitions in the dv-media-players repository.
# shellcheck source=/dev/null
source "${CONFIG_FILE}"

: "${APP_NAME:?Missing APP_NAME in ${CONFIG_FILE}}"
: "${APP_URL:?Missing APP_URL in ${CONFIG_FILE}}"
: "${APP_BROWSER:=chrome}"

BROWSER="${APP_BROWSER}"
SCREEN=""
AFTER_COMMAND=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --screen)
            [[ $# -ge 2 ]] || { echo "ERROR: --screen requires an output name."; exit 1; }
            SCREEN="$2"
            shift 2
            ;;
        --browser)
            [[ $# -ge 2 ]] || { echo "ERROR: --browser requires a value."; exit 1; }
            BROWSER="$2"
            shift 2
            ;;
        --exec)
            [[ $# -ge 2 ]] || { echo "ERROR: --exec requires a command."; exit 1; }
            AFTER_COMMAND="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown option: $1"
            usage
            exit 1
            ;;
    esac
done

# Resolve the browser executable.
case "${BROWSER}" in
    chrome)
        BROWSER_BIN="$(command -v google-chrome || command -v google-chrome-stable || true)"
        ;;
    firefox)
        BROWSER_BIN="$(command -v firefox-esr || command -v firefox || true)"
        ;;
    *)
        echo "ERROR: Unsupported browser: ${BROWSER}"
        exit 1
        ;;
esac

if [[ -z "${BROWSER_BIN}" ]]; then
    echo "ERROR: Browser '${BROWSER}' is not installed."
    exit 1
fi

if [[ -z "${DISPLAY:-}" ]]; then
    echo "ERROR: No X11 DISPLAY is available."
    exit 1
fi

# Resolve an optional XRandR output to its active geometry.
WINDOW_POSITION=()
WINDOW_SIZE=()

if [[ -n "${SCREEN}" ]]; then
    if ! command -v xrandr >/dev/null 2>&1; then
        echo "ERROR: xrandr is not installed."
        exit 1
    fi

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

    if [[ -z "${GEOMETRY}" ]]; then
        echo "ERROR: Cannot find an active display geometry for ${SCREEN}."
        exit 1
    fi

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

PROFILE_DIR="${HOME}/.config/dv-streaming/${APP_ID}"

mkdir -p "${PROFILE_DIR}"

echo "Starting ${APP_NAME}"
echo "URL: ${APP_URL}"
echo "Browser: ${BROWSER}"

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

if [[ -n "${AFTER_COMMAND}" ]]; then
    echo "Running post-browser command: ${AFTER_COMMAND}"
    bash -lc "${AFTER_COMMAND}"
fi
RUNTIME_EOF

chmod 755 "${RUNTIME}"
ln -sfn "${RUNTIME}" "${LINK}"

# ----------------------------------------------------------------------
# Deploy application configurations
# ----------------------------------------------------------------------

echo "Deploying application configurations..."

shopt -s nullglob
CONFIG_FILES=("${SOURCE_CONFIGS}"/*.conf)

if [[ ${#CONFIG_FILES[@]} -eq 0 ]]; then
    echo "ERROR: No application configurations found in ${SOURCE_CONFIGS}"
    exit 1
fi

for file in "${CONFIG_FILES[@]}"; do
    cp -f "${file}" "${CONFIG_DIR}/"
    echo "  Config: $(basename "${file}")"
done

# ----------------------------------------------------------------------
# Deploy application icons
# ----------------------------------------------------------------------

echo "Deploying application icons..."

ICON_FILES=("${SOURCE_ICONS}"/*)

for file in "${ICON_FILES[@]}"; do
    [[ -f "${file}" ]] || continue
    cp -f "${file}" "${ICON_DIR}/"
    echo "  Icon: $(basename "${file}")"
done

# ----------------------------------------------------------------------
# Deploy desktop launchers
# ----------------------------------------------------------------------

echo "Deploying desktop launchers..."

LAUNCHER_FILES=("${SOURCE_LAUNCHERS}"/*.desktop)

for file in "${LAUNCHER_FILES[@]}"; do
    [[ -f "${file}" ]] || continue

    LAUNCHER_NAME="$(basename "${file}")"

    # Install system-wide launcher.
    install -m 755 "${file}" \
        "${SYSTEM_LAUNCHER_DIR}/${LAUNCHER_NAME}"

    # Install a copy on the user's desktop.
    install -m 755 "${file}" \
        "${DESKTOP_DIR}/${LAUNCHER_NAME}"

    chown "${USER_NAME}:${USER_NAME}" \
        "${DESKTOP_DIR}/${LAUNCHER_NAME}"

    echo "  Launcher: ${LAUNCHER_NAME}"
done

# ----------------------------------------------------------------------
# Refresh desktop database
# ----------------------------------------------------------------------

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "${SYSTEM_LAUNCHER_DIR}" || true
fi

# ----------------------------------------------------------------------
# Complete
# ----------------------------------------------------------------------

echo
echo "Streaming installation complete."
echo
echo "Runtime:"
echo "  ${RUNTIME}"
echo
echo "Applications installed:"
for file in "${CONFIG_FILES[@]}"; do
    echo "  $(basename "${file}" .conf)"
done
echo
echo "Desktop launchers:"
echo "  ${DESKTOP_DIR}"
echo
