#!/bin/bash
# Tailscale watchdog: detects a lost Tailscale connection and repairs it.
# Run periodically as root by tailscale-watchdog.timer.
#
# Escalation, one step per failed check:
#   1. no internet       -> reset networking (works for Wi-Fi and Ethernet)
#   2. tailscale unhealthy -> 'tailscale up', then restart tailscaled
#   3. still failing after MAX_FAILURES checks -> reboot (only if uptime > MIN_UPTIME)

MAX_FAILURES=6          # consecutive failed checks before rebooting (6 x 5 min = 30 min)
MIN_UPTIME=1800         # never reboot within 30 min of boot (prevents reboot loops)
STATE=/run/tailscale-watchdog.failures   # /run is cleared at boot

log() { echo "$*"; logger -t tailscale-watchdog "$*"; }

internet_ok() {
    ping -c 2 -W 3 1.1.1.1 >/dev/null 2>&1 || ping -c 2 -W 3 8.8.8.8 >/dev/null 2>&1
}

tailscale_ok() {
    tailscale status --peers=false --json 2>/dev/null | python3 -c '
import sys, json
d = json.load(sys.stdin)
sys.exit(0 if d.get("BackendState") == "Running" and d.get("Self", {}).get("Online") else 1)'
}

failures=$(cat "$STATE" 2>/dev/null || echo 0)

if internet_ok && tailscale_ok; then
    [ "$failures" -gt 0 ] && log "Connection healthy again after $failures failed check(s)"
    echo 0 > "$STATE"
    exit 0
fi

failures=$((failures + 1))
echo "$failures" > "$STATE"

if ! internet_ok; then
    log "No internet (failure $failures/$MAX_FAILURES); resetting networking"
    if command -v nmcli >/dev/null; then
        nmcli networking off >/dev/null 2>&1
        sleep 2
        nmcli networking on >/dev/null 2>&1
    else
        systemctl restart dhcpcd   # older Raspberry Pi OS without NetworkManager
    fi
else
    log "Internet OK but Tailscale offline (failure $failures/$MAX_FAILURES); restarting Tailscale"
    if [ $((failures % 2)) -eq 1 ]; then
        timeout 30 tailscale up >/dev/null 2>&1
    else
        systemctl restart tailscaled
    fi
fi

uptime_s=$(cut -d. -f1 /proc/uptime)
if [ "$failures" -ge "$MAX_FAILURES" ] && [ "$uptime_s" -ge "$MIN_UPTIME" ]; then
    log "Still offline after $failures checks; rebooting"
    systemctl reboot
fi
