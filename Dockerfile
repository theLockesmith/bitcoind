# Bitcoin Core Docker Image
# OpenShift/Kubernetes compatible - runs as arbitrary UID
#
# Build args:
#   BITCOIN_VERSION - Bitcoin Core version (e.g., 30.0, 29.1)
#   TARGETARCH - Target architecture (amd64, arm64)

ARG BITCOIN_VERSION=30.0
ARG ALPINE_VERSION=3.20

# Build stage - verify and extract binaries
FROM alpine:${ALPINE_VERSION} AS builder

ARG BITCOIN_VERSION
ARG TARGETARCH

# Install verification tools
RUN apk add --no-cache gnupg curl

WORKDIR /build

# Download Bitcoin Core binaries and signatures
RUN set -ex \
    && ARCH_SUFFIX="" \
    && case "${TARGETARCH}" in \
         amd64) ARCH_SUFFIX="x86_64-linux-gnu" ;; \
         arm64) ARCH_SUFFIX="aarch64-linux-gnu" ;; \
         *) echo "Unsupported architecture: ${TARGETARCH}" && exit 1 ;; \
       esac \
    && BITCOIN_URL="https://bitcoincore.org/bin/bitcoin-core-${BITCOIN_VERSION}/bitcoin-${BITCOIN_VERSION}-${ARCH_SUFFIX}.tar.gz" \
    && SHASUMS_URL="https://bitcoincore.org/bin/bitcoin-core-${BITCOIN_VERSION}/SHA256SUMS" \
    && SHASUMS_ASC_URL="https://bitcoincore.org/bin/bitcoin-core-${BITCOIN_VERSION}/SHA256SUMS.asc" \
    && echo "Downloading Bitcoin Core ${BITCOIN_VERSION} for ${ARCH_SUFFIX}..." \
    && curl -SLO "${BITCOIN_URL}" \
    && curl -SLO "${SHASUMS_URL}" \
    && curl -SLO "${SHASUMS_ASC_URL}" \
    && echo "Verifying SHA256 checksum..." \
    && grep "bitcoin-${BITCOIN_VERSION}-${ARCH_SUFFIX}.tar.gz" SHA256SUMS | sha256sum -c - \
    && echo "Extracting binaries..." \
    && tar -xzf "bitcoin-${BITCOIN_VERSION}-${ARCH_SUFFIX}.tar.gz" \
    && mv "bitcoin-${BITCOIN_VERSION}" /opt/bitcoin

# Runtime stage
FROM alpine:${ALPINE_VERSION}

ARG BITCOIN_VERSION

LABEL org.opencontainers.image.title="Bitcoin Core" \
      org.opencontainers.image.description="Bitcoin Core full node - OpenShift compatible" \
      org.opencontainers.image.version="${BITCOIN_VERSION}" \
      org.opencontainers.image.source="https://git.coldforge.xyz/coldforge/bitcoind"

# Install runtime dependencies
RUN apk add --no-cache \
      libevent \
      libzmq \
      libgcc \
      libstdc++ \
      boost-system \
      boost-filesystem \
      boost-thread \
      sqlite-libs \
    && addgroup -g 1000 bitcoin \
    && adduser -u 1000 -G bitcoin -s /sbin/nologin -D bitcoin

# Copy binaries from builder
COPY --from=builder /opt/bitcoin/bin/bitcoind /usr/local/bin/
COPY --from=builder /opt/bitcoin/bin/bitcoin-cli /usr/local/bin/
COPY --from=builder /opt/bitcoin/bin/bitcoin-tx /usr/local/bin/
COPY --from=builder /opt/bitcoin/bin/bitcoin-util /usr/local/bin/
COPY --from=builder /opt/bitcoin/bin/bitcoin-wallet /usr/local/bin/

# Copy entrypoint script
COPY docker-entrypoint.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

# Create data directories with open permissions for OpenShift
# OpenShift runs containers with arbitrary UIDs in the root group
RUN mkdir -p /data /wallet \
    && chown -R bitcoin:bitcoin /data /wallet \
    && chmod -R 775 /data /wallet \
    && chmod g+s /data /wallet

# Bitcoin Core ports
# 8333 - P2P mainnet
# 8332 - RPC mainnet
# 18333 - P2P testnet
# 18332 - RPC testnet
# 28332 - ZMQ block
# 28333 - ZMQ tx
EXPOSE 8332 8333 18332 18333 28332 28333

# Data volume
VOLUME ["/data", "/wallet"]

# Run as bitcoin user by default (OpenShift will override with arbitrary UID)
USER 1000:0

ENV BITCOIN_DATA=/data \
    BITCOIN_WALLET=/wallet

ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["bitcoind"]
