.PHONY: all check lint test clean help format validate

# Default shell
SHELL := /bin/bash

# Script name
SCRIPT := bootstrap.sh

# Colors for output
GREEN := \033[0;32m
YELLOW := \033[1;33m
RED := \033[0;31m
NC := \033[0m

# Default target
all: check

# Help target
help:
	@echo "Server Bootstrap Script - Makefile"
	@echo ""
	@echo "Usage: make [target]"
	@echo ""
	@echo "Targets:"
	@echo "  check      - Run all checks (lint, format, validate)"
	@echo "  lint       - Run shellcheck on the script"
	@echo "  format     - Check script formatting with shfmt"
	@echo "  validate   - Validate script syntax"
	@echo "  test       - Run basic tests"
	@echo "  clean      - Clean temporary files"
	@echo "  help       - Show this help message"

# Check if required tools are installed
check-deps:
	@command -v shellcheck >/dev/null 2>&1 || { \
		echo -e "$(RED)Error: shellcheck is not installed$(NC)"; \
		echo "Install with: apt-get install shellcheck"; \
		exit 1; \
	}

# Lint with shellcheck
lint: check-deps
	@echo -e "$(YELLOW)Running shellcheck...$(NC)"
	@if shellcheck -x $(SCRIPT); then \
		echo -e "$(GREEN)✓ Shellcheck passed$(NC)"; \
	else \
		echo -e "$(RED)✗ Shellcheck failed$(NC)"; \
		exit 1; \
	fi

# Check formatting with shfmt (if available)
format:
	@if command -v shfmt >/dev/null 2>&1; then \
		echo -e "$(YELLOW)Checking formatting with shfmt...$(NC)"; \
		if shfmt -d -i 4 -ci $(SCRIPT); then \
			echo -e "$(GREEN)✓ Formatting check passed$(NC)"; \
		else \
			echo -e "$(RED)✗ Formatting check failed$(NC)"; \
			echo "Run 'make format-fix' to fix formatting"; \
			exit 1; \
		fi \
	else \
		echo -e "$(YELLOW)shfmt not installed, skipping format check$(NC)"; \
		echo "Install with: GO111MODULE=on go get mvdan.cc/sh/v3/cmd/shfmt"; \
	fi

# Fix formatting
format-fix:
	@if command -v shfmt >/dev/null 2>&1; then \
		echo -e "$(YELLOW)Fixing formatting with shfmt...$(NC)"; \
		shfmt -w -i 4 -ci $(SCRIPT); \
		echo -e "$(GREEN)✓ Formatting fixed$(NC)"; \
	else \
		echo -e "$(RED)Error: shfmt is not installed$(NC)"; \
		exit 1; \
	fi

# Validate script syntax
validate:
	@echo -e "$(YELLOW)Validating script syntax...$(NC)"
	@if bash -n $(SCRIPT); then \
		echo -e "$(GREEN)✓ Syntax validation passed$(NC)"; \
	else \
		echo -e "$(RED)✗ Syntax validation failed$(NC)"; \
		exit 1; \
	fi

# Run all checks
check: validate lint format
	@echo -e "$(GREEN)✓ All checks passed$(NC)"

# Basic functionality tests
test: check
	@echo -e "$(YELLOW)Running basic tests...$(NC)"
	@echo -e "$(YELLOW)Testing help option...$(NC)"
	@if ./$(SCRIPT) --help >/dev/null 2>&1; then \
		echo -e "$(GREEN)✓ Help test passed$(NC)"; \
	else \
		echo -e "$(RED)✗ Help test failed$(NC)"; \
		exit 1; \
	fi
	@echo -e "$(YELLOW)Testing with invalid option...$(NC)"
	@if ./$(SCRIPT) --invalid-option 2>&1 | grep -q "Unknown option"; then \
		echo -e "$(GREEN)✓ Invalid option test passed$(NC)"; \
	else \
		echo -e "$(RED)✗ Invalid option test failed$(NC)"; \
		exit 1; \
	fi
	@echo -e "$(GREEN)✓ Basic tests passed$(NC)"

# Run tests in Docker containers
test-docker: check
	@echo -e "$(YELLOW)Running Docker-based tests...$(NC)"
	@echo "Testing on Debian 11..."
	@docker run --rm -v $(PWD):/workspace debian:11 bash -c "cd /workspace && ./$(SCRIPT) --help"
	@echo "Testing on Debian 12..."
	@docker run --rm -v $(PWD):/workspace debian:12 bash -c "cd /workspace && ./$(SCRIPT) --help"
	@echo "Testing on Ubuntu 22.04..."
	@docker run --rm -v $(PWD):/workspace ubuntu:22.04 bash -c "cd /workspace && ./$(SCRIPT) --help"
	@echo "Testing on Ubuntu 24.04..."
	@docker run --rm -v $(PWD):/workspace ubuntu:24.04 bash -c "cd /workspace && ./$(SCRIPT) --help"
	@echo -e "$(GREEN)✓ Docker tests passed$(NC)"

# Clean temporary files
clean:
	@echo -e "$(YELLOW)Cleaning temporary files...$(NC)"
	@rm -f *.tmp *.bak
	@echo -e "$(GREEN)✓ Cleaned$(NC)"