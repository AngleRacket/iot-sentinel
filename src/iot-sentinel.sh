#!/bin/sh
# IoT Sentinel - Merlin Router Addon
# IoT device traffic monitoring, anomaly detection, and allowlist-based firewall
# https://github.com/AngleRacket/iot-sentinel

readonly ADDON_NAME="iot-sentinel"
readonly ADDON_DIR="/jffs/addons/${ADDON_NAME}"
readonly CONF_FILE="${ADDON_DIR}/sentinel.conf"
readonly PROFILE_DIR="${ADDON_DIR}/profiles"
readonly LOG_DIR="${ADDON_DIR}/logs"
readonly LIB_DIR="${ADDON_DIR}/lib"
readonly PID_FILE="/tmp/${ADDON_NAME}.pid"
readonly VERSION="0.1.0"

# Load config
load_config() {
    if [ -f "$CONF_FILE" ]; then
        . "$CONF_FILE"
    fi

    # Defaults
    LEARNING_DAYS="${LEARNING_DAYS:-14}"
    POLL_INTERVAL="${POLL_INTERVAL:-60}"
    ARP_WATCH="${ARP_WATCH:-1}"
    ALERT_METHOD="${ALERT_METHOD:-syslog}"
    AUTO_BLOCK_ARP_SPOOF="${AUTO_BLOCK_ARP_SPOOF:-0}"
    LOG_DRIVE="${LOG_DRIVE:-}"
}

# Logging
log_info() { logger -t "$ADDON_NAME" "[INFO] $1"; }
log_warn() { logger -t "$ADDON_NAME" "[WARN] $1"; }
log_alert() { logger -t "$ADDON_NAME" "[ALERT] $1"; }
log_error() { logger -t "$ADDON_NAME" "[ERROR] $1"; }

# Install addon
install() {
    echo "Installing IoT Sentinel v${VERSION}..."

    mkdir -p "$ADDON_DIR" "$PROFILE_DIR" "$LOG_DIR" "$LIB_DIR"

    # Copy files
    cp -f "$(dirname "$0")/lib/"*.sh "$LIB_DIR/" 2>/dev/null
    cp -f "$(dirname "$0")/sentinel.conf.default" "$ADDON_DIR/" 2>/dev/null

    if [ ! -f "$CONF_FILE" ]; then
        cp -f "${ADDON_DIR}/sentinel.conf.default" "$CONF_FILE" 2>/dev/null
    fi

    # Copy main script
    cp -f "$0" "${ADDON_DIR}/${ADDON_NAME}.sh"
    chmod +x "${ADDON_DIR}/${ADDON_NAME}.sh"

    # Hook into Merlin services-start
    if [ -f /jffs/scripts/services-start ]; then
        if ! grep -q "$ADDON_NAME" /jffs/scripts/services-start; then
            echo "" >> /jffs/scripts/services-start
            echo "# IoT Sentinel" >> /jffs/scripts/services-start
            echo "${ADDON_DIR}/${ADDON_NAME}.sh start &" >> /jffs/scripts/services-start
        fi
    else
        cat > /jffs/scripts/services-start << EOF
#!/bin/sh
# IoT Sentinel
${ADDON_DIR}/${ADDON_NAME}.sh start &
EOF
        chmod +x /jffs/scripts/services-start
    fi

    # Hook into firewall-start for iptables rules
    if [ -f /jffs/scripts/firewall-start ]; then
        if ! grep -q "$ADDON_NAME" /jffs/scripts/firewall-start; then
            echo "" >> /jffs/scripts/firewall-start
            echo "# IoT Sentinel firewall rules" >> /jffs/scripts/firewall-start
            echo "${ADDON_DIR}/${ADDON_NAME}.sh firewall &" >> /jffs/scripts/firewall-start
        fi
    else
        cat > /jffs/scripts/firewall-start << EOF
#!/bin/sh
# IoT Sentinel firewall rules
${ADDON_DIR}/${ADDON_NAME}.sh firewall &
EOF
        chmod +x /jffs/scripts/firewall-start
    fi

    # Enable dnsmasq query logging
    if [ -f /jffs/configs/dnsmasq.conf.add ]; then
        if ! grep -q "log-queries" /jffs/configs/dnsmasq.conf.add; then
            echo "log-queries=extra" >> /jffs/configs/dnsmasq.conf.add
        fi
    else
        echo "log-queries=extra" > /jffs/configs/dnsmasq.conf.add
    fi

    echo "IoT Sentinel installed successfully."
    echo "Restart dnsmasq to enable DNS logging: service restart_dnsmasq"
    echo "Start the daemon: ${ADDON_NAME} start"
}

