#!/usr/bin/env bash
set -Eeuo pipefail

# ScreenConnect setup for Ubuntu/Debian systems using GDM.
# Provides a software-backed 1280x720 display for reliable headless access.

SCREENCONNECT_URL="https://go.genea.ai/linuxscac"
GDM_CONFIG="/etc/gdm3/custom.conf"
VIRTUAL_DISPLAY_CONFIG="/etc/X11/xorg.conf.d/20-virtual-display.conf"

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

echo "Installing required packages..."
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  ca-certificates \
  curl \
  xserver-xorg-video-dummy

echo "Disabling Wayland in GDM..."
if grep -Eq '^[[:space:]#]*WaylandEnable=' "${GDM_CONFIG}"; then
  sed -Ei 's/^[[:space:]#]*WaylandEnable=.*/WaylandEnable=false/' "${GDM_CONFIG}"
elif grep -Eq '^\[daemon\][[:space:]]*$' "${GDM_CONFIG}"; then
  sed -i '/^\[daemon\][[:space:]]*$/a WaylandEnable=false' "${GDM_CONFIG}"
else
  printf '\n[daemon]\nWaylandEnable=false\n' >>"${GDM_CONFIG}"
fi

echo "Configuring a 1280x720 software display..."
install -d -m 0755 "$(dirname "${VIRTUAL_DISPLAY_CONFIG}")"
if [[ -e ${VIRTUAL_DISPLAY_CONFIG} ]]; then
  cp -a \
    "${VIRTUAL_DISPLAY_CONFIG}" \
    "${VIRTUAL_DISPLAY_CONFIG}.backup-${backup_suffix}"
fi

cat >"${VIRTUAL_DISPLAY_CONFIG}" <<'EOF'
Section "Monitor"
    Identifier "VirtualMonitor"
    HorizSync 28.0-80.0
    VertRefresh 48.0-75.0
    Modeline "1280x720" 74.50 1280 1344 1472 1664 720 723 728 748 -HSync +Vsync
    Option "PreferredMode" "1280x720"
EndSection

Section "Device"
    Identifier "VirtualDevice"
    Driver "dummy"
    VideoRam 256000
EndSection

Section "Screen"
    Identifier "VirtualScreen"
    Device "VirtualDevice"
    Monitor "VirtualMonitor"
    DefaultDepth 24
    SubSection "Display"
        Depth 24
        Modes "1280x720"
        Virtual 1280 720
    EndSubSection
EndSection

Section "ServerLayout"
    Identifier "VirtualLayout"
    Screen 0 "VirtualScreen"
    Option "AutoAddGPU" "false"
EndSection
EOF

chmod 0644 "${VIRTUAL_DISPLAY_CONFIG}"

echo "Downloading and validating the ScreenConnect Access agent..."
installer="$(mktemp --suffix=.deb)"
trap 'rm -f "${installer}"' EXIT
curl --fail --location --retry 3 --output "${installer}" "${SCREENCONNECT_URL}"
dpkg-deb --info "${installer}" >/dev/null

echo "Installing ScreenConnect..."
DEBIAN_FRONTEND=noninteractive apt-get install -y "${installer}"

echo
echo "Setup completed. The computer will reboot in 10 seconds."
echo "The software display will be available at 1280x720 after reboot."
echo "To restore physical graphics, remove ${VIRTUAL_DISPLAY_CONFIG} and reboot."
echo "Press Ctrl+C now to prevent the reboot."
sleep 10
reboot
