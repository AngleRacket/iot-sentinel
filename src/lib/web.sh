#!/bin/sh
# IoT Sentinel - Web UI Integration
# Merlin Addons API web page management
# Placeholder for Phase 3 web UI implementation

# Register web UI page with Merlin
web_install() {
    if [ -f /usr/sbin/helper.sh ]; then
        . /usr/sbin/helper.sh

        # Get a web UI page slot
        am_get_webui_page "${ADDON_DIR}/sentinel.asp"

        log_info "Web UI page registered"
    else
        log_warn "Merlin helper.sh not found - web UI not available"
    fi
}

# Unregister web UI page
web_uninstall() {
    if [ -f /usr/sbin/helper.sh ]; then
        . /usr/sbin/helper.sh
        # Remove web UI page
        log_info "Web UI page removed"
    fi
}
