#!/bin/sh
# IoT Sentinel - Conntrack Polling
# Polls /proc/net/nf_conntrack to discover device connections

# Poll conntrack and update device profiles
conntrack_poll() {
    # Read current connections from conntrack
    # Format: ipv4 2 tcp 6 ... src=192.168.1.x dst=1.2.3.4 sport=... dport=...
    cat /proc/net/nf_conntrack 2>/dev/null | while IFS= read -r line; do
        # Extract source and destination
        src=$(echo "$line" | grep -o 'src=[0-9.]*' | head -1 | cut -d= -f2)
        dst=$(echo "$line" | grep -o 'dst=[0-9.]*' | head -1 | cut -d= -f2)
        dport=$(echo "$line" | grep -o 'dport=[0-9]*' | head -1 | cut -d= -f2)

        # Skip if missing fields
        [ -z "$src" ] || [ -z "$dst" ] && continue

        # Only track LAN source IPs (192.168.x.x, 10.x.x.x, 172.16-31.x.x)
        case "$src" in
            192.168.*|10.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) ;;
            *) continue ;;
        esac

        # Skip LAN-to-LAN for now (handled by lateral movement detection)
        case "$dst" in
            192.168.*|10.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) continue ;;
        esac

        # Look up MAC for this source IP from ARP table
        mac=$(grep "$src" /proc/net/arp 2>/dev/null | awk '{print toupper($4)}' | head -1)
        [ -z "$mac" ] || [ "$mac" = "00:00:00:00:00:00" ] && continue

        # Update profile
        profile_update_seen "$mac" "$src"
        mode=$(profile_get_mode "$mac")

        case "$mode" in
            learning)
                # In learning mode, add destination to allowlist
                profile_add_destination "$mac" "$dst"
                ;;
            enforcing)
                # In enforcing mode, check if destination is allowed
                if ! profile_is_allowed "$mac" "$dst"; then
                    alert_new_destination "$mac" "$src" "$dst" "$dport"
                fi
                ;;
            blocked)
                # Should not be seeing traffic from blocked devices
                log_warn "Traffic from blocked device ${mac} (${src}) -> ${dst}:${dport}"
                ;;
        esac
    done
}
