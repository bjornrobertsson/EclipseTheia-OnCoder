# =============================================================================
# Coder Template – Ubuntu 22.04 with Eclipse Theia & code-server
# Bridges browser-based IDE frontends to Temenos / Eclipse backends.
# =============================================================================

terraform {
  required_version = ">= 1.3.0"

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
# Variables – Backend connectivity
# -----------------------------------------------------------------------------

variable "temenos_host" {
  type        = string
  description = "Hostname or URL of the Temenos T24/Transact backend (e.g. https://t24.example.com)"
  default     = ""
  sensitive   = false
}

variable "eclipse_backend_url" {
  type        = string
  description = "URL of the Eclipse backend service for LSP / debug adapters (e.g. http://eclipse-backend:4040)"
  default     = ""
  sensitive   = false
}

variable "docker_socket" {
  type        = string
  description = "Path to the Docker socket on the host"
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
  description = "Host path for persisting workspace data across rebuilds"
  default     = ""
}

# -----------------------------------------------------------------------------
# Coder data sources
# -----------------------------------------------------------------------------

data "coder_workspace" "me" {}

data "coder_workspace_owner" "me" {}

# -----------------------------------------------------------------------------
# Coder parameters (shown in the Create Workspace UI)
# -----------------------------------------------------------------------------

data "coder_parameter" "cpu" {
  name         = "cpu"
  display_name = "CPU Cores"
  description  = "Number of CPU cores for the workspace container"
  type         = "number"
  default      = "2"
  mutable      = true

  validation {
    min = 1
    max = 8
  }
}

data "coder_parameter" "memory" {
  name         = "memory"
  display_name = "Memory (GB)"
  description  = "Amount of RAM in GB for the workspace container"
  type         = "number"
  default      = "4"
  mutable      = true

  validation {
    min = 1
    max = 16
  }
}

# -----------------------------------------------------------------------------
# Coder Agent
# -----------------------------------------------------------------------------

resource "coder_agent" "main" {
  arch = "amd64"
  os   = "linux"
  dir  = "/home/coder"

  display_apps {
    vscode                 = false
    vscode_insiders        = false
    ssh_helper             = true
    port_forwarding_helper = true
    web_terminal           = true
  }

  metadata {
    display_name = "CPU Usage"
    key          = "cpu_usage"
    script       = "top -bn1 | grep 'Cpu(s)' | awk '{print $2}'"
    interval     = 10
    timeout      = 5
  }

  metadata {
    display_name = "Memory Usage"
    key          = "mem_usage"
    script       = "free -m | awk 'NR==2{printf \"%.1f%%\", $3*100/$2}'"
    interval     = 10
    timeout      = 5
  }

  metadata {
    display_name = "Disk Usage"
    key          = "disk_usage"
    script       = "df -h /home/coder | awk 'NR==2{print $5}'"
    interval     = 60
    timeout      = 5
  }

  startup_script_behavior = "blocking"

  startup_script = <<-SCRIPT
    #!/usr/bin/env bash
    set -euo pipefail

    echo "========================================"
    echo " Coder Workspace – IDE Startup"
    echo " Temenos Host : ${var.temenos_host}"
    echo " Eclipse Backend : ${var.eclipse_backend_url}"
    echo "========================================"

    # ---- Start code-server on port 8080 ----
    echo "[startup] Launching code-server …"
    code-server \
      --bind-addr 0.0.0.0:8080 \
      --auth none \
      --disable-telemetry \
      /home/coder &

    # ---- Start Eclipse Theia on port 3000 ----
    echo "[startup] Launching Eclipse Theia …"
    cd /opt/theia/applications/browser
    nohup node /opt/theia/applications/browser/lib/backend/main.js /home/coder --hostname 0.0.0.0 --port 3000 > /tmp/theia.log 2>&1 &

    echo "[startup] Both IDEs are starting …"

    # Give the services a moment to bind before Coder health-checks them
    sleep 3
    echo "[startup] Ready."
  SCRIPT
}

# -----------------------------------------------------------------------------
# Coder Apps – browser tabs in the Coder dashboard
# -----------------------------------------------------------------------------

resource "coder_app" "theia" {
  agent_id     = coder_agent.main.id
  slug         = "theia"
  display_name = "Eclipse Theia"
  icon         = "/icon/theia.svg"
  url          = "http://localhost:3000"

  healthcheck {
    url       = "http://localhost:3000"
    interval  = 10
    threshold = 6
  }

  subdomain = true
  share     = "owner"
}

resource "coder_app" "code_server" {
  agent_id     = coder_agent.main.id
  slug         = "code-server"
  display_name = "code-server"
  icon         = "/icon/code.svg"
  url          = "http://localhost:8080/?folder=/home/coder"

  healthcheck {
    url       = "http://localhost:8080/healthz"
    interval  = 10
    threshold = 6
  }

  subdomain = true
  share     = "owner"
}

# -----------------------------------------------------------------------------
# Docker Image – built from the Dockerfile in this template directory
# -----------------------------------------------------------------------------

resource "docker_image" "workspace" {
  name         = "${var.image_registry}/coder-theia-ubuntu2204:${var.image_tag}"
  keep_locally = true
}

# -----------------------------------------------------------------------------
# Docker Container
# -----------------------------------------------------------------------------

resource "docker_container" "workspace" {
  name  = "coder-${data.coder_workspace_owner.me.name}-${data.coder_workspace.me.name}"
  image = docker_image.workspace.image_id

  # Inject the Coder agent init script
  command = [
    "sh", "-c",
    coder_agent.main.init_script,
  ]

  # Security
  hostname   = data.coder_workspace.me.name
  dns        = ["1.1.1.1", "8.8.8.8"]
  privileged = false

  # Resource limits
  cpu_shares = data.coder_parameter.cpu.value * 1024
  memory     = data.coder_parameter.memory.value * 1024

  # Environment variables – backend connectivity + Coder agent token
  env = [
    "CODER_AGENT_TOKEN=${coder_agent.main.token}",
    "TEMENOS_HOST=${var.temenos_host}",
    "ECLIPSE_BACKEND=${var.eclipse_backend_url}",
    "CODER_WORKSPACE_NAME=${data.coder_workspace.me.name}",
    "CODER_OWNER_NAME=${data.coder_workspace_owner.me.name}",
  ]

  # Port mappings – Theia and code-server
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

  # Persistent home volume
  volumes {
    container_path = "/home/coder"
    volume_name    = "coder-${data.coder_workspace_owner.me.name}-${data.coder_workspace.me.name}-home"
    read_only      = false
  }

  # Mount Docker socket if needed for inner Docker workflows
  volumes {
    host_path      = "/var/run/docker.sock"
    container_path = "/var/run/docker.sock"
    read_only      = true
  }

  # Labels
  labels {
    label = "coder.workspace.id"
    value = data.coder_workspace.me.id
  }
  labels {
    label = "coder.workspace.name"
    value = data.coder_workspace.me.name
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "com.temenos.backend.bridge"
    value = "true"
  }
  labels {
    label = "org.eclipse.theia.backend"
    value = "true"
  }
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "workspace_url" {
  description = "Primary Coder workspace access URL"
  value       = data.coder_workspace.me.access_url
}

output "theia_url" {
  description = "Eclipse Theia IDE URL"
  value       = "${data.coder_workspace.me.access_url}/apps/theia"
}

output "code_server_url" {
  description = "code-server IDE URL"
  value       = "${data.coder_workspace.me.access_url}/apps/code-server"
}
