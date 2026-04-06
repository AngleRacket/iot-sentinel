#!/bin/sh
# IoT Sentinel - Alert Dispatch
# Sends notifications via syslog, email, or pushover

readonly ALERT_LOG="${LOG_DIR}/alerts.log"

# Write alert to log file
_log_alert() {
    severity="$1"
    message="$2"
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "${timestamp} [${severity}] ${message}" >> "$ALERT_LOG"

    # Rotate if too large
    if [ -f "$ALERT_LOG" ]; then
        size=$(wc -c < "$ALERT_LOG")
        max=$((${MAX_LOG_SIZE:-1024} * 1024))
        if [ "$size" -gt "$max" ]; then
            mv "$ALERT_LOG" "${ALERT_LOG}.old"
        fi
    fi
}

# Send alert via configured methods
_send_alert() {
    severity="$1"
    title="$2"
    message="$3"

    _log_alert "$severity" "${title}: ${message}"
    log_alert "${title}: ${message}"

    # Split ALERT_METHOD by comma and send via each
    echo "$ALERT_METHOD" | tr ',' '\n' | while read -r method; do
        case "$method" in
            syslog)
                # Already logged via log_alert above
                ;;
            pushover)
                _alert_pushover "$severity" "$title" "$message"
                ;;
            email)
                _alert_email "$severity" "$title" "$message"
                ;;
        esac
    done
}

# Pushover notification
_alert_pushover() {
    [ -z "$PUSHOVER_USER_KEY" ] || [ -z "$PUSHOVER_APP_TOKEN" ] && return 0

    priority=0
    case "$1" in
        CRITICAL) priority=1 ;;
        HIGH) priority=0 ;;
        *) priority=-1 ;;
    esac

    curl -s -X POST https://api.pushover.net/1/messages.json \
        -d "token=${PUSHOVER_APP_TOKEN}" \
        -d "user=${PUSHOVER_USER_KEY}" \
        -d "title=$2" \
        -d "message=$3" \
        -d "priority=${priority}" \
        > /dev/null 2>&1 &
}

# Email notification (requires sendmail or msmtp)
_alert_email() {
    [ -z "$EMAIL_TO" ] && return 0

    {
        echo "Subject: [IoT Sentinel] $2"
        echo "From: ${EMAIL_FROM:-iot-sentinel@router.local}"
        echo "To: ${EMAIL_TO}"
        echo ""
        echo "$3"
    } | sendmail "$EMAIL_TO" 2>/dev/null || \
    {
        echo "Subject: [IoT Sentinel] $2"
        echo "From: ${EMAIL_FROM:-iot-sentinel@router.local}"
        echo "To: ${EMAIL_TO}"
        echo ""
        echo "$3"
    } | msmtp "$EMAIL_TO" 2>/dev/null
}

# Alert: ARP spoof detected
alert_arp_spoof() {
    ip="$1"
    known_mac="$2"
    new_mac="$3"

    _send_alert "CRITICAL" "ARP Spoof Detected" \
        "IP ${ip} changed from MAC ${known_mac} to ${new_mac}. Possible ARP spoofing attack."
}

# Alert: New destination from enforced device
alert_new_destination() {
    mac="$1"
    src_ip="$2"
    dst_ip="$3"
    dst_port="$4"

    _send_alert "HIGH" "New Destination" \
        "Device ${mac} (${src_ip}) attempted connection to ${dst_ip}:${dst_port} (not in allowlist)"
}

# Alert: New domain from enforced device
alert_new_domain() {
    mac="$1"
    src_ip="$2"
    domain="$3"

    _send_alert "HIGH" "New Domain" \
        "Device ${mac} (${src_ip}) queried unknown domain: ${domain}"
}

# Alert: LAN lateral movement
alert_lateral_movement() {
    src_mac="$1"
    src_ip="$2"
    dst_ip="$3"
    dst_port="$4"

    _send_alert "CRITICAL" "Lateral Movement" \
        "Device ${src_mac} (${src_ip}) attempted LAN connection to ${dst_ip}:${dst_port}"
}

# Alert: Traffic volume anomaly
alert_volume_anomaly() {
    mac="$1"
    src_ip="$2"
    current="$3"
    baseline="$4"

    _send_alert "HIGH" "Traffic Volume Anomaly" \
        "Device ${mac} (${src_ip}) traffic ${current} bytes (baseline: ${baseline} bytes, ${VOLUME_ALERT_THRESHOLD}x threshold)"
}
