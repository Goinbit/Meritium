.PHONY: help build build-rust build-solidity build-typescript test test-rust test-solidity test-typescript fmt fmt-rust fmt-solidity fmt-typescript lint lint-rust lint-solidity lint-typescript dev-up dev-down clean audit-index-check

# Color output for help
CYAN := \033[0;36m
GREEN := \033[0;32m
YELLOW := \033[1;33m
NC := \033[0m # No Color

help:
	@echo "$(CYAN)Meritium Development Commands$(NC)"
	@echo ""
	@echo "$(GREEN)Building$(NC)"
	@echo "  make build              Build all components (Rust, Solidity, TypeScript)"
	@echo "  make build-rust         Build Rust chain"
	@echo "  make build-solidity     Build Solidity contracts"
	@echo "  make build-typescript   Build TypeScript packages"
	@echo ""
	@echo "$(GREEN)Testing$(NC)"
	@echo "  make test               Run all tests"
	@echo "  make test-rust          Run Rust tests"
	@echo "  make test-solidity      Run Solidity tests"
	@echo "  make test-typescript    Run TypeScript tests"
	@echo ""
	@echo "$(GREEN)Code Quality$(NC)"
	@echo "  make fmt                Format all code"
	@echo "  make fmt-rust           Format Rust code"
	@echo "  make fmt-solidity       Format Solidity code"
	@echo "  make fmt-typescript     Format TypeScript code"
	@echo "  make lint               Lint all code"
	@echo "  make lint-rust          Lint Rust code"
	@echo "  make lint-solidity      Lint Solidity code"
	@echo "  make lint-typescript    Lint TypeScript code"
	@echo ""
	@echo "$(GREEN)Development Infrastructure$(NC)"
	@echo "  make dev-up             Start Docker development environment"
	@echo "  make dev-down           Stop Docker development environment"
	@echo "  make dev-logs           View logs from Docker environment"
	@echo "  make dev-reset          Reset Docker environment (purge volumes)"
	@echo ""
	@echo "$(GREEN)Utilities$(NC)"
	@echo "  make clean              Clean all build artifacts"
	@echo "  make setup-devnet       Setup local development network"
	@echo "  make audit-index-check  Validate audit/reports/INDEX.md coverage"

# ============================================================================
# Building Targets
# ============================================================================

build: build-rust build-solidity build-typescript
	@echo "$(GREEN)✓ All components built successfully$(NC)"

build-rust:
	@echo "$(YELLOW)Building Rust chain...$(NC)"
	cd chain && cargo build --release
	@echo "$(GREEN)✓ Rust chain built$(NC)"

build-solidity:
	@echo "$(YELLOW)Building Solidity contracts...$(NC)"
	cd contracts && forge build
	@echo "$(GREEN)✓ Solidity contracts built$(NC)"

build-typescript:
	@echo "$(YELLOW)Building TypeScript packages...$(NC)"
	cd packages && pnpm install && pnpm -r build
	@echo "$(GREEN)✓ TypeScript packages built$(NC)"

# ============================================================================
# Testing Targets
# ============================================================================

test: test-rust test-solidity test-typescript
	@echo "$(GREEN)✓ All tests passed$(NC)"

test-rust:
	@echo "$(YELLOW)Running Rust tests...$(NC)"
	cd chain && cargo test --workspace --verbose
	@echo "$(GREEN)✓ Rust tests passed$(NC)"

test-solidity:
	@echo "$(YELLOW)Running Solidity tests...$(NC)"
	cd contracts && forge test -vvv
	@echo "$(GREEN)✓ Solidity tests passed$(NC)"

test-typescript:
	@echo "$(YELLOW)Running TypeScript tests...$(NC)"
	cd packages && pnpm -r test
	@echo "$(GREEN)✓ TypeScript tests passed$(NC)"

# ============================================================================
# Code Quality Targets
# ============================================================================

fmt: fmt-rust fmt-solidity fmt-typescript
	@echo "$(GREEN)✓ All code formatted$(NC)"

fmt-rust:
	@echo "$(YELLOW)Formatting Rust code...$(NC)"
	cd chain && cargo fmt
	@echo "$(GREEN)✓ Rust formatted$(NC)"

fmt-solidity:
	@echo "$(YELLOW)Formatting Solidity code...$(NC)"
	cd contracts && forge fmt
	@echo "$(GREEN)✓ Solidity formatted$(NC)"

fmt-typescript:
	@echo "$(YELLOW)Formatting TypeScript code...$(NC)"
	cd packages && pnpm -r format
	@echo "$(GREEN)✓ TypeScript formatted$(NC)"

lint: lint-rust lint-solidity lint-typescript
	@echo "$(GREEN)✓ All code linted$(NC)"

lint-rust:
	@echo "$(YELLOW)Linting Rust code...$(NC)"
	cd chain && cargo clippy --workspace -- -D warnings
	@echo "$(GREEN)✓ Rust linted$(NC)"

lint-solidity:
	@echo "$(YELLOW)Linting Solidity code...$(NC)"
	@which solhint > /dev/null || (echo "$(YELLOW)solhint not found, skipping$(NC)" && exit 0)
	cd contracts && solhint 'src/**/*.sol'
	@echo "$(GREEN)✓ Solidity linted$(NC)"

lint-typescript:
	@echo "$(YELLOW)Linting TypeScript code...$(NC)"
	cd packages && pnpm -r lint
	@echo "$(GREEN)✓ TypeScript linted$(NC)"

# ============================================================================
# Development Infrastructure Targets
# ============================================================================

dev-up:
	@echo "$(YELLOW)Starting Docker development environment...$(NC)"
	cd deploy && docker-compose up -d
	@echo "$(GREEN)✓ Development environment started$(NC)"
	@echo ""
	@echo "$(CYAN)Available services:$(NC)"
	@echo "  Meritium Nodes:    http://localhost:8545 (RPC), ws://localhost:8546"
	@echo "  Anvil (Dev EVM):   http://localhost:8547"
	@echo "  Prometheus:        http://localhost:9090"
	@echo "  Grafana:           http://localhost:3000 (admin/admin)"

dev-down:
	@echo "$(YELLOW)Stopping Docker development environment...$(NC)"
	cd deploy && docker-compose down
	@echo "$(GREEN)✓ Development environment stopped$(NC)"

dev-logs:
	@echo "$(YELLOW)Showing Docker logs (Ctrl+C to exit)...$(NC)"
	cd deploy && docker-compose logs -f

dev-reset:
	@echo "$(YELLOW)Resetting Docker development environment (will delete data)...$(NC)"
	cd deploy && docker-compose down -v
	@echo "$(GREEN)✓ Development environment reset$(NC)"

# ============================================================================
# Utility Targets
# ============================================================================

clean:
	@echo "$(YELLOW)Cleaning build artifacts...$(NC)"
	cd chain && cargo clean
	cd contracts && forge clean
	cd packages && rm -rf node_modules dist && pnpm -r clean
	rm -rf build dist coverage
	@echo "$(GREEN)✓ Clean complete$(NC)"

setup-devnet:
	@echo "$(YELLOW)Setting up local development network...$(NC)"
	bash deploy/scripts/setup-devnet.sh
	@echo "$(GREEN)✓ Development network ready$(NC)"

audit-index-check:
	@echo "$(YELLOW)Validating audit report index...$(NC)"
	bash scripts/check-audit-index.sh
	@echo "$(GREEN)✓ Audit report index is valid$(NC)"

# ============================================================================
# Convenience Targets
# ============================================================================

.DEFAULT_GOAL := help
