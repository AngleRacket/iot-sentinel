#!/bin/sh
# IoT Sentinel - Device Profile Management
# Manages per-device learned allowlists stored as JSON files

# Get profile path for a MAC address
profile_path() {
    mac=$(echo "$1" | tr '[:lower:]' '[:upper:]' | tr ':' '-')
    echo "${PROFILE_DIR}/${mac}.json"
}

# Create a new device profile
profile_create() {
    mac="$1"
    ip="$2"
    file=$(profile_path "$mac")

    if [ -f "$file" ]; then
        return 0
    fi

    cat > "$file" << EOF
{
  "mac": "${mac}",
  "last_ip": "${ip}",
  "mode": "learning",
  "first_seen": "$(date -u '+%Y-%m-%dT%H:%M:%SZ')",
  "last_seen": "$(date -u '+%Y-%m-%dT%H:%M:%SZ')",
  "dest_count": 0,
  "allowed_destinations": [],
  "allowed_domains": [],
  "blocked": false,
  "notes": ""
}
EOF
    log_info "New device discovered: ${mac} (${ip})"
}

# Update last seen time and IP
profile_update_seen() {
    mac="$1"
    ip="$2"
    file=$(profile_path "$mac")

    [ -f "$file" ] || profile_create "$mac" "$ip"

    # Update last_seen and last_ip using sed (no jq on Merlin)
    sed -i "s/\"last_seen\":\"[^\"]*\"/\"last_seen\":\"$(date -u '+%Y-%m-%dT%H:%M:%SZ')\"/" "$file"
    sed -i "s/\"last_ip\":\"[^\"]*\"/\"last_ip\":\"${ip}\"/" "$file"
}

# Add a destination IP to the allowed list
profile_add_destination() {
    mac="$1"
    dest_ip="$2"
    file=$(profile_path "$mac")

    [ -f "$file" ] || return 1

    # Check if already in the list
    if grep -q "\"${dest_ip}\"" "$file"; then
        return 0
    fi

    # Add to allowed_destinations array
    sed -i "s/\"allowed_destinations\":\[/\"allowed_destinations\":[\"${dest_ip}\",/" "$file"
    # Clean up empty leading comma
    sed -i 's/\[",/\["/' "$file"

    # Update dest_count
    count=$(grep -o '"[0-9.]*"' "$file" | grep -c '\.')
    sed -i "s/\"dest_count\":[0-9]*/\"dest_count\":${count}/" "$file"
}

# Add a domain to the allowed list
profile_add_domain() {
    mac="$1"
    domain="$2"
    file=$(profile_path "$mac")

    [ -f "$file" ] || return 1

    if grep -q "\"${domain}\"" "$file"; then
        return 0
    fi

    sed -i "s/\"allowed_domains\":\[/\"allowed_domains\":[\"${domain}\",/" "$file"
    sed -i 's/\[",/\["/' "$file"
}

# Manually allow a destination (IP or domain)
profile_add_allowed() {
    mac="$1"
    dest="$2"

    # Simple check: if it looks like an IP, add as destination, otherwise domain
    case "$dest" in
        [0-9]*.[0-9]*.[0-9]*.[0-9]*)
            profile_add_destination "$mac" "$dest"
            ;;
        *)
            profile_add_domain "$mac" "$dest"
            ;;
    esac
}

# Set device mode
profile_set_mode() {
    mac="$1"
    mode="$2"
    file=$(profile_path "$mac")

    [ -f "$file" ] || return 1

    sed -i "s/\"mode\":\"[^\"]*\"/\"mode\":\"${mode}\"/" "$file"
    log_info "Device ${mac} mode set to ${mode}"
}

# Get device mode
profile_get_mode() {
    mac="$1"
    file=$(profile_path "$mac")

    [ -f "$file" ] || echo "unknown"

    grep -o '"mode":"[^"]*"' "$file" | head -1 | cut -d'"' -f4
}

# Check if a destination is allowed for a device
profile_is_allowed() {
    mac="$1"
    dest="$2"
    file=$(profile_path "$mac")

    [ -f "$file" ] || return 1

    grep -q "\"${dest}\"" "$file"
}

# List all profiled MACs
profile_list_macs() {
    if [ -d "$PROFILE_DIR" ]; then
        for f in "$PROFILE_DIR"/*.json; do
            [ -f "$f" ] || continue
            basename "$f" .json
        done
    fi
}
