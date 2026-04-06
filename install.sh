#!/bin/sh
# IoT Sentinel - Quick Installer
# Downloads and installs the latest version from GitHub

set -e

REPO="AngleRacket/iot-sentinel"
BRANCH="main"
ADDON_DIR="/jffs/addons/iot-sentinel"
TMP_DIR="/tmp/iot-sentinel-install"

echo "IoT Sentinel Installer"
echo "======================"

# Check we're running on Merlin
if [ ! -d /jffs ]; then
    echo "ERROR: /jffs not found. This addon requires Asuswrt-Merlin firmware."
    exit 1
fi

# Download
echo "Downloading from GitHub..."
rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR"

curl -fsSL "https://github.com/${REPO}/archive/refs/heads/${BRANCH}.tar.gz" | \
    tar -xz -C "$TMP_DIR" --strip-components=1

# Install
echo "Installing..."
mkdir -p "$ADDON_DIR"
cp -rf "${TMP_DIR}/src/"* "$ADDON_DIR/"
chmod +x "${ADDON_DIR}/iot-sentinel.sh"
chmod +x "${ADDON_DIR}/lib/"*.sh

# Run addon installer
"${ADDON_DIR}/iot-sentinel.sh" install

# Clean up
rm -rf "$TMP_DIR"

echo ""
echo "Installation complete!"
echo "Start monitoring: /jffs/addons/iot-sentinel/iot-sentinel.sh start"
echo ""
echo "Create a symlink for easy access:"
echo "  ln -sf ${ADDON_DIR}/iot-sentinel.sh /opt/bin/iot-sentinel"
