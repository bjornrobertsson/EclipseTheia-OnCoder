# =============================================================================
# Coder Template – Ubuntu 24.04
# Eclipse Theia (port 3000) + code-server (port 8080)
# Temenos / Eclipse backend connectivity
# =============================================================================

terraform {
  required_version = ">= 1.0"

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

provider "coder" {}

provider "docker" {}

# -----------------------------------------------------------------------------
# Variables – backend connectivity
# -----------------------------------------------------------------------------

variable "temenos_host" {
  type        = string
  description = "Hostname or IP of the Temenos T24/Transact backend server."
  default     = ""
}

variable "eclipse_backend_url" {
  type        = string
  description = "URL of the Eclipse backend service (e.g. language server, debug adapter)."
  default     = ""
}

variable "docker_socket" {
  type        = string
  description = "Path to the Docker socket on the Coder host."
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
  description = "Host path used for persistent workspace storage."
  default     = ""
}

# -----------------------------------------------------------------------------
# Coder data sources
# -----------------------------------------------------------------------------

data "coder_workspace" "me" {}

data "coder_workspace_owner" "me" {}

# -----------------------------------------------------------------------------
# Coder agent
# -----------------------------------------------------------------------------

resource "coder_agent" "main" {
  os   = "linux"
  arch = "amd64"
  dir  = "/home/coder/workspace"

  display_apps {
    vscode                 = false
    vscode_insiders        = false
    web_terminal           = true
    ssh_helper             = true
    port_forwarding_helper = true
  }

  metadata {
    display_name = "CPU Usage"
    key          = "cpu_usage"
    script       = "top -bn1 | awk '/Cpu/ {print $2+$4 \"%\"}'"
    interval     = 10
    timeout      = 5
  }

  metadata {
    display_name = "Memory Usage"
    key          = "mem_usage"
    script       = "free -m | awk '/Mem/ {printf \"%.1f%%\", $3/$2*100}'"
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

  startup_script = <<-STARTUP
    #!/bin/bash
    set -euo pipefail

    echo "==> Starting Coder workspace IDEs …"

    # ── Eclipse Theia on port 3000 ──────────────────────────────────────────
    echo "Starting Eclipse Theia on port 3000 …"
    cd /opt/theia/applications/browser
    nohup node /opt/theia/applications/browser/lib/backend/main.js /home/coder --hostname 0.0.0.0 --port 3000 > /tmp/theia.log 2>&1 &
    THEIA_PID=$!
    echo "Theia PID: $THEIA_PID"

    # ── code-server on port 8080 ────────────────────────────────────────────
    echo "Starting code-server on port 8080 …"
    nohup code-server \
        --bind-addr 127.0.0.1:8080 \
        --auth none \
        --disable-telemetry \
        /home/coder/workspace \
        > /tmp/code-server.log 2>&1 &
    CODESERVER_PID=$!
    echo "code-server PID: $CODESERVER_PID"

    # ── Wait briefly and verify both processes are alive ────────────────────
    sleep 2
    kill -0 "$THEIA_PID"      2>/dev/null && echo "Theia is running."      || echo "WARNING: Theia failed to start – check /tmp/theia.log"
    kill -0 "$CODESERVER_PID" 2>/dev/null && echo "code-server is running." || echo "WARNING: code-server failed to start – check /tmp/code-server.log"

    echo "==> Workspace IDEs started."
  STARTUP

  startup_script_behavior = "blocking"

  env = {
    TEMENOS_HOST     = var.temenos_host
    ECLIPSE_BACKEND  = var.eclipse_backend_url
    JAVA_HOME        = "/usr/lib/jvm/java-21-openjdk-amd64"
    GIT_AUTHOR_NAME  = data.coder_workspace_owner.me.name
    GIT_AUTHOR_EMAIL = data.coder_workspace_owner.me.email
  }
}

# -----------------------------------------------------------------------------
# Coder apps – browser IDE links
# -----------------------------------------------------------------------------

resource "coder_app" "theia" {
  agent_id     = coder_agent.main.id
  slug         = "theia"
  display_name = "Eclipse Theia"
  icon         = "/icon/theia.svg"
  url          = "http://127.0.0.1:3000"
  subdomain    = true
  share        = "owner"

  healthcheck {
    url       = "http://127.0.0.1:3000"
    interval  = 10
    threshold = 15
  }
}

resource "coder_app" "code-server" {
  agent_id     = coder_agent.main.id
  slug         = "code-server"
  display_name = "code-server (VS Code)"
  icon         = "/icon/code.svg"
  url          = "http://127.0.0.1:8080?folder=/home/coder/workspace"
  subdomain    = true
  share        = "owner"

  healthcheck {
    url       = "http://127.0.0.1:8080/healthz"
    interval  = 10
    threshold = 15
  }
}

# -----------------------------------------------------------------------------
# Docker image – build from local Dockerfile
# -----------------------------------------------------------------------------

resource "docker_image" "workspace" {
  name         = "${var.image_registry}/coder-theia-ubuntu2404:${var.image_tag}"
  keep_locally = true
}

# -----------------------------------------------------------------------------
# Docker container – the running workspace
# -----------------------------------------------------------------------------

resource "docker_container" "workspace" {
  name  = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"
  image = docker_image.workspace.image_id

  # Coder manages the lifecycle
  count   = data.coder_workspace.me.start_count
  command = ["sh", "-c", replace(coder_agent.main.init_script, "/\r\n/", "\n")]

  env = [
    "CODER_AGENT_TOKEN=${coder_agent.main.token}",
    "TEMENOS_HOST=${var.temenos_host}",
    "ECLIPSE_BACKEND=${var.eclipse_backend_url}",
    "JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64",
  ]

  # Run as non-root coder user (UID 1000)
  user = "1000:1000"

  hostname   = data.coder_workspace.me.name
  dns        = ["1.1.1.1", "8.8.8.8"]
  domainname = data.coder_workspace.me.name

  # -- Port mappings (also reachable via Coder proxy) ----------------------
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

  # -- Persistent home volume ----------------------------------------------
  volumes {
    host_path      = var.workspace_volume_path != "" ? var.workspace_volume_path : "/tmp/coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"
    container_path = "/home/coder/workspace"
    read_only      = false
  }

  # -- Resource limits (adjust for your cluster) ---------------------------
  memory = 4096
  cpu_shares = 2048

  # -- Keep container alive ------------------------------------------------
  restart  = "unless-stopped"
  must_run = true
}
