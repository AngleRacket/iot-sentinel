# IoT Sentinel

A Merlin router addon for IoT device traffic monitoring, anomaly detection, and allowlist-based firewall management.

## What It Does

IoT Sentinel learns the normal network behavior of your IoT devices, then enforces allowlist-only policies and alerts on anomalies. It detects:

- **ARP spoofing** -- devices claiming IPs that belong to other devices
- **New destinations** -- connections to IPs/domains never seen in the device's baseline
- **LAN lateral movement** -- IoT devices scanning or connecting to other LAN devices
- **Traffic volume anomalies** -- sudden spikes suggesting DDoS participation or data exfiltration
- **DNS anomalies** -- queries to unknown domains or direct IP connections bypassing DNS

## How It Works

1. **Learning phase** (7-14 days) -- passively profiles each device's normal traffic patterns using conntrack and dnsmasq query logging
2. **Enforcement phase** -- applies per-device iptables chains that only allow learned destinations
3. **Alerting** -- notifies on any deviation from learned profiles

## Requirements

- ASUS router running [Asuswrt-Merlin](https://www.asuswrt-merlin.net/) firmware (384.15+)
- JFFS partition enabled
- SSH access to router

## Installation

```bash
# SSH into your router
ssh admin@192.168.1.1

# Download and install
curl -fsSL https://raw.githubusercontent.com/AngleRacket/iot-sentinel/main/install.sh | sh
```

Or manually:

```bash
mkdir -p /jffs/addons/iot-sentinel
# Copy src/ contents to /jffs/addons/iot-sentinel/
/jffs/addons/iot-sentinel/iot-sentinel.sh install
```

## Usage

```bash
# Show status and monitored devices
iot-sentinel status

# List all device profiles
iot-sentinel devices

# Show profile for a specific device
iot-sentinel profile <MAC>

# Switch device from learning to enforcing
iot-sentinel enforce <MAC>

# Temporarily allow a new destination for a device
iot-sentinel allow <MAC> <IP|domain>

# Block a device completely
iot-sentinel block <MAC>

# Unblock a device
iot-sentinel unblock <MAC>

# Show recent alerts
iot-sentinel alerts
```

## Architecture

```
/jffs/addons/iot-sentinel/
  iot-sentinel.sh        # Main script (install/uninstall/daemon/CLI)
  sentinel.conf          # Configuration
  lib/
    conntrack-poll.sh    # Conntrack polling and profile building
    dns-monitor.sh       # dnsmasq query log parser
    arp-watch.sh         # ARP table anomaly detection
    firewall.sh          # Per-device iptables chain management
    alert.sh             # Notification dispatch
    profile.sh           # Device profile management
    web.sh               # Web UI integration (Merlin Addons API)
  profiles/              # Per-MAC learned allowlists
  logs/                  # Alert and connection logs
  sentinel.asp           # Web UI page
```

## How Detection Works

| Threat | Detection Method | Response |
|--------|-----------------|----------|
| ARP spoofing | Periodic ARP table scan, MAC-IP binding validation | Alert + optional auto-block |
| New destinations | conntrack polling, compare against learned profile | Alert in learning mode, block in enforce mode |
| LAN lateral movement | iptables LOG on IoT-to-LAN traffic | Immediate alert |
| Traffic volume spike | Per-device byte counter comparison | Alert when >5x baseline |
| DNS anomaly | dnsmasq query log parsing | Alert on unknown domains |

## Configuration

Edit `/jffs/addons/iot-sentinel/sentinel.conf`:

```ini
# Learning period before enforcement (days)
LEARNING_DAYS=14

# Conntrack poll interval (seconds)
POLL_INTERVAL=60

# Enable ARP spoof detection
ARP_WATCH=1

# Alert methods (syslog, email, pushover)
ALERT_METHOD=syslog

# Auto-block on ARP spoof detection
AUTO_BLOCK_ARP_SPOOF=0

# USB drive for extended logging (optional)
LOG_DRIVE=/tmp/mnt/sda1/iot-sentinel
```

## License

MIT License - see [LICENSE](LICENSE) for details.

## Contributing

Contributions welcome! Please open an issue or pull request.

This project is mirrored from [Azure DevOps](https://dev.azure.com/AngleRacket/Utilities/_git/iot-sentinel) to [GitHub](https://github.com/AngleRacket/iot-sentinel).
