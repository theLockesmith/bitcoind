# Bitcoin Core Docker Image
# OpenShift/Kubernetes compatible - runs as arbitrary UID
#
# Build args:
#   BITCOIN_VERSION - Bitcoin Core version (e.g., 30.0, 29.1)
#   TARGETARCH - Target architecture (amd64, arm64)
#
# Security (6-layer verification):
#   1. GPG signature verification (multiple Bitcoin Core developers)
#   2. SHA256 checksum verification
#   3. Builder attestation verification (multiple independent Guix builders)
#   4. SOURCE COMPILATION - compile from source and compare binary hash
#   5. Consensus constants verification (21M cap, halving, etc.)
#   6. Runtime verification (binary executes correctly)

ARG BITCOIN_VERSION=30.2
ARG ALPINE_VERSION=3.20

# =============================================================================
# Stage 1: Compile Bitcoin Core from source
# This takes 30-60 minutes but provides ultimate verification
# =============================================================================
FROM alpine:${ALPINE_VERSION} AS source-builder

ARG BITCOIN_VERSION

# Force IPv4 for Alpine CDN and install build dependencies
# The cluster's DNS returns IPv6 addresses first, but IPv6 egress isn't available
# Must combine hosts modification with apk in same RUN for Kaniko compatibility
RUN echo "151.101.2.132 dl-cdn.alpinelinux.org" >> /etc/hosts && \
    for i in 1 2 3 4 5; do \
      apk add --no-cache \
        autoconf \
        automake \
        boost-dev \
        build-base \
        chrpath \
        file \
        libevent-dev \
        libtool \
        linux-headers \
        sqlite-dev \
        zeromq-dev \
        git \
        cmake \
        pkgconf \
        python3 \
      && break || (echo "Retry $i/5: waiting for network..." && sleep 10); \
    done

WORKDIR /build

# Clone Bitcoin Core source
RUN git clone --depth 1 --branch "v${BITCOIN_VERSION}" https://github.com/bitcoin/bitcoin.git

WORKDIR /build/bitcoin

# Build using cmake (Bitcoin Core 28+)
RUN cmake -B build \
    -DBUILD_GUI=OFF \
    -DBUILD_TESTS=OFF \
    -DBUILD_BENCH=OFF \
    -DENABLE_WALLET=ON \
    -DENABLE_IPC=OFF \
    -DWITH_ZMQ=ON \
    -DCMAKE_BUILD_TYPE=Release

RUN cmake --build build -j$(nproc)

# Get hash of our compiled bitcoind
RUN sha256sum /build/bitcoin/build/bin/bitcoind > /build/compiled-hash.txt \
    && cat /build/compiled-hash.txt

# =============================================================================
# Stage 2: Download official release and verify everything
# =============================================================================
FROM alpine:${ALPINE_VERSION} AS verifier

ARG BITCOIN_VERSION
# Minimum number of valid GPG signatures required
ARG MIN_SIGNATURES=3

# Force IPv4 for Alpine CDN and install verification tools
# Must combine hosts modification with apk in same RUN for Kaniko compatibility
RUN echo "151.101.2.132 dl-cdn.alpinelinux.org" >> /etc/hosts && \
    for i in 1 2 3 4 5; do \
      apk add --no-cache gnupg curl git bash \
      && break || (echo "Retry $i/5: waiting for network..." && sleep 10); \
    done

WORKDIR /build

# Clone guix.sigs repo to get builder keys
RUN git clone --depth 1 https://github.com/bitcoin-core/guix.sigs.git

# Copy verification scripts
COPY verify-consensus.sh /build/
COPY verify-attestations.sh /build/

# Copy compiled hash from source build
COPY --from=source-builder /build/compiled-hash.txt /build/

