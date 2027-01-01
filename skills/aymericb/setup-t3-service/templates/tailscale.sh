#!/usr/bin/env bash
# Runs Tailscale inside the dev container so T3 Code is reachable from other devices on the tailnet.
# The container has no systemd, so this starts tailscaled itself. Userspace networking needs no TUN
# device or extra capabilities, but it forwards any port the tailnet policy allows to the same port
# on 127.0.0.1: the policy, not this script, is what limits access to Serve (443) and SSH (22).
# Node state lives in /var/lib/tailscale, mounted from .state/tailscale, so it survives rebuilds.
set -euo pipefail

ts_hostname="${TS_HOSTNAME:-__CONTAINER_HOSTNAME__}"
ts_tags="${TS_TAGS:-__TAILSCALE_TAG__}"
state_dir="/var/lib/tailscale"
socket="/var/run/tailscale/tailscaled.sock"
log_file="/tmp/tailscaled.log"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Empty when tailscaled is not running.
backendState() {
    tailscale status --json 2>/dev/null | jq -r '.BackendState // empty' || true
}

isLoggedIn() {
    [ "$(backendState)" = "Running" ]
}

start() {
    if ! command -v tailscaled >/dev/null 2>&1; then
        echo "tailscaled is not installed; rebuild the dev container" >&2
        return 1
    fi
    if pgrep -x tailscaled >/dev/null; then
        echo "tailscaled already running"
    else
        sudo mkdir -p "$state_dir" "$(dirname "$socket")"
        sudo nohup setsid tailscaled \
            --tun=userspace-networking \
            --statedir="$state_dir" \
            --socket="$socket" \
            >>"$log_file" 2>&1 </dev/null &
        echo "tailscaled starting, logging to $log_file"
    fi
    # Wait until the saved sign-in is restored, not just until the daemon answers: T3 decides
    # whether to publish itself on the tailnet when it starts, right after this returns.
    local state deadline=$((SECONDS + 20))
    while true; do
        state="$(backendState)"
        case "$state" in
            Running) echo "Tailscale is signed in"; return 0 ;;
            NeedsLogin | NeedsMachineAuth | Stopped)
                echo "Tailscale is not connected ($state); run: $script_dir/tailscale.sh up"
                return 0
                ;;
        esac
        if [ "$SECONDS" -ge "$deadline" ]; then
            echo "Timed out waiting for Tailscale (state: ${state:-not running}); see $log_file" >&2
            return 1
        fi
        sleep 0.5
    done
}

# Sign in. Interactive the first time (prints a login URL); the saved state keeps the container
# signed in afterwards. Set TS_AUTHKEY to sign in with an auth key instead.
# Restarts T3, which only publishes itself if Tailscale is signed in when it starts.
up() {
    start
    local args=(
        --hostname="$ts_hostname"
        --ssh
        # Lets t3, running as this user, configure Tailscale Serve.
        --operator="$(id -un)"
    )
    if [ -n "$ts_tags" ]; then
        args+=(--advertise-tags="$ts_tags")
    fi
    if [ -n "${TS_AUTHKEY:-}" ]; then
        args+=(--auth-key="$TS_AUTHKEY")
    fi
    sudo tailscale up "${args[@]}"
    echo "Signed in as $(dnsName)"
    "$script_dir/t3-service.sh" restart
}

stop() {
    sudo pkill -x tailscaled 2>/dev/null && echo "tailscaled stopped" || echo "tailscaled not running"
}

status() {
    local state
    state="$(backendState)"
    case "$state" in
        "") echo "tailscaled not running" ;;
        Running)
            echo "Signed in as $(dnsName)"
            tailscale serve status 2>/dev/null || true
            ;;
        *) echo "tailscaled running but not connected ($state); run: $script_dir/tailscale.sh up" ;;
    esac
    echo "Log: $log_file"
}

dnsName() {
    tailscale status --json | jq -r '.Self.DNSName | rtrimstr(".")'
}

case "${1:-start}" in
    start) start ;;
    up) up ;;
    stop) stop ;;
    status) status ;;
    logged-in) isLoggedIn ;;
    dns-name) dnsName ;;
    *)
        echo "Usage: $0 {start|up|stop|status|logged-in|dns-name}" >&2
        exit 1
        ;;
esac