# Uninstall addon
uninstall() {
    echo "Uninstalling IoT Sentinel..."

    stop

    # Remove hooks
    if [ -f /jffs/scripts/services-start ]; then
        sed -i "/${ADDON_NAME}/d" /jffs/scripts/services-start
        sed -i '/# IoT Sentinel/d' /jffs/scripts/services-start
    fi
    if [ -f /jffs/scripts/firewall-start ]; then
        sed -i "/${ADDON_NAME}/d" /jffs/scripts/firewall-start
        sed -i '/# IoT Sentinel/d' /jffs/scripts/firewall-start
    fi

    # Remove dnsmasq logging (only if we added it)
    if [ -f /jffs/configs/dnsmasq.conf.add ]; then
        sed -i '/log-queries=extra/d' /jffs/configs/dnsmasq.conf.add
    fi

    # Clean up firewall rules
    . "${LIB_DIR}/firewall.sh" 2>/dev/null
    firewall_cleanup 2>/dev/null

    # Remove addon directory
    rm -rf "$ADDON_DIR"

    echo "IoT Sentinel uninstalled."
}

# Start daemon
start() {
    load_config

    if [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
        echo "IoT Sentinel is already running (PID: $(cat "$PID_FILE"))"
        return 1
    fi

    log_info "Starting IoT Sentinel v${VERSION}"

    # Source library modules
    . "${LIB_DIR}/profile.sh"
    . "${LIB_DIR}/conntrack-poll.sh"
    . "${LIB_DIR}/dns-monitor.sh"
    . "${LIB_DIR}/arp-watch.sh"
    . "${LIB_DIR}/firewall.sh"
    . "${LIB_DIR}/alert.sh"

    # Apply firewall rules for enforced devices
    firewall_apply_all

    # Start the main polling loop in background
    _daemon_loop &
    echo $! > "$PID_FILE"

    log_info "Daemon started (PID: $(cat "$PID_FILE"))"
    echo "IoT Sentinel started (PID: $(cat "$PID_FILE"))"
}

# Main daemon loop
_daemon_loop() {
    while true; do
        # Poll conntrack for new connections
        conntrack_poll

        # Check ARP table for anomalies
        if [ "$ARP_WATCH" = "1" ]; then
            arp_check
        fi

        # Parse recent DNS queries
        dns_parse_recent

        sleep "$POLL_INTERVAL"
    done
}

# Stop daemon
stop() {
    if [ -f "$PID_FILE" ]; then
        pid=$(cat "$PID_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            kill "$pid"
            rm -f "$PID_FILE"
            log_info "Daemon stopped"
            echo "IoT Sentinel stopped"
        else
            rm -f "$PID_FILE"
            echo "IoT Sentinel was not running (stale PID file removed)"
        fi
    else
        echo "IoT Sentinel is not running"
    fi
}

# Apply firewall rules (called from firewall-start hook)
firewall() {
    load_config
    . "${LIB_DIR}/firewall.sh"
    . "${LIB_DIR}/profile.sh"
    firewall_apply_all
    log_info "Firewall rules applied"
}

# Show status
status() {
    load_config

    echo "IoT Sentinel v${VERSION}"
    echo "========================"

    if [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
        echo "Status:  RUNNING (PID: $(cat "$PID_FILE"))"
    else
        echo "Status:  STOPPED"
    fi

    echo "Config:  ${CONF_FILE}"
    echo ""

    # Count devices by mode
    learning=0
    enforcing=0
    blocked=0

    if [ -d "$PROFILE_DIR" ]; then
        for profile in "$PROFILE_DIR"/*.json; do
            [ -f "$profile" ] || continue
            mode=$(grep -o '"mode":"[^"]*"' "$profile" | head -1 | cut -d'"' -f4)
            case "$mode" in
                learning) learning=$((learning + 1)) ;;
                enforcing) enforcing=$((enforcing + 1)) ;;
                blocked) blocked=$((blocked + 1)) ;;
            esac
        done
    fi

    echo "Devices: ${learning} learning, ${enforcing} enforcing, ${blocked} blocked"
    echo ""

    # Recent alerts
    if [ -f "${LOG_DIR}/alerts.log" ]; then
        echo "Recent Alerts (last 5):"
        tail -5 "${LOG_DIR}/alerts.log"
    else
        echo "No alerts recorded."
    fi
}

# List devices
devices() {
    printf "%-19s %-17s %-10s %-8s %s\n" "MAC" "IP" "MODE" "CONNS" "FIRST SEEN"
    printf "%-19s %-17s %-10s %-8s %s\n" "---" "--" "----" "-----" "----------"

    if [ -d "$PROFILE_DIR" ]; then
        for profile in "$PROFILE_DIR"/*.json; do
            [ -f "$profile" ] || continue
            mac=$(grep -o '"mac":"[^"]*"' "$profile" | head -1 | cut -d'"' -f4)
            ip=$(grep -o '"last_ip":"[^"]*"' "$profile" | head -1 | cut -d'"' -f4)
            mode=$(grep -o '"mode":"[^"]*"' "$profile" | head -1 | cut -d'"' -f4)
            conns=$(grep -o '"dest_count":[0-9]*' "$profile" | head -1 | cut -d':' -f2)
            first=$(grep -o '"first_seen":"[^"]*"' "$profile" | head -1 | cut -d'"' -f4)
            printf "%-19s %-17s %-10s %-8s %s\n" "$mac" "$ip" "$mode" "${conns:-0}" "$first"
        done
    fi
}

# Show profile for a device
show_profile() {
    mac=$(echo "$1" | tr '[:lower:]' '[:upper:]' | tr ':' '-')
    profile_file="${PROFILE_DIR}/${mac}.json"

    if [ ! -f "$profile_file" ]; then
        echo "No profile found for MAC: $1"
        return 1
    fi

    cat "$profile_file"
}

# Switch device to enforce mode
enforce_device() {
    mac=$(echo "$1" | tr '[:lower:]' '[:upper:]' | tr ':' '-')
    profile_file="${PROFILE_DIR}/${mac}.json"

    if [ ! -f "$profile_file" ]; then
        echo "No profile found for MAC: $1"
        return 1
    fi

    . "${LIB_DIR}/profile.sh"
    . "${LIB_DIR}/firewall.sh"
    profile_set_mode "$mac" "enforcing"
    firewall_apply_device "$mac"
    echo "Device $1 switched to ENFORCING mode"
}

# Block a device
block_device() {
    mac=$(echo "$1" | tr '[:lower:]' '[:upper:]' | tr ':' '-')

    . "${LIB_DIR}/profile.sh"
    . "${LIB_DIR}/firewall.sh"
    profile_set_mode "$mac" "blocked"
    firewall_block_device "$mac"
    echo "Device $1 BLOCKED"
}

# Unblock a device
unblock_device() {
    mac=$(echo "$1" | tr '[:lower:]' '[:upper:]' | tr ':' '-')

    . "${LIB_DIR}/profile.sh"
    . "${LIB_DIR}/firewall.sh"
    profile_set_mode "$mac" "learning"
    firewall_unblock_device "$mac"
    echo "Device $1 unblocked (back to learning mode)"
}

# Allow a destination for a device
allow_dest() {
    mac=$(echo "$1" | tr '[:lower:]' '[:upper:]' | tr ':' '-')
    dest="$2"

    . "${LIB_DIR}/profile.sh"
    . "${LIB_DIR}/firewall.sh"
    profile_add_allowed "$mac" "$dest"
    firewall_apply_device "$mac"
    echo "Allowed $dest for device $1"
}

# Show recent alerts
show_alerts() {
    count="${1:-20}"
    if [ -f "${LOG_DIR}/alerts.log" ]; then
        tail -"$count" "${LOG_DIR}/alerts.log"
    else
        echo "No alerts recorded."
    fi
}

# CLI entrypoint
case "$1" in
    install)   install ;;
    uninstall) uninstall ;;
    start)     start ;;
    stop)      stop ;;
    restart)   stop; sleep 2; start ;;
    firewall)  firewall ;;
    status)    status ;;
    devices)   devices ;;
    profile)   show_profile "$2" ;;
    enforce)   enforce_device "$2" ;;
    block)     block_device "$2" ;;
    unblock)   unblock_device "$2" ;;
    allow)     allow_dest "$2" "$3" ;;
    alerts)    show_alerts "$2" ;;
    version)   echo "IoT Sentinel v${VERSION}" ;;
    *)
        echo "IoT Sentinel v${VERSION}"
        echo ""
        echo "Usage: $0 {command} [args]"
        echo ""
        echo "Commands:"
        echo "  install    Install addon and hooks"
        echo "  uninstall  Remove addon completely"
        echo "  start      Start the monitoring daemon"
        echo "  stop       Stop the daemon"
        echo "  restart    Restart the daemon"
        echo "  status     Show status and device counts"
        echo "  devices    List all monitored devices"
        echo "  profile    Show device profile (MAC)"
        echo "  enforce    Switch device to enforce mode (MAC)"
        echo "  block      Block a device completely (MAC)"
        echo "  unblock    Unblock a device (MAC)"
        echo "  allow      Allow destination for device (MAC IP|domain)"
        echo "  alerts     Show recent alerts [count]"
        echo "  version    Show version"
        ;;
esac