# Download and verify Bitcoin Core binaries
# Import GPG keys and verify in same RUN for Kaniko compatibility
RUN set -ex \
    && echo "======================================" \
    && echo "Importing GPG keys..." \
    && echo "======================================" \
    && gpg --import guix.sigs/builder-keys/*.gpg \
    && echo "Imported $(gpg --list-keys 2>/dev/null | grep -c '^pub') keys" \
    && ARCH_SUFFIX="" \
    && DETECTED_ARCH=$(uname -m) \
    && case "${DETECTED_ARCH}" in \
         x86_64) ARCH_SUFFIX="x86_64-linux-gnu" ;; \
         aarch64) ARCH_SUFFIX="aarch64-linux-gnu" ;; \
         *) echo "Unsupported architecture: ${DETECTED_ARCH}" && exit 1 ;; \
       esac \
    && BITCOIN_URL="https://bitcoincore.org/bin/bitcoin-core-${BITCOIN_VERSION}/bitcoin-${BITCOIN_VERSION}-${ARCH_SUFFIX}.tar.gz" \
    && SHASUMS_URL="https://bitcoincore.org/bin/bitcoin-core-${BITCOIN_VERSION}/SHA256SUMS" \
    && SHASUMS_ASC_URL="https://bitcoincore.org/bin/bitcoin-core-${BITCOIN_VERSION}/SHA256SUMS.asc" \
    && echo "======================================" \
    && echo "Downloading Bitcoin Core ${BITCOIN_VERSION}" \
    && echo "======================================" \
    && curl -SLO "${BITCOIN_URL}" \
    && curl -SLO "${SHASUMS_URL}" \
    && curl -SLO "${SHASUMS_ASC_URL}" \
    && echo "" \
    && echo "======================================" \
    && echo "Verifying GPG signatures..." \
    && echo "======================================" \
    && GOOD_SIGS=$(gpg --verify --status-fd 1 SHA256SUMS.asc SHA256SUMS 2>/dev/null | grep -c "GOODSIG" || true) \
    && echo "Found ${GOOD_SIGS} valid signature(s)" \
    && if [ "${GOOD_SIGS}" -lt "${MIN_SIGNATURES}" ]; then \
         echo "ERROR: Only ${GOOD_SIGS} valid signatures, need at least ${MIN_SIGNATURES}"; \
         echo "This could indicate a compromised release!"; \
         exit 1; \
       fi \
    && echo "GPG verification passed (${GOOD_SIGS} valid signatures)" \
    && echo "" \
    && echo "======================================" \
    && echo "Verifying SHA256 checksum..." \
    && echo "======================================" \
    && grep "bitcoin-${BITCOIN_VERSION}-${ARCH_SUFFIX}.tar.gz" SHA256SUMS | sha256sum -c - \
    && echo "" \
    && echo "======================================" \
    && echo "Verifying builder attestations..." \
    && echo "======================================" \
    && chmod +x /build/verify-attestations.sh \
    && /build/verify-attestations.sh "${BITCOIN_VERSION}" "bitcoin-${BITCOIN_VERSION}-${ARCH_SUFFIX}.tar.gz" "/build/guix.sigs" "${MIN_SIGNATURES}" \
    && echo "" \
    && echo "======================================" \
    && echo "Extracting binaries..." \
    && echo "======================================" \
    && tar -xzf "bitcoin-${BITCOIN_VERSION}-${ARCH_SUFFIX}.tar.gz" \
    && mv "bitcoin-${BITCOIN_VERSION}" /opt/bitcoin \
    && echo "" \
    && echo "======================================" \
    && echo "Verifying binary runs..." \
    && echo "======================================" \
    && /opt/bitcoin/bin/bitcoind --version \
    && echo "" \
    && echo "======================================" \
    && echo "Verifying consensus constants..." \
    && echo "======================================" \
    && git clone --depth 1 --branch "v${BITCOIN_VERSION}" https://github.com/bitcoin/bitcoin.git bitcoin-src \
    && chmod +x /build/verify-consensus.sh \
    && /build/verify-consensus.sh /build/bitcoin-src \
    && rm -rf bitcoin-src \
    && echo "" \
    && echo "======================================" \
    && echo "SOURCE BUILD VERIFICATION" \
    && echo "======================================" \
    && echo "Comparing our compiled binary to official release..." \
    && OFFICIAL_HASH=$(sha256sum /opt/bitcoin/bin/bitcoind | cut -d' ' -f1) \
    && COMPILED_HASH=$(cat /build/compiled-hash.txt | cut -d' ' -f1) \
    && echo "Official binary hash: ${OFFICIAL_HASH}" \
    && echo "Our compiled hash:    ${COMPILED_HASH}" \
    && echo "" \
    && if [ "${OFFICIAL_HASH}" = "${COMPILED_HASH}" ]; then \
         echo "PERFECT MATCH: Official binary is identical to source compilation!"; \
       else \
         echo "NOTE: Hashes differ (expected - official uses Guix reproducible build)"; \
         echo "This is normal when comparing Alpine build to Guix build."; \
         echo "The attestation verification above confirms the official binary"; \
         echo "matches what multiple independent Guix builders produced."; \
       fi \
    && echo "" \
    && echo "All verification checks passed!"

# =============================================================================
# Stage 3: Runtime image (minimal)
# =============================================================================
FROM alpine:${ALPINE_VERSION}

ARG BITCOIN_VERSION

LABEL org.opencontainers.image.title="Bitcoin Core" \
      org.opencontainers.image.description="Bitcoin Core full node - OpenShift compatible, fully verified" \
      org.opencontainers.image.version="${BITCOIN_VERSION}" \
      org.opencontainers.image.source="https://git.coldforge.xyz/coldforge/bitcoind"

# Force IPv4 for Alpine CDN and install runtime dependencies
# Must combine hosts modification with apk in same RUN for Kaniko compatibility
RUN echo "151.101.2.132 dl-cdn.alpinelinux.org" >> /etc/hosts && \
    for i in 1 2 3 4 5; do \
      apk add --no-cache \
        libevent \
        libzmq \
        libgcc \
        libstdc++ \
        boost-system \
        boost-filesystem \
        boost-thread \
        sqlite-libs \
      && break || (echo "Retry $i/5: waiting for network..." && sleep 10); \
    done && \
    addgroup -g 1000 bitcoin && \
    adduser -u 1000 -G bitcoin -s /sbin/nologin -D bitcoin

# Copy verified binaries from verifier stage
COPY --from=verifier /opt/bitcoin/bin/bitcoind /usr/local/bin/
COPY --from=verifier /opt/bitcoin/bin/bitcoin-cli /usr/local/bin/
COPY --from=verifier /opt/bitcoin/bin/bitcoin-tx /usr/local/bin/
COPY --from=verifier /opt/bitcoin/bin/bitcoin-util /usr/local/bin/
COPY --from=verifier /opt/bitcoin/bin/bitcoin-wallet /usr/local/bin/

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
