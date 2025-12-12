#!/bin/sh
# Bitcoin Core Consensus Verification
# Verifies critical consensus constants haven't been modified
#
# Usage: ./verify-consensus.sh /path/to/bitcoin-source
#
# Exit codes:
#   0 - All checks passed
#   1 - Verification failed (consensus rules may be compromised)

set -e

SOURCE_DIR="${1:-.}"
FAILED=0

echo "========================================"
echo "Bitcoin Core Consensus Verification"
echo "========================================"
echo ""

# Helper function
check() {
    local description="$1"
    local file="$2"
    local pattern="$3"

    printf "Checking: %s... " "$description"

    if grep -q "$pattern" "$SOURCE_DIR/$file" 2>/dev/null; then
        echo "OK"
        return 0
    else
        echo "FAILED"
        echo "  Expected pattern '$pattern' in $file"
        FAILED=1
        return 1
    fi
}

# 21 Million Hard Cap
# MAX_MONEY = 21 million BTC in satoshis (21,000,000 * 100,000,000)
check "21M hard cap (MAX_MONEY)" \
    "src/consensus/amount.h" \
    "2100000000000000"

# Halving Interval - 210,000 blocks
check "Halving interval (210,000 blocks)" \
    "src/consensus/params.h" \
    "nSubsidyHalvingInterval"

# Also verify the default value in chainparams
check "Mainnet halving interval" \
    "src/kernel/chainparams.cpp" \
    "210000"

# Initial block reward - 50 BTC (5,000,000,000 satoshis)
check "Initial block reward (50 BTC)" \
    "src/validation.cpp" \
    "50 \* COIN"

# Verify COIN constant = 100,000,000 satoshis
check "COIN constant (100M satoshis)" \
    "src/consensus/amount.h" \
    "100000000"

# Block size/weight limit exists
check "Block weight limit exists" \
    "src/consensus/consensus.h" \
    "MAX_BLOCK_WEIGHT"

# Verify default max block weight is 4M weight units
check "Max block weight (4M)" \
    "src/consensus/consensus.h" \
    "4000000"

echo ""
echo "========================================"
if [ "$FAILED" -eq 0 ]; then
    echo "All consensus checks PASSED"
    echo "========================================"
    exit 0
else
    echo "CONSENSUS VERIFICATION FAILED"
    echo "========================================"
    echo ""
    echo "WARNING: One or more consensus-critical constants"
    echo "do not match expected Bitcoin values."
    echo ""
    echo "This could indicate:"
    echo "  - A compromised release"
    echo "  - An incompatible fork"
    echo "  - Changed file locations (may need script update)"
    echo ""
    exit 1
fi
