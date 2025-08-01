# Changelog

All notable changes to the Server Bootstrap Script will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2025-08-01

### Added
- Initial release of server bootstrap script
- OS detection and compatibility check for Debian 11/12 and Ubuntu 22.04/24.04
- System upgrade and essential packages installation
  - curl, wget, gnupg, lsb-release, ca-certificates
  - apt-transport-https, software-properties-common
  - bash-completion, btop, htop, sudo
  - net-tools, dnsutils, nano, vim, git
- Timezone configuration with validation
- Swapfile creation with automatic detection of existing swap
  - Support for dphys-swapfile on Raspberry Pi and similar systems
  - Configurable swap size (e.g., 1G, 2G)
- Hostname configuration with /etc/hosts update
  - Properly handles missing 127.0.1.1 entry
- Docker installation from official repository
  - Docker CE, CLI, containerd, and plugins
  - Automatic log rotation configuration (10MB max, 3 files)
  - User added to docker group when creating new user
- User management features
  - Create new sudo user with passwordless sudo
  - SSH key import with unified syntax (-k/--ssh-key flag)
    - GitHub: `-k github:USERNAME`
    - GitLab: `-k gitlab:USERNAME`
    - Direct URL: `-k https://example.com/keys`
- SSH hardening configuration
  - Disable root login
  - Disable password authentication
  - Limit authentication attempts
  - Configure client timeouts
  - Restrict to specific users
  - Automatic SSH service detection (ssh.service vs sshd.service)
  - Creates /run/sshd directory if missing
- fail2ban installation and configuration
  - Default rules for SSH protection
  - Configurable ban time and retry limits
- Root account locking (with safety check for sudo user)
- Comprehensive backup system
  - Automatic backup of all modified files
  - Timestamp-based backup naming
- Command-line argument parsing with short and long options
- Colored output for better readability
- Help documentation with usage examples
- Error handling and validation
- Summary report after completion
- Skip upgrade option for faster subsequent runs
- Development tooling
  - Makefile for common development tasks (lint, test, format)
  - ShellCheck integration for code quality
  - GitHub Actions CI workflow for automated testing
  - MIT License

### Security
- SSH configuration testing before applying changes
- Validation of timezone input
- Root account locking only when sudo user exists
- Warning messages for critical operations

### Technical
- POSIX-compliant shell scripting
- Idempotent operations where possible
- Proper error handling with set -euo pipefail
- Logging functions for consistent output
- OS detection using /etc/os-release