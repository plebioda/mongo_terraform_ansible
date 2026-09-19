# Create a Docker container for the Grafana renderer
data "docker_registry_image" "renderer" {
  name = var.renderer_image
}

resource "docker_image" "renderer" {
  name = data.docker_registry_image.renderer.name
  # Keyed on the tag, not the live registry digest - see docker_image.client
  # in modules/pmm_bare_client for why: a digest read at plan time can look
  # "changed" with nothing really different, which combined with
  # replace_triggered_by would recreate the container on every apply.
  pull_triggers = [var.renderer_image]
  keep_locally  = true
}

resource "docker_container" "renderer" {
  name         = "${var.pmm_host}-${var.renderer_tag}"
  hostname     = "${var.pmm_host}-${var.renderer_tag}"
  image        = docker_image.renderer.image_id
  env          = ["IGNORE_HTTPS_ERRORS=true"]
  network_mode = "bridge"
  networks_advanced {
    name = var.network_name
  }
  wait    = true
  restart = "on-failure"

  lifecycle {
    replace_triggered_by = [docker_image.renderer]
  }
}

data "docker_registry_image" "watchtower" {
  name = var.watchtower_image
}

resource "docker_image" "watchtower" {
  name          = data.docker_registry_image.watchtower.name
  platform      = "linux/amd64"
  pull_triggers = [var.watchtower_image]
  keep_locally  = true
}

# Create a Docker container for Watchtower
resource "docker_container" "watchtower" {
  name     = "${var.pmm_host}-${var.watchtower_tag}"
  hostname = "${var.pmm_host}-${var.watchtower_tag}"
  image    = docker_image.watchtower.image_id
  env      = ["WATCHTOWER_HTTP_API_TOKEN=${var.watchtower_token}", "WATCHTOWER_HTTP_API_UPDATE=1"]
  mounts {
    target = var.docker_socket
    source = var.docker_socket
    type   = "bind"
  }
  network_mode = "bridge"
  networks_advanced {
    name = var.network_name
  }
  wait    = true
  restart = "on-failure"

  lifecycle {
    replace_triggered_by = [docker_image.watchtower]
  }
}

# Create a Docker volume for PMM Server data
resource "docker_volume" "pmm_volume" {
  name = "${var.pmm_host}-data"
}

data "docker_registry_image" "pmm" {
  name = var.pmm_server_image
}

resource "docker_image" "pmm" {
  name          = data.docker_registry_image.pmm.name
  platform      = "linux/amd64"
  pull_triggers = [var.pmm_server_image]
  keep_locally  = true
}

locals {
  # Extract version tag, e.g., "2.38.1" from "percona/pmm-server:2.38.1"
  image_parts = split(":", var.pmm_server_image)
  image_tag   = length(local.image_parts) > 1 ? local.image_parts[length(local.image_parts) - 1] : "latest"

  is_v2 = startswith(local.image_tag, "2")

  readiness_path = local.is_v2 ? "/graph/login" : "/v1/readyz"

  test_cmd = [
    "CMD",
    "curl",
    "-k",
    "-f",
    "https://${var.pmm_host}:${var.pmm_port}${local.readiness_path}"
  ]
}

