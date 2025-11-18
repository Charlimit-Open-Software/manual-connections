#!/usr/bin/env bash
# Common functions library for PIA VPN manual connections
# Source this file in other scripts: source "${SCRIPT_DIR}/common_functions.sh"

# Exit immediately on error, undefined variables, and pipe failures
set -euo pipefail

# Version information
readonly PIA_MANUAL_VERSION="1.1.0"

# Global variables for colors (will be set by setup_colors)
red=""
green=""
yellow=""
nc=""

# Setup color codes for terminal output
# Usage: setup_colors
setup_colors() {
  if [[ -t 1 ]]; then
    local ncolors
    ncolors=$(tput colors 2>/dev/null || echo 0)
    if [[ -n $ncolors && $ncolors -ge 8 ]]; then
      red=$(tput setaf 1)
      green=$(tput setaf 2)
      yellow=$(tput setaf 3)
      nc=$(tput sgr0)
    fi
  fi
}

# Check if a required tool is installed
# Usage: check_tool <command> [package_name]
# Arguments:
#   $1 - Command to check
#   $2 - Package name (optional, defaults to command name)
check_tool() {
  local cmd=$1
  local pkg=${2:-$1}

  if ! command -v "$cmd" >/dev/null 2>&1; then
    error_exit "'$cmd' could not be found. Please install '$pkg'"
  fi
}

# Print error message and exit
# Usage: error_exit "error message" [exit_code]
# Arguments:
#   $1 - Error message
#   $2 - Exit code (optional, defaults to 1)
error_exit() {
  local message=$1
  local exit_code=${2:-1}

  echo -e "${red}ERROR: ${message}${nc}" >&2
  exit "$exit_code"
}

# Print warning message
# Usage: warn "warning message"
warn() {
  echo -e "${yellow}WARNING: ${1}${nc}" >&2
}

# Print success message
# Usage: success "success message"
success() {
  echo -e "${green}${1}${nc}"
}

# Print info message
# Usage: info "info message"
info() {
  echo -e "${1}"
}

# Verify script is running as root
# Usage: require_root
require_root() {
  if (( EUID != 0 )); then
    error_exit "This script must be run as root. Try: sudo $0"
  fi
}

# Create directory with secure permissions
# Usage: secure_mkdir <directory>
secure_mkdir() {
  local dir=$1

  if [[ ! -d "$dir" ]]; then
    mkdir -p "$dir" || error_exit "Failed to create directory: $dir"
    chmod 700 "$dir" || error_exit "Failed to set permissions on: $dir"
  fi
}

# Create file with secure permissions
# Usage: secure_create_file <filepath> <content>
secure_create_file() {
  local filepath=$1
  local content=$2
  local old_umask

  old_umask=$(umask)
  umask 077  # rw------- permissions for new files
  echo "$content" > "$filepath" || error_exit "Failed to create file: $filepath"
  umask "$old_umask"
}

# Validate IP address format
# Usage: validate_ip <ip_address>
# Returns: 0 if valid, 1 if invalid
validate_ip() {
  local ip=$1
  local regex='^([0-9]{1,3}\.){3}[0-9]{1,3}$'

  if [[ $ip =~ $regex ]]; then
    local IFS='.'
    local -a octets=($ip)
    for octet in "${octets[@]}"; do
      if (( octet > 255 )); then
        return 1
      fi
    done
    return 0
  fi
  return 1
}

# Validate hostname format
# Usage: validate_hostname <hostname>
# Returns: 0 if valid, 1 if invalid
validate_hostname() {
  local hostname=$1
  local regex='^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$'

  [[ $hostname =~ $regex ]]
}

# Check if a file exists and is readable
# Usage: check_file_readable <filepath>
check_file_readable() {
  local filepath=$1

  if [[ ! -f "$filepath" ]]; then
    error_exit "File not found: $filepath"
  fi

  if [[ ! -r "$filepath" ]]; then
    error_exit "File not readable: $filepath"
  fi
}

# Cleanup function to remove temporary files
# Usage: cleanup_temp_files <file1> [file2] [file3] ...
cleanup_temp_files() {
  for file in "$@"; do
    if [[ -f "$file" ]]; then
      rm -f "$file" 2>/dev/null || true
    fi
  done
}

