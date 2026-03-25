# Eclipse Theia on Coder

Coder workspace templates featuring Eclipse Theia IDE and code-server for browser-based development environments.

## Templates

### Kubernetes Templates (Recommended for EKS/K8s)
- `k8s-ubuntu-2204/` - Ubuntu 22.04 LTS
- `k8s-ubuntu-2404/` - Ubuntu 24.04 LTS
- `k8s-rhel-ubi9/` - RHEL UBI 9
- `k8s-fedora-41/` - Fedora 41
- `k8s-almalinux-9/` - AlmaLinux 9

### Docker Templates (For Docker-based deployments)
- `ubuntu-2204/` - Ubuntu 22.04 LTS
- `ubuntu-2404/` - Ubuntu 24.04 LTS
- `rhel-ubi9/` - RHEL UBI 9
- `fedora-41/` - Fedora 41
- `almalinux-9/` - AlmaLinux 9

## Features

- **Eclipse Theia IDE** on port 3000 - Full-featured browser IDE based on VS Code
- **code-server** on port 8080 - VS Code in the browser
- Pre-configured for Temenos/Eclipse backend connectivity
- Persistent home directory via PVC (Kubernetes) or volume mount (Docker)
- Multi-architecture support (amd64/arm64)

## Prerequisites

### For Kubernetes Templates
- Kubernetes cluster (EKS, GKE, AKS, etc.)
- Container registry accessible from cluster
- Image pull secret configured
- Storage class for PVCs (e.g., `gp2-immediate` for AWS)

### For Docker Templates
- Docker daemon accessible from Coder
- Container registry

## Configuration

### Required Variables

| Variable | Description |
|----------|-------------|
| `image_registry` | Docker registry hostname (e.g., `docker.example.com:5000`) |
| `image_pull_secret` | (K8s only) Name of the image pull secret |
| `namespace_prefix` | (K8s only) Namespace prefix (workspace runs in `{prefix}-{username}`) |

### Optional Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `image_tag` | Image tag to pull | `latest` |
| `cpu` | CPU cores | `2` |
| `memory` | Memory in GB | `4` |
| `temenos_host` | Temenos backend URL | `""` |
| `eclipse_backend_url` | Eclipse backend URL | `""` |

## Deployment

### 1. Build and Push Docker Images

```bash
# Set your registry
export REGISTRY="your-registry.example.com:5000"

# Build and push (example for Ubuntu 22.04)
cd ubuntu-2204
docker buildx build --platform linux/amd64,linux/arm64 \
  -t ${REGISTRY}/coder-theia-ubuntu2204:latest \
  --push .
```

### 2. Push Coder Templates

```bash
# Login to Coder
coder login https://your-coder-instance.example.com

# Push template (example for K8s Ubuntu 22.04)
cd k8s-ubuntu-2204
coder templates push cde-k8s-theia-ubuntu2204 --directory . --yes
```

### 3. Create Workspace

```bash
coder create my-workspace --template cde-k8s-theia-ubuntu2204
```

## Architecture

The templates use a multi-stage Docker build:
1. **Stage 1**: Pull official Eclipse Theia IDE from `ghcr.io/eclipse-theia/theia-ide/theia-ide:latest`
2. **Stage 2**: Build final image with base OS, code-server, and Theia components

## Troubleshooting

### Logs
- Theia logs: `/tmp/theia.log`
- code-server logs: `/tmp/code-server.log`

### Common Issues

**PVC not binding**: Ensure storage class exists and has `volumeBindingMode: Immediate`

**Image pull errors**: Verify image pull secret is correctly configured in the namespace

**Permission denied**: The startup script runs `sudo chown` to fix permissions after PVC mount

## License

MIT
