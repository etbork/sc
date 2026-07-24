#!/usr/bin/env bash
set -Eeuo pipefail

# ScreenConnect setup for Ubuntu/Debian systems using GDM.
# A physical display or HDMI/DP EDID emulator is preferred. When no connected
# display is detected, the script creates a 1920x1080 software display for Xorg.

SCREENCONNECT_URL="https://go.genea.ai/linuxscac"
GDM_CONFIG="/etc/gdm3/custom.conf"
XORG_DUMMY_CONFIG="/etc/X11/xorg.conf.d/20-screenconnect-dummy.conf"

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

display_connected=false
shopt -s nullglob
for status_file in /sys/class/drm/card*-*/status; do
  if [[ $(<"${status_file}") == connected ]]; then
    display_connected=true
    break
  fi
done
shopt -u nullglob

if [[ ${display_connected} == false ]]; then
  echo "No connected display was detected. Installing an Xorg virtual display..."
  DEBIAN_FRONTEND=noninteractive apt-get install -y xserver-xorg-video-dummy

  install -d -m 0755 "$(dirname "${XORG_DUMMY_CONFIG}")"
  if [[ -f ${XORG_DUMMY_CONFIG} ]]; then
    cp -a \
      "${XORG_DUMMY_CONFIG}" \
      "${XORG_DUMMY_CONFIG}.backup-${backup_suffix}"
  fi

  cat >"${XORG_DUMMY_CONFIG}" <<'XORG'
Section "ServerFlags"
    Option "AutoAddGPU" "false"
EndSection

Section "Device"
    Identifier "ScreenConnectDummyDevice"
    Driver "dummy"
    VideoRam 256000
EndSection

Section "Monitor"
    Identifier "ScreenConnectDummyMonitor"
    HorizSync 28.0-80.0
    VertRefresh 48.0-75.0
    Modeline "1920x1080" 148.50 1920 2008 2052 2200 1080 1084 1089 1125 +HSync +VSync
    Option "PreferredMode" "1920x1080"
EndSection

Section "Screen"
    Identifier "ScreenConnectDummyScreen"
    Device "ScreenConnectDummyDevice"
    Monitor "ScreenConnectDummyMonitor"
    DefaultDepth 24
    SubSection "Display"
        Depth 24
        Modes "1920x1080"
        Virtual 1920 1080
    EndSubSection
EndSection

Section "ServerLayout"
    Identifier "ScreenConnectDummyLayout"
    Screen 0 "ScreenConnectDummyScreen" 0 0
EndSection
XORG

  echo "Configured a 1920x1080 Xorg virtual display."
  echo "Remove ${XORG_DUMMY_CONFIG} before returning to physical GPU outputs."
else
  echo "A connected display was detected; preserving the hardware display path."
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
