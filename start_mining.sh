#!/usr/bin/env bash
# Equium ($EQM) CPU miner launcher
# Wraps the official equium-cli-miner from https://github.com/HannaPrints/equium
#
# Usage:
#   ./start_mining.sh                 # uses defaults / .env
#   THREADS=8 ./start_mining.sh       # override threads
#   ./start_mining.sh --max-blocks 5  # extra flags forwarded to miner

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# ---------- load .env ----------
if [[ -f "$SCRIPT_DIR/.env" ]]; then
    # shellcheck disable=SC1091
    set -a; source "$SCRIPT_DIR/.env"; set +a
fi

# ---------- defaults ----------
EQUIUM_REPO="${EQUIUM_REPO:-https://github.com/HannaPrints/equium.git}"
EQUIUM_DIR="${EQUIUM_DIR:-$SCRIPT_DIR/equium}"
RPC_URL="${RPC_URL:-https://api.mainnet-beta.solana.com}"
KEYPAIR="${KEYPAIR:-$HOME/.config/solana/id.json}"
THREADS="${THREADS:-0}"            # 0 = all physical cores
MAX_BLOCKS="${MAX_BLOCKS:-0}"      # 0 = run forever
CU_LIMIT="${CU_LIMIT:-1400000}"
MAX_NONCES_PER_ROUND="${MAX_NONCES_PER_ROUND:-4096}"

log()  { printf '\033[1;36m[equium]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[equium]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[equium]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------- prerequisites ----------
ensure_rust() {
    if ! command -v cargo >/dev/null 2>&1; then
        log "Installing Rust toolchain (rustup)..."
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain stable
        # shellcheck disable=SC1091
        source "$HOME/.cargo/env"
    fi
    log "rustc: $(rustc --version)"
}

ensure_solana() {
    if ! command -v solana-keygen >/dev/null 2>&1; then
        log "Installing Solana CLI..."
        sh -c "$(curl -sSfL https://release.anza.xyz/stable/install)"
        export PATH="$HOME/.local/share/solana/install/active_release/bin:$PATH"
    fi
    log "solana-cli: $(solana --version 2>/dev/null || echo 'present')"
}

ensure_build_deps() {
    # libudev / pkg-config / build-essential are commonly needed by solana-sdk crates on Linux
    if [[ "$(uname -s)" == "Linux" ]] && command -v apt-get >/dev/null 2>&1; then
        if ! dpkg -s build-essential pkg-config libssl-dev libudev-dev >/dev/null 2>&1; then
            log "Installing build dependencies (sudo required)..."
            sudo apt-get update -y
            sudo apt-get install -y build-essential pkg-config libssl-dev libudev-dev curl git
        fi
    fi
}

ensure_keypair() {
    if [[ ! -f "$KEYPAIR" ]]; then
        warn "Keypair not found at $KEYPAIR"
        read -r -p "Generate a new Solana keypair there? [y/N] " ans
        if [[ "$ans" =~ ^[Yy]$ ]]; then
            mkdir -p "$(dirname "$KEYPAIR")"
            solana-keygen new --no-bip39-passphrase --outfile "$KEYPAIR"
        else
            die "Refusing to start without a keypair. Set KEYPAIR=/path/to/id.json or generate one."
        fi
    fi
    local pubkey
    pubkey="$(solana-keygen pubkey "$KEYPAIR")"
    log "Miner wallet: $pubkey"
    log "Reminder: fund this wallet with a small amount of SOL (< 0.01) to pay tx fees."
}

# ---------- build ----------
clone_or_update() {
    if [[ ! -d "$EQUIUM_DIR/.git" ]]; then
        log "Cloning $EQUIUM_REPO -> $EQUIUM_DIR"
        git clone --depth=1 "$EQUIUM_REPO" "$EQUIUM_DIR"
    else
        log "Updating existing checkout in $EQUIUM_DIR"
        git -C "$EQUIUM_DIR" fetch --depth=1 origin
        git -C "$EQUIUM_DIR" reset --hard origin/HEAD
    fi
}

build_miner() {
    local bin="$EQUIUM_DIR/target/release/equium-miner"
    if [[ -x "$bin" && -z "${REBUILD:-}" ]]; then
        log "equium-miner already built ($bin). Set REBUILD=1 to force rebuild."
        return
    fi
    log "Building equium-cli-miner in release mode (this can take several minutes)..."
    (cd "$EQUIUM_DIR" && cargo build -p equium-cli-miner --release)
}

# ---------- run ----------
run_miner() {
    local bin="$EQUIUM_DIR/target/release/equium-miner"
    [[ -x "$bin" ]] || die "Build failed: $bin not found"

    log "Starting miner"
    log "  rpc-url:              $RPC_URL"
    log "  keypair:              $KEYPAIR"
    log "  threads:              $THREADS  (0 = all physical cores)"
    log "  max-blocks:           $MAX_BLOCKS  (0 = forever)"
    log "  cu-limit:             $CU_LIMIT"
    log "  max-nonces-per-round: $MAX_NONCES_PER_ROUND"

    exec "$bin" \
        --rpc-url "$RPC_URL" \
        --keypair "$KEYPAIR" \
        --threads "$THREADS" \
        --max-blocks "$MAX_BLOCKS" \
        --cu-limit "$CU_LIMIT" \
        --max-nonces-per-round "$MAX_NONCES_PER_ROUND" \
        "$@"
}

main() {
    ensure_build_deps
    ensure_rust
    ensure_solana
    ensure_keypair
    clone_or_update
    build_miner
    run_miner "$@"
}

main "$@"
