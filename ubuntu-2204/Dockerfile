# =============================================================================
# Coder Workspace Template – Ubuntu 22.04
# Eclipse Theia IDE + code-server for Temenos / Eclipse backend connectivity.
# Uses official Eclipse Theia IDE Docker image as base for Theia components.
# =============================================================================

# Stage 1: Get Theia from official Eclipse image
FROM ghcr.io/eclipse-theia/theia-ide/theia-ide:latest AS theia-source

# Stage 2: Build final workspace image
FROM ubuntu:22.04

# ---- Metadata / Labels -----------------------------------------------------
LABEL maintainer="platform-team"
LABEL org.opencontainers.image.title="coder-ubuntu-2204-theia-codeserver"
LABEL org.opencontainers.image.description="Ubuntu 22.04 workspace with Eclipse Theia and code-server for Temenos/Eclipse backend connectivity"
LABEL com.coder.workspace="true"
LABEL com.temenos.backend.bridge="true"
LABEL org.eclipse.theia.backend="true"
LABEL com.temenos.connectivity.version="1.0"

# ---- Environment ------------------------------------------------------------
ENV DEBIAN_FRONTEND=noninteractive \
    LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    HOME=/home/coder \
    THEIA_DEFAULT_PLUGINS=local-dir:/home/coder/.theia/plugins

# ---- Base packages ----------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        wget \
        git \
        build-essential \
        python3 \
        python3-pip \
        openjdk-17-jdk \
        sudo \
        locales \
        lsb-release \
        gnupg2 \
        apt-transport-https \
        software-properties-common \
        unzip \
        jq \
        libsecret-1-dev \
        libsecret-1-0 \
        pkg-config \
        dbus-x11 \
    && locale-gen en_US.UTF-8 \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# ---- Node.js 22.x (required for Theia) --------------------------------------
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
    && apt-get install -y nodejs \
    && npm install -g yarn \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# ---- Non-root user "coder" -------------------------------------------------
RUN useradd -m -s /bin/bash -u 1000 coder \
    && echo "coder ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/coder \
    && chmod 0440 /etc/sudoers.d/coder

# ---- Copy Theia from official image -----------------------------------------
COPY --from=theia-source /home/theia /opt/theia
RUN chown -R coder:coder /opt/theia

# ---- code-server (latest stable) -------------------------------------------
RUN curl -fsSL https://code-server.dev/install.sh | sh -s -- \
    && mkdir -p /home/coder/.config/code-server \
    && chown -R coder:coder /home/coder/.config

COPY <<'CSCFG' /home/coder/.config/code-server/config.yaml
bind-addr: 0.0.0.0:8080
auth: none
cert: false
CSCFG

# ---- Ensure home directory structure -----------------------------------------
RUN mkdir -p /home/coder/.config /home/coder/.cache /home/coder/.local /home/coder/.theia/plugins \
    && chown -R coder:coder /home/coder

# ---- Coder agent dependencies -----------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        libc6 \
        libstdc++6 \
        libssl3 \
        zlib1g \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# ---- Workspace helpers / startup script -------------------------------------
COPY <<'ENTRYPOINT_SCRIPT' /usr/local/bin/start-ides.sh
#!/usr/bin/env bash
set -euo pipefail

echo "==> Starting code-server on :8080 …"
code-server --bind-addr 0.0.0.0:8080 --auth none --disable-telemetry &

echo "==> Starting Eclipse Theia on :3000 …"
cd /opt/theia/applications/browser
node /opt/theia/applications/browser/lib/backend/main.js /home/coder --hostname 0.0.0.0 --port 3000 &

echo "==> Both IDEs launched. Waiting for child processes …"
wait
ENTRYPOINT_SCRIPT

RUN chmod +x /usr/local/bin/start-ides.sh

# ---- Final adjustments ------------------------------------------------------
RUN mkdir -p /home/coder/workspace && chown -R coder:coder /home/coder

EXPOSE 3000 8080

USER coder
WORKDIR /home/coder
