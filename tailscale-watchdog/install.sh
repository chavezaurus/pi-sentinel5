#!/bin/bash
# Install and start the Tailscale watchdog.
cd "$(dirname "$0")"
sudo install -m 755 tailscale-watchdog.sh /usr/local/bin/
sudo install -m 644 tailscale-watchdog.service tailscale-watchdog.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now tailscale-watchdog.timer
systemctl list-timers tailscale-watchdog.timer
