#!/bin/sh
# IoT Sentinel - Firewall Management
# Per-device iptables chain management for allowlist enforcement

readonly CHAIN_PREFIX="SENTINEL"

# Create the main sentinel chain if it doesn't exist
firewall_init() {
    if ! iptables -L "${CHAIN_PREFIX}_FORWARD" -n >/dev/null 2>&1; then
        iptables -N "${CHAIN_PREFIX}_FORWARD"
        iptables -I FORWARD -j "${CHAIN_PREFIX}_FORWARD"
        log_info "Created main firewall chain"
    fi
}

# Get the chain name for a device
_device_chain() {
    mac=$(echo "$1" | tr ':' '_' | tr '-' '_')
    echo "${CHAIN_PREFIX}_${mac}"
}

# Apply firewall rules for all enforced/blocked devices
firewall_apply_all() {
    firewall_init

    for mac in $(profile_list_macs); do
        mode=$(profile_get_mode "$mac")
        case "$mode" in
            enforcing) firewall_apply_device "$mac" ;;
            blocked) firewall_block_device "$mac" ;;
        esac
    done
}

# Apply allowlist rules for a specific device
firewall_apply_device() {
    mac_dash="$1"
    mac_colon=$(echo "$mac_dash" | tr '-' ':')
    chain=$(_device_chain "$mac_dash")
    profile_file=$(profile_path "$mac_dash")

    [ -f "$profile_file" ] || return 1

    firewall_init

    # Remove existing chain for this device
    iptables -D "${CHAIN_PREFIX}_FORWARD" -m mac --mac-source "$mac_colon" -j "$chain" 2>/dev/null
    iptables -F "$chain" 2>/dev/null
    iptables -X "$chain" 2>/dev/null

    # Create new chain
    iptables -N "$chain"

    # Allow established/related connections
    iptables -A "$chain" -m state --state ESTABLISHED,RELATED -j ACCEPT

    # Allow DNS (needed for resolution)
    iptables -A "$chain" -p udp --dport 53 -j ACCEPT
    iptables -A "$chain" -p tcp --dport 53 -j ACCEPT

    # Allow NTP
    iptables -A "$chain" -p udp --dport 123 -j ACCEPT

    # Add rules for each allowed destination
    grep -o '"[0-9][0-9.]*"' "$profile_file" | tr -d '"' | sort -u | while read -r dest_ip; do
        [ -z "$dest_ip" ] && continue
        iptables -A "$chain" -d "$dest_ip" -j ACCEPT
    done

    # Log and drop everything else
    iptables -A "$chain" -j LOG --log-prefix "[SENTINEL-BLOCK] " --log-level 4
    iptables -A "$chain" -j DROP

    # Hook into main chain
    iptables -I "${CHAIN_PREFIX}_FORWARD" -m mac --mac-source "$mac_colon" -j "$chain"

    log_info "Firewall rules applied for device ${mac_colon}"
}

# Block a device completely
firewall_block_device() {
    mac_dash="$1"
    mac_colon=$(echo "$mac_dash" | tr '-' ':')
    chain=$(_device_chain "$mac_dash")

    firewall_init

    # Remove existing chain
    iptables -D "${CHAIN_PREFIX}_FORWARD" -m mac --mac-source "$mac_colon" -j "$chain" 2>/dev/null
    iptables -F "$chain" 2>/dev/null
    iptables -X "$chain" 2>/dev/null

    # Create block chain
    iptables -N "$chain"
    iptables -A "$chain" -j LOG --log-prefix "[SENTINEL-BLOCKED] " --log-level 4
    iptables -A "$chain" -j DROP

    # Hook into main chain
    iptables -I "${CHAIN_PREFIX}_FORWARD" -m mac --mac-source "$mac_colon" -j "$chain"

    # Also block at Layer 2
    ebtables -I FORWARD -s "$mac_colon" -j DROP 2>/dev/null
    ebtables -I INPUT -s "$mac_colon" -j DROP 2>/dev/null

    log_info "Device ${mac_colon} BLOCKED"
}

# Unblock a device
firewall_unblock_device() {
    mac_dash="$1"
    mac_colon=$(echo "$mac_dash" | tr '-' ':')
    chain=$(_device_chain "$mac_dash")

    # Remove iptables rules
    iptables -D "${CHAIN_PREFIX}_FORWARD" -m mac --mac-source "$mac_colon" -j "$chain" 2>/dev/null
    iptables -F "$chain" 2>/dev/null
    iptables -X "$chain" 2>/dev/null

    # Remove ebtables rules
    ebtables -D FORWARD -s "$mac_colon" -j DROP 2>/dev/null
    ebtables -D INPUT -s "$mac_colon" -j DROP 2>/dev/null

    log_info "Device ${mac_colon} unblocked"
}

# Clean up all sentinel firewall rules
firewall_cleanup() {
    # Remove main chain reference
    iptables -D FORWARD -j "${CHAIN_PREFIX}_FORWARD" 2>/dev/null

    # Flush and delete all sentinel chains
    for chain in $(iptables -L -n 2>/dev/null | grep "^Chain ${CHAIN_PREFIX}" | awk '{print $2}'); do
        iptables -F "$chain" 2>/dev/null
        iptables -X "$chain" 2>/dev/null
    done

    log_info "All firewall rules cleaned up"
}
