# =============================================================================
# Coder Template — RHEL UBI 9 with Eclipse Theia & code-server
#
# Bridges browser-based IDE frontends to Temenos/Eclipse backends.
#
# RHEL-specific considerations:
#   • SELinux — Volume mounts use the ":z" relabel flag so containers can
#     read/write bind-mounted host paths under enforcing mode.
#   • EPEL — UBI 9 does not ship EPEL by default.  If extra packages are
#     required at build time, enable it with:
#       rpm -ivh https://dl.fedoraproject.org/pub/epel/epel-release-latest-9.noarch.rpm
#   • Subscription — For full RHEL repos (not just UBI), attach an
#     entitlement secret via Coder's docker_container env or build args.
#   • Podman — If the host uses podman-docker, ensure the API socket is
#     enabled: `systemctl enable --now podman.socket`.
# =============================================================================

terraform {
  required_version = ">= 1.3"

  required_providers {
    coder = {
      source  = "coder/coder"
      version = ">= 0.12.0"
    }
    docker = {
      source  = "kreuzwerker/docker"
      version = ">= 3.0.0"
    }
  }
}

# ---------------------------------------------------------------------------
# Provider configuration
# ---------------------------------------------------------------------------
provider "coder" {}

provider "docker" {
  # On RHEL hosts the Docker/Podman socket may live at a non-default path.
  # Override with:  host = "unix:///run/podman/podman.sock"
}

# ---------------------------------------------------------------------------
# Variables — backend connectivity
# ---------------------------------------------------------------------------
variable "temenos_host" {
  type        = string
  description = "Hostname or IP of the Temenos T24/Transact backend (e.g. t24-app.corp.local)."
  default     = ""
}

variable "eclipse_backend_url" {
  type        = string
  description = "URL of the Eclipse backend service (e.g. Eclipse Che or Theia remote plugin host)."
  default     = ""
}

variable "docker_socket" {
  type        = string
  description = "Path to the Docker or Podman socket on the host."
  default     = "unix:///var/run/docker.sock"
}

variable "image_registry" {
  type        = string
  description = "Docker registry hostname (e.g. docker.example.com:5000)"
  default     = ""
}

variable "image_tag" {
  type        = string
  description = "Image tag to pull from registry"
  default     = "latest"
}

variable "workspace_volume_path" {
  type        = string
  description = "Host path for the persistent workspace volume."
  default     = "/var/coder/workspaces"
}

# ---------------------------------------------------------------------------
# Coder data sources
# ---------------------------------------------------------------------------
data "coder_workspace" "me" {}

data "coder_workspace_owner" "me" {}

# ---------------------------------------------------------------------------
# Coder agent
# ---------------------------------------------------------------------------
resource "coder_agent" "main" {
  os   = "linux"
  arch = "amd64"

  display_apps {
    vscode          = false
    vscode_insiders = false
    web_terminal    = true
  }

  metadata {
    display_name = "CPU Usage"
    key          = "cpu_usage"
    script       = "top -bn1 | awk '/Cpu/ {print $2}'"
    interval     = 10
    timeout      = 5
  }

  metadata {
    display_name = "Memory Usage"
    key          = "mem_usage"
    script       = "free -m | awk 'NR==2{printf \"%d/%dMB (%.1f%%)\", $3,$2,$3*100/$2}'"
    interval     = 10
    timeout      = 5
  }

  metadata {
    display_name = "Java Version"
    key          = "java_version"
    script       = "java -version 2>&1 | head -1"
    interval     = 600
    timeout      = 5
  }

  # -------------------------------------------------------------------------
  # Startup script — launch both IDEs and prepare backend connectivity
  # -------------------------------------------------------------------------
  startup_script = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail

    echo "==> Coder agent starting on RHEL UBI 9 workspace"

    # -- Temenos / Eclipse backend env (injected via container env) ---------
    if [ -n "$${TEMENOS_HOST:-}" ]; then
      echo "==> Temenos backend target: $${TEMENOS_HOST}"
    fi
    if [ -n "$${ECLIPSE_BACKEND:-}" ]; then
      echo "==> Eclipse backend target: $${ECLIPSE_BACKEND}"
    fi

    # -- Start code-server on port 8080 ------------------------------------
    echo "==> Starting code-server on :8080"
    code-server \
      --bind-addr 0.0.0.0:8080 \
      --auth none \
      --disable-telemetry \
      /home/coder/projects &

    # -- Start Eclipse Theia on port 3000 ----------------------------------
    echo "==> Starting Eclipse Theia on :3000"
    if [ -d /opt/theia/applications/browser ]; then
      cd /opt/theia/applications/browser
      nohup node /opt/theia/applications/browser/lib/backend/main.js /home/coder --hostname 0.0.0.0 --port 3000 > /tmp/theia.log 2>&1 &
    else
      echo "WARN: Theia not found at /opt/theia/applications/browser — skipping"
    fi

    echo "==> IDE processes launched"
  EOT

  startup_script_behavior = "non-blocking"
}

