#!/bin/bash

set -euo pipefail

# Server Bootstrap Script
# Configures fresh Linux server installations with security and convenience features
# Supported: Debian 11/12, Ubuntu 22.04/24.04

# Script version
VERSION="1.0.0"

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Default values
TIMEZONE=""
SWAP_SIZE=""
HOSTNAME=""
INSTALL_DOCKER=false
NEW_USER=""
SSH_KEY_URL=""
SSH_KEY_TYPE="github" # github or gitlab
HARDEN_SSH=false
INSTALL_FAIL2BAN=false
LOCK_ROOT=false
SKIP_UPGRADE=false

# Logging functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

# Show usage information
usage() {
    cat <<EOF
Server Bootstrap Script v${VERSION}

Usage: $0 [OPTIONS]

OPTIONS:
    -h, --help                Show this help message
    -t, --timezone ZONE       Set timezone (e.g., America/New_York)
    -s, --swap SIZE           Create swapfile of SIZE (e.g., 1G, 2G)
    -n, --hostname NAME       Set server hostname
    -d, --docker              Install Docker and configure log rotation
    -u, --user USERNAME       Create sudo user with passwordless sudo
    -k, --ssh-key SOURCE      SSH key source: github:USERNAME, gitlab:USERNAME, or direct URL
    --harden-ssh              Harden SSH configuration
    --fail2ban                Install and configure fail2ban
    --lock-root               Lock root account (requires sudo user)
    --skip-upgrade            Skip system upgrade

EXAMPLES:
    # Basic setup with timezone and swap
    $0 -t America/New_York -s 2G

    # Full setup with new user from GitHub
    $0 -t UTC -s 1G -n myserver -d -u john -k github:john --harden-ssh --fail2ban --lock-root

    # Setup with GitLab SSH keys
    $0 -u alice -k gitlab:alice --harden-ssh

EOF
}

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h | --help)
                usage
                exit 0
                ;;
            -t | --timezone)
                TIMEZONE="$2"
                shift 2
                ;;
            -s | --swap)
                SWAP_SIZE="$2"
                shift 2
                ;;
            -n | --hostname)
                HOSTNAME="$2"
                shift 2
                ;;
            -d | --docker)
                INSTALL_DOCKER=true
                shift
                ;;
            -u | --user)
                NEW_USER="$2"
                shift 2
                ;;
            -k | --ssh-key)
                if [[ "$2" =~ ^github:(.+)$ ]]; then
                    SSH_KEY_URL="https://github.com/${BASH_REMATCH[1]}.keys"
                    SSH_KEY_TYPE="github"
                elif [[ "$2" =~ ^gitlab:(.+)$ ]]; then
                    SSH_KEY_URL="https://gitlab.com/${BASH_REMATCH[1]}.keys"
                    SSH_KEY_TYPE="gitlab"
                else
                    SSH_KEY_URL="$2"
                    SSH_KEY_TYPE="url"
                fi
                shift 2
                ;;
            --harden-ssh)
                HARDEN_SSH=true
                shift
                ;;
            --fail2ban)
                INSTALL_FAIL2BAN=true
                shift
                ;;
            --lock-root)
                LOCK_ROOT=true
                shift
                ;;
            --skip-upgrade)
                SKIP_UPGRADE=true
                shift
                ;;
            *)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
    done
}

# Check if running as root
check_root() {
    if [[ ${EUID} -ne 0 ]]; then
        log_error "This script must be run as root"
        exit 1
    fi
}

# Detect OS and version
detect_os() {
    # shellcheck disable=SC2154
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        OS=${ID}
        VER=${VERSION_ID}
    else
        log_error "Cannot detect OS version"
        exit 1
    fi

    case ${OS} in
        debian)
            if [[ "${VER}" != "11" && "${VER}" != "12" ]]; then
                log_error "Unsupported Debian version: ${VER}"
                exit 1
            fi
            ;;
        ubuntu)
            if [[ "${VER}" != "22.04" && "${VER}" != "24.04" ]]; then
                log_error "Unsupported Ubuntu version: ${VER}"
                exit 1
            fi
            ;;
        *)
            log_error "Unsupported OS: ${OS}"
            exit 1
            ;;
    esac

    log_info "Detected OS: ${OS} ${VER}"
}

# Backup file before modification
backup_file() {
    local file="$1"
    if [[ -f "${file}" ]]; then
        local backup="${file}.bak.$(date +%Y%m%d_%H%M%S)"
        cp "${file}" "${backup}"
        log_info "Backed up ${file} to ${backup}"
    fi
}

# Update system and install essential packages
install_essentials() {
    log_info "Updating package lists..."
    apt-get update

    if [[ "${SKIP_UPGRADE}" != "true" ]]; then
        log_info "Upgrading system packages..."
        DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
    else
        log_info "Skipping system upgrade as requested"
    fi

    log_info "Installing essential packages..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        curl \
        wget \
        gnupg \
        lsb-release \
        ca-certificates \
        apt-transport-https \
        software-properties-common \
        bash-completion \
        btop \
        htop \
        sudo \
        net-tools \
        dnsutils \
        nano \
        vim \
        git

    log_success "Essential packages installed"
}

