#!/usr/bin/env bash
set -Eeuo pipefail

# ScreenConnect setup for Ubuntu/Debian systems using GDM.
# For reliable headless graphics, connect a physical HDMI/DP EDID emulator.
# This script intentionally does not replace the system GPU with a software dummy driver.

SCREENCONNECT_URL="https://go.genea.ai/linuxscac"
GDM_CONFIG="/etc/gdm3/custom.conf"

if [[ ${EUID} -ne 0 ]]; then
  echo "Run this script with sudo."
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  echo "Cannot identify this Linux distribution."
  exit 1
fi

# shellcheck disable=SC1091
source /etc/os-release
distribution="${ID:-} ${ID_LIKE:-}"
if [[ ${distribution} != *ubuntu* && ${distribution} != *debian* ]]; then
  echo "This setup is intended for Ubuntu/Debian. Detected: ${PRETTY_NAME:-unknown}"
  exit 1
fi

if [[ ! -f ${GDM_CONFIG} ]]; then
  echo "GDM configuration was not found at ${GDM_CONFIG}."
  echo "This machine may use a different display manager or may not have a desktop installed."
  exit 1
fi

backup_suffix="$(date +%Y%m%d-%H%M%S)"
cp -a "${GDM_CONFIG}" "${GDM_CONFIG}.backup-${backup_suffix}"

echo "Installing download prerequisites..."
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  ca-certificates \
  curl

echo "Disabling Wayland in GDM..."
if grep -Eq '^[[:space:]#]*WaylandEnable=' "${GDM_CONFIG}"; then
  sed -Ei 's/^[[:space:]#]*WaylandEnable=.*/WaylandEnable=false/' "${GDM_CONFIG}"
elif grep -Eq '^\[daemon\][[:space:]]*$' "${GDM_CONFIG}"; then
  sed -i '/^\[daemon\][[:space:]]*$/a WaylandEnable=false' "${GDM_CONFIG}"
else
  printf '\n[daemon]\nWaylandEnable=false\n' >>"${GDM_CONFIG}"
fi

echo "Downloading and validating the ScreenConnect Access agent..."
installer="$(mktemp --suffix=.deb)"
trap 'rm -f "${installer}"' EXIT
curl --fail --location --retry 3 --output "${installer}" "${SCREENCONNECT_URL}"
dpkg-deb --info "${installer}" >/dev/null

echo "Installing ScreenConnect..."
DEBIAN_FRONTEND=noninteractive apt-get install -y "${installer}"

echo
echo "Setup completed. The computer will reboot in 10 seconds."
echo "Press Ctrl+C now to prevent the reboot."
sleep 10
reboot
