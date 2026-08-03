# Create a Docker container for the Grafana renderer
data "docker_registry_image" "renderer" {
  name = var.renderer_image
}

resource "docker_image" "renderer" {
  name          = data.docker_registry_image.renderer.name
  pull_triggers = [data.docker_registry_image.renderer.sha256_digest]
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
  pull_triggers = [data.docker_registry_image.watchtower.sha256_digest]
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
  pull_triggers = [data.docker_registry_image.pmm.sha256_digest]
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
  env   = ["PMM_ENABLE_ACCESS_CONTROL=${var.pmm_access_control}", "GF_RENDERING_SERVER_URL=http://${docker_container.renderer.name}:${var.renderer_port}/render", "GF_RENDERING_CALLBACK_URL=https://${var.pmm_host}:${var.pmm_port}/graph/", "PMM_WATCHTOWER_HOST=http://${docker_container.watchtower.name}:${var.watchtower_port}", "PMM_WATCHTOWER_TOKEN=${var.watchtower_token}"]
  mounts {
    type   = "volume"
    target = "/srv"
    source = docker_volume.pmm_volume.name
  }
  network_mode = "bridge"
  networks_advanced {
    name = var.network_name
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
  # The provider's default wait_timeout is 60s, which PMM's *first* boot exceeds:
  # it initializes PostgreSQL, ClickHouse, VictoriaMetrics and Grafana into a fresh
  # /srv volume. Terraform then fails with "container failed to be in healthy
  # state" even though the container goes healthy moments later — and because
  # module.mongodb_clusters depends_on module.pmm_server, the whole cluster is
  # skipped. Subsequent boots reuse the warm volume and are far quicker.
  wait         = true
  wait_timeout = 300
  restart      = "on-failure"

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
