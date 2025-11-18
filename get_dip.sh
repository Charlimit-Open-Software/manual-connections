#!/usr/bin/env bash
# Copyright (C) 2020 Private Internet Access, Inc.
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Source common functions library
# shellcheck source=common_functions.sh
source "${SCRIPT_DIR}/common_functions.sh"

# Initialize common functions
init_common "$@"

# Show help if requested
if check_help_flag "$@"; then
  show_help \
    "get_dip.sh" \
    "Validate and retrieve Dedicated IP information" \
    "sudo PIA_TOKEN=xxx DIP_TOKEN=DIP... ./get_dip.sh" \
    "    None"
  exit 0
fi

# Cleanup function
cleanup() {
  local exit_code=$?
  debug "Cleanup function called with exit code: $exit_code"
  exit "$exit_code"
}

trap cleanup EXIT INT TERM

# Verify running as root
require_root

# Check required tools
check_tool curl
check_tool jq

# Create working directory with secure permissions
secure_mkdir /opt/piavpn-manual

# Validate required environment variables
if [[ -z ${PIA_TOKEN:-} ]]; then
  error_exit "Missing required environment variable PIA_TOKEN.
Example: sudo PIA_TOKEN=xxx DIP_TOKEN=DIP... ./get_dip.sh"
fi

if [[ -z ${DIP_TOKEN:-} ]]; then
  error_exit "Missing required environment variable DIP_TOKEN.
Example: sudo PIA_TOKEN=xxx DIP_TOKEN=DIP... ./get_dip.sh"
fi

# Validate DIP token format
if ! validate_dip_token "$DIP_TOKEN"; then
  error_exit "Invalid DIP_TOKEN format. Must be 32 characters starting with 'DIP'"
fi

dipSavedLocation=/opt/piavpn-manual/dipAddress

info "Checking DIP token..."
debug "DIP_TOKEN: ${DIP_TOKEN:0:10}..."

# Make API request to validate DIP token
generateDIPResponse=$(curl -s --location --request POST \
  --max-time 30 \
  --retry 3 \
  --retry-delay 2 \
  'https://www.privateinternetaccess.com/api/client/v2/dedicated_ip' \
  --header 'Content-Type: application/json' \
  --header "Authorization: Token ${PIA_TOKEN}" \
  --data-raw "{\"tokens\":[\"${DIP_TOKEN}\"]}" ) || error_exit "Failed to connect to PIA API"

debug "API Response received"

# Parse and validate DIP status
dipStatus=$(echo "$generateDIPResponse" | jq -r '.[0].status' 2>/dev/null)

if [[ "$dipStatus" != "active" ]]; then
  log_message "ERROR" "DIP token validation failed: status=$dipStatus"
  error_exit "Could not validate the dedicated IP token provided! Status: ${dipStatus:-unknown}"
fi

success "DIP token validated successfully!"

# Extract DIP information
dipAddress=$(echo "$generateDIPResponse" | jq -r '.[0].ip' 2>/dev/null)
dipHostname=$(echo "$generateDIPResponse" | jq -r '.[0].cn' 2>/dev/null)
keyHostname="dedicated_ip_${DIP_TOKEN}"
dipExpireTimestamp=$(echo "$generateDIPResponse" | jq -r '.[0].dip_expire' 2>/dev/null)
dipID=$(echo "$generateDIPResponse" | jq -r '.[0].id' 2>/dev/null)

# Validate extracted data
if [[ -z "$dipAddress" || "$dipAddress" == "null" ]]; then
  error_exit "Failed to extract IP address from DIP response"
fi

if ! validate_ip "$dipAddress"; then
  error_exit "Invalid IP address received: $dipAddress"
fi

if [[ -z "$dipHostname" || "$dipHostname" == "null" ]]; then
  error_exit "Failed to extract hostname from DIP response"
fi

# Convert expiration timestamp to human-readable date
if [[ -n "$dipExpireTimestamp" && "$dipExpireTimestamp" != "null" ]]; then
  # Try GNU date first, then BSD date
  dipExpiration=$(date -d "@${dipExpireTimestamp}" 2>/dev/null || date -r "${dipExpireTimestamp}" 2>/dev/null || echo "Unknown")
else
  dipExpiration="Unknown"
fi

# Display DIP information
success "Dedicated IP Details:"
info "  Hostname: ${green}${dipHostname}${nc}"
info "  IP Address: ${green}${dipAddress}${nc}"
info "  Expires: ${dipExpiration}"

# Check port forwarding capability
pfCapable="true"
if [[ $dipID == us_* ]]; then
  pfCapable="false"
  warn "This location does not have port forwarding capability."
fi

debug "Port Forwarding Capable: $pfCapable"

# Save DIP information with secure permissions
old_umask=$(umask)
umask 077

{
  echo "$dipAddress"
  echo "$dipHostname"
  echo "$keyHostname"
  echo "$dipExpiration"
  echo "$pfCapable"
} > "$dipSavedLocation" || error_exit "Failed to save DIP information"

umask "$old_umask"

success "DIP information saved to $dipSavedLocation"
log_message "INFO" "DIP validated: $dipAddress ($dipHostname)"