# Create a Docker container for the PMM server
resource "docker_container" "pmm" {
  name       = var.pmm_host
  hostname   = var.pmm_host
  domainname = var.domain_name
  depends_on = [
    docker_container.renderer
  ]
  image = docker_image.pmm.image_id
  env = concat(
    ["PMM_ENABLE_ACCESS_CONTROL=${var.pmm_access_control}", "GF_RENDERING_SERVER_URL=http://${docker_container.renderer.name}:${var.renderer_port}/render", "GF_RENDERING_CALLBACK_URL=https://${var.pmm_host}:${var.pmm_port}/graph/", "PMM_WATCHTOWER_HOST=http://${docker_container.watchtower.name}:${var.watchtower_port}", "PMM_WATCHTOWER_TOKEN=${var.watchtower_token}"],
    var.enable_sep ? [
      "PMM_ENABLE_SEP=1",
      "PMM_SEP_ADDRESS=${var.pmm_host}-${var.sep_tag}:${var.sep_port}",
      "PMM_ENABLE_NOMAD=1",                 # SEP task execution runs through PMM's embedded Nomad...
      "PMM_PUBLIC_ADDRESS=${var.pmm_host}", # ...which refuses to start without a public address
      # Wires pmm-managed's own OpenManager probe/bootstrap client (distinct
      # from PMM_SEP_ADDRESS above, which only points PMM's nginx proxy at
      # the side-car) - see the comment above local.sep_token_path.
      "PMM_SEP_URL=http://${var.pmm_host}-${var.sep_tag}:${var.sep_port}",
      "PMM_SEP_TOKEN=${local.sep_token}",
    ] : []
  )
  mounts {
    type   = "volume"
    target = "/srv"
    source = docker_volume.pmm_volume.name
  }
  dynamic "mounts" {
    for_each = var.enable_sep ? [1] : []
    content {
      type   = "volume"
      target = "/srv/sep"
      source = docker_volume.pmm_sep[0].name
    }
  }
  network_mode = "bridge"
  networks_advanced {
    name = var.network_name
    # SEP's baked settings profile hardcodes DATABASE.HOST to the literal
    # name "pmm-server" (see SEP/sidecar/settings.yaml) - it is not aware of
    # var.pmm_host, so the alias is what lets the side-car's Postgres
    # connection resolve regardless of what this container is actually
    # named/prefixed.
    aliases = var.enable_sep ? ["pmm-server"] : []
  }
  ports {
    internal = var.pmm_port
    external = var.pmm_external_port
    ip       = var.bind_to_localhost ? "127.0.0.1" : "0.0.0.0"
  }
  healthcheck {
    test         = local.test_cmd
    interval     = "10s"
    timeout      = "10s"
    retries      = 5
    start_period = "30s"
  }
  wait    = true
  restart = "on-failure"

  lifecycle {
    replace_triggered_by = [docker_image.pmm]
  }
}

resource "null_resource" "change_pmm_admin_password" {
  depends_on = [
    docker_container.pmm
  ]

  provisioner "local-exec" {
    command = <<-EOT
      docker exec -t ${var.pmm_host} bash -c  "grafana cli --homepath /usr/share/grafana --config=/etc/grafana/grafana.ini admin reset-admin-password ${var.pmm_server_pwd}"
    EOT
  }
}

##########################
# SEP + OpenManager
##########################
#
# The side-car and PMM's own PMM_ENABLE_SEP/PMM_ENABLE_NOMAD env pairing
# follow SEP/sidecar/pmm-fb/compose.yaml's shipped topology - see that
# file's own header comment for why the pieces are wired the way they are.
#
# PMM_SEP_TOKEN is the one piece that cannot be known at first apply: it
# must equal SEP's own derived SEP_INTERNAL_TOKEN (HMAC-SHA256 of the
# SECRET_KEY PMM mints on its own first boot into the shared pmm-sep volume,
# label b"sep-internal-token" - see SEP's Settings.derive_internal_token),
# and that key does not exist until the pmm container has already started
# once. So the pmm container's env below reads local.sep_token_path off
# disk directly (fileexists()/file() are evaluated fresh from disk on
# every plan - no Terraform-managed resource needed for the file itself):
# the "@pmm-sep-token" placeholder on a first apply, since the file does
# not exist yet. null_resource.derive_sep_token computes the real value
# from the sep-sidecar's own minted key and writes it there, and a SECOND
# `terraform apply` picks up the changed file content and recreates just
# the pmm container with the correct token (docker_container's env forces
# a replacement the same way an image change does - no explicit
# replace_triggered_by needed). Confirmed the hard way while building
# harness/full-stack/start.sh (the docker-compose equivalent of this same
# derivation): skipping this leaves every OpenManager RPC failing 401,
# which PMM's Settings page reports as "the OpenManager Inventory app is
# not available in SEP" - a misleading message for a wrong bearer token.

