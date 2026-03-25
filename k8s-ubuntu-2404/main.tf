# =============================================================================
# Coder Template – Ubuntu 24.04 with Eclipse Theia & code-server (Kubernetes)
# Bridges browser-based IDE frontends to Temenos / Eclipse backends.
# =============================================================================

terraform {
  required_version = ">= 1.3.0"

  required_providers {
    coder = {
      source  = "coder/coder"
      version = ">= 0.12.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.20.0"
    }
  }
}

provider "coder" {}

provider "kubernetes" {
  # Uses in-cluster config when running on EKS
}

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

variable "namespace_prefix" {
  type        = string
  description = "Prefix for Kubernetes namespace (namespace = prefix-owner)"
  default     = "coder"
}

locals {
  namespace = "${var.namespace_prefix}-${data.coder_workspace_owner.me.name}"
}

variable "image_tag" {
  type        = string
  description = "Image tag to pull from registry"
  default     = "latest"
}

variable "image_registry" {
  type        = string
  description = "Container image registry"
  default     = ""  # Set to your registry hostname
}

variable "image_pull_secret" {
  type        = string
  description = "Kubernetes secret for pulling images"
  default     = ""  # Set to your image pull secret name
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
  description  = "Number of CPU cores for the workspace pod"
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
  description  = "Amount of RAM in GB for the workspace pod"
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

    # ---- Ensure home directory structure exists (PVC mount may overwrite) ----
    sudo mkdir -p /home/coder/.config/code-server /home/coder/.cache /home/coder/.theia/plugins
    sudo chown -R coder:coder /home/coder

    # ---- Configure code-server (disable auth - Coder handles auth) ----
    cat > /home/coder/.config/code-server/config.yaml <<EOF
    bind-addr: 0.0.0.0:8080
    auth: none
    cert: false
EOF

    # ---- Start code-server on port 8080 ----
    echo "[startup] Launching code-server …"
    nohup code-server \
      --bind-addr 0.0.0.0:8080 \
      --auth none \
      --disable-telemetry \
      /home/coder > /tmp/code-server.log 2>&1 &

    # ---- Start Eclipse Theia on port 3000 ----
    echo "[startup] Launching Eclipse Theia …"
    cd /opt/theia/applications/browser
    nohup node /opt/theia/applications/browser/lib/backend/main.js /home/coder --hostname 0.0.0.0 --port 3000 > /tmp/theia.log 2>&1 &

    echo "[startup] Both IDEs starting …"
    sleep 2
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
# Kubernetes PVC – persistent home directory
# -----------------------------------------------------------------------------

resource "kubernetes_persistent_volume_claim_v1" "home" {
  metadata {
    name      = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}-home"
    namespace = local.namespace
    labels = {
      "coder.workspace.id"   = data.coder_workspace.me.id
      "coder.workspace.name" = data.coder_workspace.me.name
      "coder.owner"          = data.coder_workspace_owner.me.name
    }
  }

  wait_until_bound = false

  spec {
    access_modes       = ["ReadWriteOnce"]
    storage_class_name = "gp2-immediate"
    resources {
      requests = {
        storage = "10Gi"
      }
    }
  }
}

# -----------------------------------------------------------------------------
# Kubernetes Pod
# -----------------------------------------------------------------------------

resource "kubernetes_pod_v1" "workspace" {
  count = data.coder_workspace.me.start_count

  metadata {
    name      = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"
    namespace = local.namespace
    labels = {
      "coder.workspace.id"          = data.coder_workspace.me.id
      "coder.workspace.name"        = data.coder_workspace.me.name
      "coder.owner"                 = data.coder_workspace_owner.me.name
      "com.temenos.backend.bridge"  = "true"
      "org.eclipse.theia.backend"   = "true"
    }
  }

  spec {
    image_pull_secrets {
      name = var.image_pull_secret
    }

    container {
      name  = "workspace"
      image = "${var.image_registry}/coder-theia-ubuntu2404:${var.image_tag}"

      command = ["sh", "-c", coder_agent.main.init_script]

      security_context {
        run_as_user = 1000
      }

      env {
        name  = "CODER_AGENT_TOKEN"
        value = coder_agent.main.token
      }

      env {
        name  = "TEMENOS_HOST"
        value = var.temenos_host
      }

      env {
        name  = "ECLIPSE_BACKEND"
        value = var.eclipse_backend_url
      }

      env {
        name  = "CODER_WORKSPACE_NAME"
        value = data.coder_workspace.me.name
      }

      env {
        name  = "CODER_OWNER_NAME"
        value = data.coder_workspace_owner.me.name
      }

      resources {
        requests = {
          cpu    = "500m"
          memory = "${data.coder_parameter.memory.value}Gi"
        }
        limits = {
          cpu    = "${data.coder_parameter.cpu.value}"
          memory = "${data.coder_parameter.memory.value}Gi"
        }
      }

      volume_mount {
        name       = "home"
        mount_path = "/home/coder"
      }
    }

    volume {
      name = "home"
      persistent_volume_claim {
        claim_name = kubernetes_persistent_volume_claim_v1.home.metadata[0].name
      }
    }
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
