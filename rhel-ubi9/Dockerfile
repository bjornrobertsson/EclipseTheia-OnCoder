# =============================================================================
# Coder Workspace Template — RHEL UBI 9
# Eclipse Theia IDE + code-server for Temenos / Eclipse backend connectivity.
# Uses official Eclipse Theia IDE Docker image as base for Theia components.
# =============================================================================
# SELinux Considerations:
#   - When running on an SELinux-enforcing host the container runtime must
#     label bind-mounts correctly.  Use the `:z` or `:Z` suffix on Docker
#     volume mounts (handled in main.tf).
#   - If the host uses podman with SELinux, ensure container-selinux policies
#     are installed (`dnf install container-selinux`).
#   - The non-root UID chosen here (1000) must be allowed by the host's
#     SELinux user mapping; on OpenShift, use arbitrary-uid-compatible images.
# =============================================================================

# Stage 1: Get Theia from official Eclipse image
FROM ghcr.io/eclipse-theia/theia-ide/theia-ide:latest AS theia-source

# Stage 2: Build final workspace image
FROM registry.access.redhat.com/ubi9/ubi:latest

LABEL maintainer="platform-engineering" \
      description="RHEL UBI 9 Coder workspace with Eclipse Theia and code-server" \
      io.coder.workspace="true" \
      io.temenos.backend.bridge="true" \
      io.eclipse.backend.bridge="true" \
      io.temenos.connectivity="t24-jboss,transact-api" \
      io.eclipse.backend.type="theia-che-bridge"

# ---------------------------------------------------------------------------
# 1. System packages
# ---------------------------------------------------------------------------
RUN dnf -y update && \
    dnf -y install --allowerasing \
        curl \
        wget \
        git \
        gcc \
        gcc-c++ \
        make \
        python3 \
        python3-pip \
        java-17-openjdk-devel \
        procps-ng \
        net-tools \
        openssh-clients \
        jq \
        findutils \
        tar \
        gzip \
        which \
        shadow-utils \
        sudo && \
    dnf clean all && \
    rm -rf /var/cache/dnf

# ---------------------------------------------------------------------------
# 2. Node.js 22.x (required for Theia)
# ---------------------------------------------------------------------------
RUN curl -fsSL https://rpm.nodesource.com/setup_22.x | bash - && \
    dnf -y install nodejs && \
    npm install -g yarn && \
    dnf clean all

# Set JAVA_HOME so Temenos/Eclipse backend tools can locate the JDK
ENV JAVA_HOME="/usr/lib/jvm/java-17-openjdk" \
    PATH="/usr/lib/jvm/java-17-openjdk/bin:${PATH}" \
    THEIA_DEFAULT_PLUGINS="local-dir:/home/coder/.theia/plugins"

# ---------------------------------------------------------------------------
# 3. Non-root user
# ---------------------------------------------------------------------------
RUN useradd -m -s /bin/bash -u 1000 coder && \
    echo "coder ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/coder && \
    chmod 0440 /etc/sudoers.d/coder

# ---------------------------------------------------------------------------
# 4. Copy Theia from official image
# ---------------------------------------------------------------------------
COPY --from=theia-source /home/theia /opt/theia
RUN chown -R coder:coder /opt/theia

# ---------------------------------------------------------------------------
# 5. Install code-server (latest stable)
# ---------------------------------------------------------------------------
RUN curl -fsSL https://code-server.dev/install.sh | sh -s -- --method=standalone --prefix=/usr/local && \
    mkdir -p /home/coder/.config/code-server && \
    chown -R coder:coder /home/coder/.config

# code-server config — disable auth (Coder proxy handles authentication)
RUN cat <<'CSCONF' > /home/coder/.config/code-server/config.yaml
bind-addr: 0.0.0.0:8080
auth: none
cert: false
CSCONF
RUN chown coder:coder /home/coder/.config/code-server/config.yaml

# ---------------------------------------------------------------------------
# 6. Coder agent dependencies
# ---------------------------------------------------------------------------
RUN dnf -y install \
        libstdc++ \
        zlib \
        openssl && \
    dnf clean all

# Create workspace directories
RUN mkdir -p /home/coder/projects /home/coder/.theia/plugins && chown -R coder:coder /home/coder

# ---------------------------------------------------------------------------
# 7. Ports & runtime
# ---------------------------------------------------------------------------
EXPOSE 3000 8080

# Environment hints for Temenos/Eclipse backend connectivity
ENV TEMENOS_HOST="" \
    ECLIPSE_BACKEND="" \
    THEIA_WEBVIEW_EXTERNAL_ENDPOINT="{{hostname}}"

USER coder
WORKDIR /home/coder

# Default entrypoint — the Coder agent replaces this at runtime.
CMD ["sleep", "infinity"]
