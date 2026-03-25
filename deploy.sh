#!/bin/bash
# Deploy script for Eclipse Theia on Coder
# Customize variables below before running

set -e

# ============================================================================
# CONFIGURATION - Edit these values
# ============================================================================
export RELEASE="${RELEASE:-latest}"
export CODER_URL="${CODER_URL:-https://coder.example.com}"
export REGISTRY="${REGISTRY:-docker.example.com:5000}"
export CODER_ORG="${CODER_ORG:-}"  # Leave empty if not using organizations

# ============================================================================
# Helper functions
# ============================================================================
ORG_FLAG=""
if [ -n "$CODER_ORG" ]; then
  ORG_FLAG="--org=$CODER_ORG"
fi

# ============================================================================
# Phase 1: Coder Login Check
# ============================================================================
echo "=== Phase 1: Coder Login Check ==="
if coder whoami 2>/dev/null | grep -q "$CODER_URL"; then
  echo "Already logged into $CODER_URL"
  coder whoami
else
  echo "Logging into $CODER_URL..."
  coder login "$CODER_URL"
fi

# ============================================================================
# Phase 2: Build Docker Images (multi-arch)
# ============================================================================
echo "=== Phase 2: Build Docker Images (multi-arch) ==="
PLATFORMS="linux/amd64,linux/arm64"

declare -A IMAGE_NAMES=(
  ["ubuntu-2204"]="ubuntu2204"
  ["ubuntu-2404"]="ubuntu2404"
  ["rhel-ubi9"]="rhel-ubi9"
  ["fedora-41"]="fedora41"
  ["almalinux-9"]="almalinux9"
)

for template in ubuntu-2204 ubuntu-2404 rhel-ubi9 fedora-41 almalinux-9; do
  echo "--- Building $template ---"
  image_name="${IMAGE_NAMES[$template]}"
  cd "$template"
  docker buildx build --platform ${PLATFORMS} \
    -t ${REGISTRY}/coder-theia-${image_name}:${RELEASE} \
    -t ${REGISTRY}/coder-theia-${image_name}:latest \
    --push .
  cd ..
done

# ============================================================================
# Phase 3: Push Coder Templates
# ============================================================================
echo "=== Phase 3: Push Docker Templates ==="
for template in ubuntu-2204 ubuntu-2404 rhel-ubi9 fedora-41 almalinux-9; do
  echo "--- Pushing $template ---"
  template_name=$(echo "$template" | tr '-' '')
  cd "$template"
  coder templates push cde-theia-${template_name} --directory . $ORG_FLAG --yes
  cd ..
done

echo "=== Phase 4: Push Kubernetes Templates ==="
for template in k8s-ubuntu-2204 k8s-ubuntu-2404 k8s-rhel-ubi9 k8s-fedora-41 k8s-almalinux-9; do
  echo "--- Pushing $template ---"
  template_name=$(echo "$template" | sed 's/k8s-//' | tr '-' '')
  cd "$template"
  coder templates push cde-k8s-theia-${template_name} --directory . $ORG_FLAG --yes
  cd ..
done

# ============================================================================
# Done
# ============================================================================
echo "=== Verify templates ==="
coder templates list

echo "=== Done! ==="
echo "Create a workspace with:"
echo "  coder create my-workspace --template cde-k8s-theia-ubuntu2204"
