# Bitcoin Core Docker Image

OpenShift/Kubernetes-compatible Bitcoin Core Docker image with automated CI/CD pipeline.

## Features

- **OpenShift Compatible**: Runs as arbitrary UID without requiring `anyuid` SCC
- **Multi-architecture**: Supports amd64 and arm64
- **Verified Binaries**: Downloads from bitcoincore.org with SHA256 verification
- **Automated Builds**: GitLab CI pipeline for automated releases
- **Security Scanning**: Trivy vulnerability scanning

## Quick Start

```bash
# Pull from registry
docker pull git.coldforge.xyz:5050/coldforge/bitcoind:30.0

# Run (mainnet)
docker run -d \
  -v bitcoin-data:/data \
  -p 8333:8333 \
  -p 8332:8332 \
  git.coldforge.xyz:5050/coldforge/bitcoind:30.0

# Run with custom config
docker run -d \
  -v bitcoin-data:/data \
  -e BITCOIN_EXTRA_ARGS="-txindex=1 -rpcallowip=0.0.0.0/0" \
  git.coldforge.xyz:5050/coldforge/bitcoind:30.0
```

## Kubernetes Deployment

```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: bitcoind
spec:
  template:
    spec:
      containers:
      - name: bitcoind
        image: git.coldforge.xyz:5050/coldforge/bitcoind:30.0
        env:
        - name: BITCOIN_EXTRA_ARGS
          value: |
            txindex=1
            rpcbind=0.0.0.0
            rpcallowip=0.0.0.0/0
        volumeMounts:
        - name: data
          mountPath: /data
```

## Environment Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `BITCOIN_DATA` | `/data` | Data directory path |
| `BITCOIN_WALLET` | `/wallet` | Wallet directory path |
| `BITCOIN_EXTRA_ARGS` | - | Additional bitcoind arguments |

## Ports

| Port | Description |
|------|-------------|
| 8332 | RPC (mainnet) |
| 8333 | P2P (mainnet) |
| 18332 | RPC (testnet) |
| 18333 | P2P (testnet) |
| 28332 | ZMQ blocks |
| 28333 | ZMQ transactions |

## CI/CD Pipeline

The GitLab CI pipeline provides:

1. **Automatic Release Detection**: Scheduled job checks for new Bitcoin Core releases
2. **Multi-arch Builds**: Builds for amd64 and arm64 simultaneously
3. **Security Scanning**: Trivy scans for vulnerabilities
4. **Manual Promotion**: Tag images as `stable` after review

### Manual Build

Trigger a pipeline with:
- `BITCOIN_VERSION=30.0` - Build specific version

### Scheduled Builds

Set up a GitLab schedule with:
- `CHECK_NEW_RELEASES=true` - Automatically detect and build new releases

## Building Locally

```bash
# Build for current architecture
docker build \
  --build-arg BITCOIN_VERSION=30.0 \
  -t bitcoind:30.0 \
  .

# Build for specific architecture
docker buildx build \
  --platform linux/amd64 \
  --build-arg BITCOIN_VERSION=30.0 \
  -t bitcoind:30.0 \
  .
```

## Security

The build process includes multiple layers of verification:

1. **GPG Signature Verification**
   - Clones [bitcoin-core/guix.sigs](https://github.com/bitcoin-core/guix.sigs) to get official builder keys
   - Imports all known Bitcoin Core developer keys
   - Verifies `SHA256SUMS.asc` has valid signatures
   - **Requires minimum 3 valid signatures** (configurable via `MIN_SIGNATURES` build arg)
   - Build fails if signature threshold not met

2. **SHA256 Checksum Verification**
   - Verifies downloaded binary matches signed checksum file

3. **Consensus Constants Verification**
   - Clones Bitcoin Core source for the version being built
   - Verifies critical consensus constants are unchanged:
     - **21M hard cap**: `MAX_MONEY = 2,100,000,000,000,000` satoshis
     - **Halving interval**: 210,000 blocks
     - **Initial reward**: 50 BTC
     - **COIN constant**: 100,000,000 satoshis per BTC
     - **Block weight limit**: 4,000,000 weight units
   - Build fails if any consensus constant is missing or modified

4. **Runtime Verification**
   - Runs `bitcoind --version` during build to ensure binary executes

5. **Runtime Security**
   - No root privileges required
   - Supports OpenShift arbitrary UIDs
   - No `chown` operations in entrypoint

## License

Bitcoin Core is released under the MIT license.
