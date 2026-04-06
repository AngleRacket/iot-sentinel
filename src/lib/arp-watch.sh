#!/bin/sh
# IoT Sentinel - ARP Spoof Detection
# Monitors ARP table for IP-MAC binding changes

readonly ARP_BINDINGS_FILE="${ADDON_DIR}/arp-bindings.dat"

# Check ARP table for anomalies
arp_check() {
    # Build current ARP snapshot
    arp_current=$(cat /proc/net/arp | tail -n +2 | awk '$4 != "00:00:00:00:00:00" {print $1, toupper($4)}')

    # Load known bindings
    if [ ! -f "$ARP_BINDINGS_FILE" ]; then
        echo "$arp_current" > "$ARP_BINDINGS_FILE"
        return 0
    fi

    # Check for IP-MAC changes (potential ARP spoof)
    echo "$arp_current" | while IFS=' ' read -r ip mac; do
        [ -z "$ip" ] || [ -z "$mac" ] && continue

        known_mac=$(grep "^${ip} " "$ARP_BINDINGS_FILE" | awk '{print $2}')

        if [ -n "$known_mac" ] && [ "$known_mac" != "$mac" ]; then
            # MAC changed for this IP!
            alert_arp_spoof "$ip" "$known_mac" "$mac"

            if [ "$AUTO_BLOCK_ARP_SPOOF" = "1" ]; then
                log_alert "Auto-blocking ARP spoofer: ${mac} claiming ${ip} (belongs to ${known_mac})"
                . "${LIB_DIR}/firewall.sh"
                firewall_block_device "$(echo "$mac" | tr ':' '-')"
            fi
        fi
    done

    # Update bindings file
    echo "$arp_current" > "$ARP_BINDINGS_FILE"
}