locals {
  sep_token_path = "${path.module}/.sep-token-${var.pmm_host}"
  sep_token      = var.enable_sep && fileexists(local.sep_token_path) ? trimspace(file(local.sep_token_path)) : "@pmm-sep-token"
}

resource "docker_volume" "pmm_sep" {
  count = var.enable_sep ? 1 : 0
  name  = "${var.pmm_host}-sep"
}

data "docker_registry_image" "sep" {
  count = var.enable_sep ? 1 : 0
  name  = var.sep_image
}

resource "docker_image" "sep" {
  count         = var.enable_sep ? 1 : 0
  name          = data.docker_registry_image.sep[0].name
  pull_triggers = [var.sep_image]
  keep_locally  = true
}

resource "docker_container" "sep" {
  count = var.enable_sep ? 1 : 0
  name  = "${var.pmm_host}-${var.sep_tag}"
  # The image runs as uid/gid 1001; PMM writes its secret files 0640 group 0
  # under a setgid directory, so group 0 membership is what makes them
  # readable.
  group_add = ["0"]
  depends_on = [
    docker_container.pmm
  ]
  image = docker_image.sep[0].image_id
  env = [
    "SECRETS_DIR=/run/secrets/sep",
    "SEP_NOMAD_ENDPOINT=https://${var.pmm_server_user}:${var.pmm_server_pwd}@${var.pmm_host}:${var.pmm_port}/nomad",
    "BASE_URL=http://${var.pmm_host}-${var.sep_tag}:${var.sep_port}/sep",
    # How often SEP's PMMSyncer pulls PMM's node/service inventory into SEP.
    # INVENTORY_SYNC_INTERVAL is read once at startup, not runtime-overridable
    # via SEP's own settings API, so this has to be an env var.
    "TASKS__INVENTORY_SYNC_INTERVAL__EVERY=${var.sep_inventory_sync_minutes}",
    "TASKS__INVENTORY_SYNC_INTERVAL__PERIOD=minutes",
  ]
  mounts {
    type      = "volume"
    target    = "/run/secrets/sep"
    source    = docker_volume.pmm_sep[0].name
    read_only = true
  }
  dynamic "ports" {
    for_each = [9000, 9001, 9002] # sep, inventory, tasks APIs
    content {
      internal = ports.value
      external = ports.value
      ip       = var.bind_to_localhost ? "127.0.0.1" : "0.0.0.0"
    }
  }
  network_mode = "bridge"
  networks_advanced {
    name = var.network_name
  }
  # No healthcheck block here: the image bakes its own HEALTHCHECK
  # instruction (sidecar/healthcheck.sh, a plain Python urlopen - the image
  # ships no curl), with a 150s start period to cover PMM provisioning and
  # SEP's own migrations. wait = true below still blocks apply on it.
  wait    = true
  restart = "unless-stopped"

  lifecycle {
    replace_triggered_by = [docker_image.sep]
  }
}

resource "null_resource" "derive_sep_token" {
  count = var.enable_sep ? 1 : 0
  depends_on = [
    docker_container.sep
  ]

  triggers = {
    sep_container = docker_container.sep[0].id
  }

  provisioner "local-exec" {
    command = <<-EOT
      set -eu
      secret_key="$(docker exec ${docker_container.sep[0].name} cat /run/secrets/sep/SECRET_KEY)"
      python3 -c "
      import hmac, hashlib, sys
      print(hmac.new(sys.argv[1].encode(), b'sep-internal-token', hashlib.sha256).hexdigest())
      " "$secret_key" > ${local.sep_token_path}
    EOT
  }
}