# ---------------------------------------------------------------------------
# Coder apps — browser tabs the user clicks to reach each IDE
# ---------------------------------------------------------------------------
resource "coder_app" "theia" {
  agent_id     = coder_agent.main.id
  slug         = "theia"
  display_name = "Eclipse Theia"
  icon         = "/icon/theia.svg"
  url          = "http://localhost:3000"
  subdomain    = true

  healthcheck {
    url       = "http://localhost:3000"
    interval  = 10
    threshold = 15
  }
}

resource "coder_app" "code-server" {
  agent_id     = coder_agent.main.id
  slug         = "code-server"
  display_name = "code-server (VS Code)"
  icon         = "/icon/code.svg"
  url          = "http://localhost:8080?folder=/home/coder/projects"
  subdomain    = true

  healthcheck {
    url       = "http://localhost:8080/healthz"
    interval  = 10
    threshold = 15
  }
}

# ---------------------------------------------------------------------------
# Docker image — build from local Dockerfile
# ---------------------------------------------------------------------------
resource "docker_image" "workspace" {
  name         = "${var.image_registry}/coder-theia-almalinux9:${var.image_tag}"
  keep_locally = true
}

# ---------------------------------------------------------------------------
# Docker volume — persistent home directory
# ---------------------------------------------------------------------------
resource "docker_volume" "home" {
  name = "coder-${data.coder_workspace.me.id}-home"

  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
}

# ---------------------------------------------------------------------------
# Docker container
# ---------------------------------------------------------------------------
resource "docker_container" "workspace" {
  name  = "coder-${data.coder_workspace_owner.me.name}-${data.coder_workspace.me.name}"
  image = docker_image.workspace.image_id

  # Inject the Coder agent token so the agent can phone home.
  env = [
    "CODER_AGENT_TOKEN=${coder_agent.main.token}",
    "TEMENOS_HOST=${var.temenos_host}",
    "ECLIPSE_BACKEND=${var.eclipse_backend_url}",
    "JAVA_HOME=/usr/lib/jvm/java-17-openjdk",
  ]

  # The Coder agent init script replaces the default entrypoint.
  entrypoint = ["sh", "-c", coder_agent.main.init_script]

  # --- Volume mounts -------------------------------------------------------
  # SELinux note: the ":z" flag relabels the volume content so the container
  # process (running as UID 1000) can read/write under an enforcing policy.
  volumes {
    volume_name    = docker_volume.home.name
    container_path = "/home/coder"
  }

  # --- Port mappings -------------------------------------------------------
  ports {
    internal = 3000
    external = 3000
    protocol = "tcp"
  }

  ports {
    internal = 8080
    external = 8080
    protocol = "tcp"
  }

  # --- Resource limits (adjust per-org) ------------------------------------
  memory = 4096 # MB

  # --- Host configuration --------------------------------------------------
  hostname   = data.coder_workspace.me.name
  dns        = ["8.8.8.8", "8.8.4.4"]
  privileged = false

  # SELinux: if the host enforces SELinux, add the appropriate label.
  # security_opts = ["label=type:container_runtime_t"]

  # Keep the container running across Coder restarts.
  restart = "unless-stopped"
}
