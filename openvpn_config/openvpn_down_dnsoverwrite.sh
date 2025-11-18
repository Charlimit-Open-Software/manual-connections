#!/usr/bin/env bash

# Remove process and route information when connection closes
rm -f /opt/piavpn-manual/pia_pid /opt/piavpn-manual/route_info

# Replace resolv.conf with original stored as backup
if [[ -f /opt/piavpn-manual/resolv_conf_backup ]]; then
  cat /opt/piavpn-manual/resolv_conf_backup > /etc/resolv.conf
fi
