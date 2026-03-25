# =============================================================================
# Coder Workspace – Ubuntu 24.04
# Eclipse Theia IDE + code-server for Temenos / Eclipse backend connectivity.
# Uses official Eclipse Theia IDE Docker image as base for Theia components.
# =============================================================================

# Stage 1: Get Theia from official Eclipse image
FROM ghcr.io/eclipse-theia/theia-ide/theia-ide:latest AS theia-source

# Stage 2: Build final workspace image
FROM ubuntu:24.04

LABEL maintainer="platform-team"
LABEL org.opencontainers.image.title="coder-ubuntu-2404-theia-codeserver"
LABEL org.opencontainers.image.description="Ubuntu 24.04 workspace with Eclipse Theia and code-server for Temenos/Eclipse backends"
LABEL com.coder.workspace="true"
LABEL com.temenos.backend.compatible="true"
LABEL org.eclipse.theia.version="latest"
LABEL com.coder.ide.theia.port="3000"
LABEL com.coder.ide.code-server.port="8080"

# -- Avoid interactive prompts during build --------------------------------
ENV DEBIAN_FRONTEND=noninteractive

# -- Core system packages ---------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        wget \
        git \
        build-essential \
        python3 \
        python3-pip \
        python3-venv \
        openjdk-21-jdk \
        sudo \
        locales \
        lsb-release \
        gnupg \
        openssh-client \
        jq \
        unzip \
        xz-utils \
        libsecret-1-0 \
        libx11-dev \
        libxkbfile-dev \
        pkg-config \
    && locale-gen en_US.UTF-8 \
    && rm -rf /var/lib/apt/lists/*

ENV LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8 \
    JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64 \
    THEIA_DEFAULT_PLUGINS=local-dir:/home/coder/.theia/plugins

# -- Node.js 22.x (required for Theia) --------------------------------------
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
    && apt-get install -y nodejs \
    && npm install -g yarn \
    && rm -rf /var/lib/apt/lists/*

# -- Non-root "coder" user -------------------------------------------------
# Delete existing UID 1000 user if present (ubuntu user on arm64), then create coder
RUN if getent passwd 1000 >/dev/null; then userdel -r $(getent passwd 1000 | cut -d: -f1) 2>/dev/null || true; fi \
    && useradd -m -s /bin/bash -u 1000 coder \
    && echo "coder ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/coder \
    && chmod 0440 /etc/sudoers.d/coder

# -- Copy Theia from official image -----------------------------------------
# Copy to /opt/theia (not /home/theia to avoid user conflicts)
COPY --from=theia-source /home/theia /opt/theia
RUN chown -R coder:coder /opt/theia

# -- code-server (latest stable) -------------------------------------------
RUN curl -fsSL https://code-server.dev/install.sh | sh -s -- --method=standalone --prefix=/usr/local \
    && mkdir -p /home/coder/.config/code-server \
    && chown -R coder:coder /home/coder/.config

# code-server config – disable auth (Coder proxy handles auth)
RUN cat > /home/coder/.config/code-server/config.yaml <<'EOF'
bind-addr: 0.0.0.0:8080
auth: none
cert: false
EOF

RUN chown -R coder:coder /home/coder/.config

# -- Workspace directories --------------------------------------------------
RUN mkdir -p /home/coder/workspace /home/coder/.theia/plugins && chown -R coder:coder /home/coder

# -- Expose IDE ports -------------------------------------------------------
EXPOSE 3000 8080

# -- Default runtime --------------------------------------------------------
USER coder
WORKDIR /home/coder
ENV SHELL=/bin/bash

# Entry is controlled by the Coder agent startup_script; fallback to bash.
CMD ["bash"]