# Configure timezone
configure_timezone() {
    if [[ -n "${TIMEZONE}" ]]; then
        log_info "Setting timezone to ${TIMEZONE}..."

        if [[ ! -f "/usr/share/zoneinfo/${TIMEZONE}" ]]; then
            log_error "Invalid timezone: ${TIMEZONE}"
            return 1
        fi

        timedatectl set-timezone "${TIMEZONE}"
        log_success "Timezone set to ${TIMEZONE}"
    fi
}

# Configure swapfile
configure_swap() {
    if [[ -n "${SWAP_SIZE}" ]]; then
        log_info "Checking existing swap configuration..."

        # Check if swap is already enabled
        if swapon --show | grep -q .; then
            log_warning "Swap is already enabled:"
            swapon --show
            return 0
        fi

        # Check for dphys-swapfile on Raspberry Pi or similar
        if [[ -f /etc/dphys-swapfile ]]; then
            log_info "Detected dphys-swapfile, configuring..."
            backup_file /etc/dphys-swapfile

            # Extract numeric value from size
            # Remove all non-digit characters
            SWAP_MB=${SWAP_SIZE//[!0-9]/}
            if [[ "${SWAP_SIZE}" =~ G$ ]]; then
                SWAP_MB=$((SWAP_MB * 1024))
            fi

            sed -i "s/^CONF_SWAPSIZE=.*/CONF_SWAPSIZE=${SWAP_MB}/" /etc/dphys-swapfile
            systemctl restart dphys-swapfile
            log_success "Configured dphys-swapfile with size ${SWAP_SIZE}"
        else
            # Create regular swapfile
            log_info "Creating swapfile of size ${SWAP_SIZE}..."

            fallocate -l "${SWAP_SIZE}" /swapfile || dd if=/dev/zero of=/swapfile bs=1M count="${SWAP_SIZE//[!0-9]/}000"
            chmod 600 /swapfile
            mkswap /swapfile
            swapon /swapfile

            # Make permanent
            if ! grep -q '/swapfile' /etc/fstab; then
                echo '/swapfile none swap sw 0 0' >>/etc/fstab
            fi

            log_success "Swapfile created and activated"
        fi
    fi
}

# Configure hostname
configure_hostname() {
    if [[ -n "${HOSTNAME}" ]]; then
        log_info "Setting hostname to ${HOSTNAME}..."

        hostnamectl set-hostname "${HOSTNAME}"

        # Update /etc/hosts
        backup_file /etc/hosts
        # Remove any existing 127.0.1.1 entries
        sed -i '/^127\.0\.1\.1/d' /etc/hosts
        # Add the new entry after the 127.0.0.1 line
        sed -i "/^127\.0\.0\.1/a 127.0.1.1\t${HOSTNAME}" /etc/hosts

        log_success "Hostname set to ${HOSTNAME}"
    fi
}

# Install Docker
install_docker() {
    if [[ "${INSTALL_DOCKER}" == "true" ]]; then
        log_info "Installing Docker..."

        # Remove old versions
        apt-get remove -y docker docker-engine docker.io containerd runc || true

        # Add Docker's official GPG key
        install -m 0755 -d /etc/apt/keyrings
        curl -fsSL "https://download.docker.com/linux/${OS}/gpg" | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
        chmod a+r /etc/apt/keyrings/docker.gpg

        # Add repository
        echo \
            "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/${OS} \
          $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list >/dev/null

        # Install Docker
        apt-get update
        apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

        # Enable and start Docker
        systemctl enable docker
        systemctl start docker

        # Configure log rotation
        log_info "Configuring Docker log rotation..."
        cat >/etc/docker/daemon.json <<EOF
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
EOF

        systemctl restart docker
        log_success "Docker installed and configured"
    fi
}

# Create sudo user
create_user() {
    if [[ -n "${NEW_USER}" ]]; then
        log_info "Creating user ${NEW_USER}..."

        # Check if user already exists
        if id "${NEW_USER}" &>/dev/null; then
            log_warning "User ${NEW_USER} already exists"
        else
            # Create user with home directory
            useradd -m -s /bin/bash "${NEW_USER}"
            log_success "User ${NEW_USER} created"
        fi

        # Add to sudo group
        usermod -aG sudo "${NEW_USER}"

        # Configure passwordless sudo
        echo "${NEW_USER} ALL=(ALL) NOPASSWD:ALL" >"/etc/sudoers.d/${NEW_USER}"
        chmod 440 "/etc/sudoers.d/${NEW_USER}"

        # Add to docker group if Docker is installed
        if [[ "${INSTALL_DOCKER}" == "true" ]]; then
            usermod -aG docker "${NEW_USER}"
        fi

        # Import SSH keys
        if [[ -n "${SSH_KEY_URL}" ]]; then
            log_info "Importing SSH keys from ${SSH_KEY_TYPE}..."

            # Create .ssh directory
            USER_HOME="/home/${NEW_USER}"
            mkdir -p "${USER_HOME}/.ssh"
            chmod 700 "${USER_HOME}/.ssh"

            # Download and install keys
            if curl -fsSL "${SSH_KEY_URL}" >"${USER_HOME}/.ssh/authorized_keys"; then
                chmod 600 "${USER_HOME}/.ssh/authorized_keys"
                chown -R "${NEW_USER}:${NEW_USER}" "${USER_HOME}/.ssh"
                log_success "SSH keys imported successfully"
            else
                log_error "Failed to import SSH keys from ${SSH_KEY_URL}"
            fi
        fi

        log_success "User ${NEW_USER} configured with passwordless sudo"
    fi
}

# Harden SSH configuration
harden_ssh() {
    if [[ "${HARDEN_SSH}" == "true" ]]; then
        log_info "Hardening SSH configuration..."

        # Ensure SSH privilege separation directory exists
        if [[ ! -d /run/sshd ]]; then
            mkdir -p /run/sshd
            chmod 755 /run/sshd
        fi

        # Detect SSH service name
        local ssh_service="sshd"
        if systemctl list-unit-files | grep -E "^ssh\.service\s+" &>/dev/null; then
            ssh_service="ssh"
        fi

        backup_file /etc/ssh/sshd_config

        # Apply hardening settings
        cat >/etc/ssh/sshd_config.d/99-hardening.conf <<EOF
# SSH Hardening Configuration
Protocol 2
PermitRootLogin no
PasswordAuthentication no
PermitEmptyPasswords no
ChallengeResponseAuthentication no
UsePAM yes
X11Forwarding no
PrintMotd no
AcceptEnv LANG LC_*
ClientAliveInterval 300
ClientAliveCountMax 2
MaxAuthTries 3
MaxSessions 2
EOF

        # Add AllowUsers if we created a user
        if [[ -n "${NEW_USER}" ]]; then
            {
                echo
                echo "# Only allow specific users (add more as needed)"
                echo "AllowUsers ${NEW_USER}"
            } >>/etc/ssh/sshd_config.d/99-hardening.conf
        fi

        # Test SSH configuration
        if sshd -t; then
            systemctl restart "${ssh_service}"
            log_success "SSH hardening applied"
        else
            log_error "SSH configuration test failed, reverting changes"
            rm -f /etc/ssh/sshd_config.d/99-hardening.conf
            systemctl restart "${ssh_service}"
            return 1
        fi
    fi
}

# Configure fail2ban
configure_fail2ban() {
    if [[ "${INSTALL_FAIL2BAN}" == "true" ]]; then
        log_info "Installing and configuring fail2ban..."

        apt-get install -y fail2ban

        # Create local configuration
        cat >/etc/fail2ban/jail.local <<EOF
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 5
destemail = root@localhost
sendername = Fail2Ban
action = %(action_mwl)s

[sshd]
enabled = true
port = ssh
filter = sshd
logpath = /var/log/auth.log
maxretry = 3
EOF

        # Enable and start fail2ban
        systemctl enable fail2ban
        systemctl restart fail2ban

        log_success "fail2ban installed and configured"
    fi
}

# Lock root account
lock_root() {
    if [[ "${LOCK_ROOT}" == "true" ]]; then
        if [[ -z "${NEW_USER}" ]]; then
            log_error "Cannot lock root account without creating a sudo user first"
            return 1
        fi

        log_info "Locking root account..."
        passwd -l root
        log_success "Root account locked"
    fi
}

# Main execution
main() {
    check_root
    parse_args "$@"

    log_info "Starting server bootstrap..."

    detect_os
    install_essentials
    configure_timezone
    configure_swap
    configure_hostname
    install_docker
    create_user
    harden_ssh
    configure_fail2ban
    lock_root

    log_success "Server bootstrap completed successfully!"

    # Show summary
    echo
    echo "==================== Summary ===================="
    echo "OS: ${OS} ${VER}"
    [[ -n "${TIMEZONE}" ]] && echo "Timezone: ${TIMEZONE}"
    [[ -n "${SWAP_SIZE}" ]] && echo "Swap: ${SWAP_SIZE}"
    [[ -n "${HOSTNAME}" ]] && echo "Hostname: ${HOSTNAME}"
    [[ "${INSTALL_DOCKER}" == "true" ]] && echo "Docker: Installed"
    [[ -n "${NEW_USER}" ]] && echo "User: ${NEW_USER} (with sudo)"
    [[ "${HARDEN_SSH}" == "true" ]] && echo "SSH: Hardened"
    [[ "${INSTALL_FAIL2BAN}" == "true" ]] && echo "fail2ban: Configured"
    [[ "${LOCK_ROOT}" == "true" ]] && echo "Root: Locked"
    echo "================================================"

    if [[ "${HARDEN_SSH}" == "true" && -n "${NEW_USER}" ]]; then
        echo
        log_warning "SSH has been hardened. Make sure you can login as ${NEW_USER} before closing this session!"
    fi
}

# Run main function
main "$@"