# Validate PIA username format
# Usage: validate_pia_username <username>
# Returns: 0 if valid, 1 if invalid
validate_pia_username() {
  local username=$1
  local prefix=${username:0:1}
  local suffix=${username:1}
  local int_regex='^[0-9]+$'

  if [[ ${#username} -ne 8 ]]; then
    return 1
  fi

  if [[ ! $prefix =~ ^[Pp]$ ]]; then
    return 1
  fi

  if [[ ! $suffix =~ $int_regex ]]; then
    return 1
  fi

  return 0
}

# Validate PIA password format
# Usage: validate_pia_password <password>
# Returns: 0 if valid, 1 if invalid
validate_pia_password() {
  local password=$1

  if [[ ${#password} -lt 8 ]]; then
    return 1
  fi

  return 0
}

# Validate DIP token format
# Usage: validate_dip_token <token>
# Returns: 0 if valid, 1 if invalid
validate_dip_token() {
  local token=$1
  local prefix=${token:0:3}

  if [[ ${#token} -ne 32 ]]; then
    return 1
  fi

  if [[ "$prefix" != "DIP" ]]; then
    return 1
  fi

  return 0
}

# Check if IPv6 is enabled
# Usage: is_ipv6_enabled
# Returns: 0 if enabled, 1 if disabled
is_ipv6_enabled() {
  if [[ ! -f /proc/net/if_inet6 ]]; then
    return 1
  fi

  local ipv6_disabled_all
  local ipv6_disabled_default

  ipv6_disabled_all=$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null || echo "1")
  ipv6_disabled_default=$(sysctl -n net.ipv6.conf.default.disable_ipv6 2>/dev/null || echo "1")

  if [[ $ipv6_disabled_all -eq 1 && $ipv6_disabled_default -eq 1 ]]; then
    return 1
  fi

  return 0
}

# Display help message
# Usage: show_help <script_name> <description> <usage> <options>
show_help() {
  local script_name=$1
  local description=$2
  local usage=$3
  local options=$4

  cat << EOF
PIA Manual Connections v${PIA_MANUAL_VERSION}

NAME
    ${script_name} - ${description}

USAGE
    ${usage}

OPTIONS
${options}
    --help              Display this help message and exit
    --version           Display version information and exit

ENVIRONMENT VARIABLES
    See README.md for a full list of supported environment variables.

EXAMPLES
    See README.md for usage examples.

AUTHOR
    Private Internet Access, Inc.

LICENSE
    MIT License - See LICENSE file for details.

EOF
}

# Check for help or version flags
# Usage: check_help_flag "$@"
check_help_flag() {
  for arg in "$@"; do
    case "$arg" in
      --help|-h)
        return 0
        ;;
      --version|-v)
        echo "PIA Manual Connections v${PIA_MANUAL_VERSION}"
        exit 0
        ;;
    esac
  done
  return 1
}

# Log message to file
# Usage: log_message <level> <message>
# Levels: INFO, WARN, ERROR, DEBUG
log_message() {
  local level=$1
  local message=$2
  local log_file="${PIA_LOG_FILE:-/opt/piavpn-manual/pia.log}"

  if [[ "${PIA_DEBUG:-false}" == "true" ]] || [[ "$level" != "DEBUG" ]]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [$level] $message" >> "$log_file" 2>/dev/null || true
  fi
}

# Debug print (only if PIA_DEBUG is set)
# Usage: debug "debug message"
debug() {
  if [[ "${PIA_DEBUG:-false}" == "true" ]]; then
    echo -e "${yellow}DEBUG: ${1}${nc}" >&2
    log_message "DEBUG" "$1"
  fi
}

# Initialize common functions library
# This function should be called at the start of scripts
init_common() {
  setup_colors

  # Create log directory if it doesn't exist
  if [[ ! -d "/opt/piavpn-manual" ]]; then
    mkdir -p "/opt/piavpn-manual" 2>/dev/null || true
  fi

  log_message "INFO" "Script started: $0 $*"
}
