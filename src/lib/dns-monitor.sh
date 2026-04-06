#!/bin/sh
# IoT Sentinel - DNS Query Monitor
# Parses dnsmasq query logs to build per-device domain allowlists

readonly DNS_LOG="/tmp/syslog.log"
readonly DNS_LAST_POS_FILE="${ADDON_DIR}/dns-last-pos.dat"

# Parse recent DNS queries from syslog
dns_parse_recent() {
    [ -f "$DNS_LOG" ] || return 0

    # Get current file size
    current_size=$(wc -c < "$DNS_LOG" 2>/dev/null)

    # Get last processed position
    last_pos=0
    if [ -f "$DNS_LAST_POS_FILE" ]; then
        last_pos=$(cat "$DNS_LAST_POS_FILE")
    fi

    # If log rotated (smaller than last pos), start from beginning
    if [ "$current_size" -lt "$last_pos" ]; then
        last_pos=0
    fi

    # Extract dnsmasq query lines with client IP
    # Format: "dnsmasq[pid]: query[A] example.com from 192.168.1.x"
    tail -c "+${last_pos}" "$DNS_LOG" 2>/dev/null | grep "dnsmasq.*query\[" | while IFS= read -r line; do
        domain=$(echo "$line" | grep -o 'query\[[^]]*\] [^ ]*' | awk '{print $2}')
        client_ip=$(echo "$line" | grep -o 'from [0-9.]*' | awk '{print $2}')

        [ -z "$domain" ] || [ -z "$client_ip" ] && continue

        # Skip local/internal queries
        case "$domain" in
            *.local|*.lan|*.internal|*.localhost) continue ;;
        esac

        # Look up MAC for client IP
        mac=$(grep "$client_ip" /proc/net/arp 2>/dev/null | awk '{print toupper($4)}' | head -1)
        [ -z "$mac" ] || [ "$mac" = "00:00:00:00:00:00" ] && continue

        mode=$(profile_get_mode "$mac")

        case "$mode" in
            learning)
                profile_add_domain "$mac" "$domain"
                ;;
            enforcing)
                if ! profile_is_allowed "$mac" "$domain"; then
                    alert_new_domain "$mac" "$client_ip" "$domain"
                fi
                ;;
        esac
    done

    # Save current position
    echo "$current_size" > "$DNS_LAST_POS_FILE"
}
