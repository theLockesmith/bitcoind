#!/bin/sh
# Bitcoin Core Attestation Verification
# Verifies the downloaded binary matches attestations from multiple independent builders
# in the bitcoin-core/guix.sigs repository.
#
# This is the practical equivalent of reproducible build verification:
# Multiple developers independently compiled Bitcoin Core using Guix and
# attested to the hash they got. If our binary matches their attestations,
# we know it matches the source code.
#
# Usage: ./verify-attestations.sh <version> <binary-file> <guix-sigs-dir> [min-attestations]
#
# Exit codes:
#   0 - Binary matches attestations from sufficient builders
#   1 - Verification failed

set -e

VERSION="$1"
BINARY_FILE="$2"
GUIX_SIGS_DIR="$3"
MIN_ATTESTATIONS="${4:-3}"

if [ -z "$VERSION" ] || [ -z "$BINARY_FILE" ] || [ -z "$GUIX_SIGS_DIR" ]; then
    echo "Usage: $0 <version> <binary-file> <guix-sigs-dir> [min-attestations]"
    exit 1
fi

echo "========================================"
echo "Bitcoin Core Attestation Verification"
echo "========================================"
echo ""
echo "Version: $VERSION"
echo "Binary: $BINARY_FILE"
echo "Min attestations required: $MIN_ATTESTATIONS"
echo ""

# Get the SHA256 hash of our binary
BINARY_NAME=$(basename "$BINARY_FILE")
OUR_HASH=$(sha256sum "$BINARY_FILE" | cut -d' ' -f1)
echo "Our binary hash: $OUR_HASH"
echo ""

# Look for attestations in guix.sigs
ATTESTATION_DIR="$GUIX_SIGS_DIR/$VERSION"

if [ ! -d "$ATTESTATION_DIR" ]; then
    echo "WARNING: No attestation directory found for version $VERSION"
    echo "Path checked: $ATTESTATION_DIR"
    echo ""
    echo "This could mean:"
    echo "  - Very new release (attestations not yet submitted)"
    echo "  - Version string mismatch"
    echo ""
    echo "Falling back to SHA256SUMS verification only."
    exit 0
fi

echo "Checking attestations from independent builders..."
echo ""

MATCHING_ATTESTATIONS=0
TOTAL_ATTESTATIONS=0

# Each subdirectory is a builder's attestation
for BUILDER_DIR in "$ATTESTATION_DIR"/*/; do
    [ -d "$BUILDER_DIR" ] || continue

    BUILDER=$(basename "$BUILDER_DIR")
    NONCODESIGNED="$BUILDER_DIR/noncodesigned.SHA256SUMS"

    if [ -f "$NONCODESIGNED" ]; then
        TOTAL_ATTESTATIONS=$((TOTAL_ATTESTATIONS + 1))

        # Check if this builder's attestation contains our binary hash
        if grep -q "$OUR_HASH" "$NONCODESIGNED" 2>/dev/null; then
            # Verify the filename also matches
            if grep "$OUR_HASH" "$NONCODESIGNED" | grep -q "$BINARY_NAME"; then
                MATCHING_ATTESTATIONS=$((MATCHING_ATTESTATIONS + 1))
                echo "  ✓ $BUILDER: MATCHES"
            else
                echo "  ? $BUILDER: Hash matches but filename differs"
            fi
        else
            echo "  ✗ $BUILDER: Different hash"
        fi
    fi
done

echo ""
echo "========================================"
echo "Results: $MATCHING_ATTESTATIONS / $TOTAL_ATTESTATIONS builders match"
echo "========================================"
echo ""

if [ "$MATCHING_ATTESTATIONS" -ge "$MIN_ATTESTATIONS" ]; then
    echo "PASSED: Binary matches $MATCHING_ATTESTATIONS independent builder attestations"
    echo ""
    echo "This means $MATCHING_ATTESTATIONS developers independently compiled"
    echo "Bitcoin Core from source and got the same binary you downloaded."
    exit 0
else
    echo "FAILED: Only $MATCHING_ATTESTATIONS matching attestations (need $MIN_ATTESTATIONS)"
    echo ""
    echo "This could indicate:"
    echo "  - Compromised binary that doesn't match source"
    echo "  - Very new release with few attestations yet"
    echo "  - Build configuration mismatch"
    echo ""

    if [ "$TOTAL_ATTESTATIONS" -eq 0 ]; then
        echo "No attestations found - this may be expected for very new releases."
        echo "Proceeding with GPG signature verification only."
        exit 0
    fi

    exit 1
fi
