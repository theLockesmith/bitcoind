#!/bin/sh
set -e

# Bitcoin Core Docker Entrypoint
# OpenShift compatible - no chown operations, supports arbitrary UIDs

BITCOIN_DATA="${BITCOIN_DATA:-/data}"
BITCOIN_WALLET="${BITCOIN_WALLET:-/wallet}"

# Ensure data directories exist (they should, but be safe)
mkdir -p "${BITCOIN_DATA}" "${BITCOIN_WALLET}"

# If first argument is not a flag, assume it's a command
if [ "${1#-}" = "$1" ] && [ "$1" != "bitcoind" ]; then
    exec "$@"
fi

# Build bitcoind arguments
ARGS=""

# Set data directory
ARGS="${ARGS} -datadir=${BITCOIN_DATA}"

# Set wallet directory if different from data
if [ "${BITCOIN_WALLET}" != "${BITCOIN_DATA}" ]; then
    ARGS="${ARGS} -walletdir=${BITCOIN_WALLET}"
fi

# Add any extra arguments from environment
if [ -n "${BITCOIN_EXTRA_ARGS}" ]; then
    ARGS="${ARGS} ${BITCOIN_EXTRA_ARGS}"
fi

# If running as bitcoind, pass all arguments
if [ "$1" = "bitcoind" ]; then
    shift
    exec bitcoind ${ARGS} "$@"
fi

# Default: run bitcoind with args
exec bitcoind ${ARGS} "$@"
