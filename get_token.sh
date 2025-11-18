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
    "get_token.sh" \
    "Authenticate with PIA and generate an authentication token" \
    "sudo PIA_USER=p0123456 PIA_PASS=password ./get_token.sh" \
    "    None"
  exit 0
fi

# Cleanup function for this script
cleanup() {
  local exit_code=$?
  debug "Cleanup function called with exit code: $exit_code"
  # No temporary files to clean up in this script
  exit "$exit_code"
}

# Set up trap to call cleanup on exit
trap cleanup EXIT INT TERM

# Verify running as root
require_root

# Check required tools
check_tool curl
check_tool jq

# This function creates a timestamp, to use for setting $TOKEN_EXPIRATION
timeout_timestamp() {
  date +"%c" --date='1 day' 2>/dev/null || date -v+1d +"%c" 2>/dev/null || error_exit "Failed to calculate expiration timestamp"
}

# Create working directory with secure permissions
secure_mkdir /opt/piavpn-manual

# Validate environment variables
if [[ -z ${PIA_USER:-} || -z ${PIA_PASS:-} ]]; then
  error_exit "Missing required environment variables PIA_USER and PIA_PASS.
Example: sudo PIA_USER=p0123456 PIA_PASS=xxx ./get_token.sh"
fi

# Validate PIA username format
if ! validate_pia_username "$PIA_USER"; then
  error_exit "Invalid PIA_USER format. Must be 8 characters starting with 'p' followed by 7 digits (e.g., p0123456)"
fi

# Validate PIA password format
if ! validate_pia_password "$PIA_PASS"; then
  error_exit "Invalid PIA_PASS format. Must be at least 8 characters long"
fi

info "Checking login credentials..."
debug "PIA_USER: $PIA_USER"

# Make API request to get token
generateTokenResponse=$(curl -s --location --request POST \
  --max-time 30 \
  --retry 3 \
  --retry-delay 2 \
  'https://www.privateinternetaccess.com/api/client/v2/token' \
  --form "username=${PIA_USER}" \
  --form "password=${PIA_PASS}") || error_exit "Failed to connect to PIA API"

debug "API Response received"

# Parse and validate token from response
token=$(echo "$generateTokenResponse" | jq -r '.token' 2>/dev/null)

if [[ -z "$token" || "$token" == "null" ]]; then
  log_message "ERROR" "Authentication failed for user: $PIA_USER"
  error_exit "Could not authenticate with the login credentials provided!"
fi

success "Authentication successful!"

# Calculate token expiration
tokenExpiration=$(timeout_timestamp)
tokenLocation=/opt/piavpn-manual/token

info "PIA_TOKEN=${token}"

# Save token with secure permissions
{
  echo "$token"
  echo "$tokenExpiration"
} | secure_create_file "$tokenLocation" "$(cat -)"

# Alternative approach for secure file creation
old_umask=$(umask)
umask 077
echo "$token" > "$tokenLocation" || error_exit "Failed to save token"
echo "$tokenExpiration" >> "$tokenLocation"
umask "$old_umask"

success "Token saved to $tokenLocation"
info "This token will expire in 24 hours, on $tokenExpiration."

log_message "INFO" "Token generated successfully for user: $PIA_USER"
