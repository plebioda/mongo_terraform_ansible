data "docker_registry_image" "client" {
  name = var.image
}

resource "docker_image" "client" {
  name = data.docker_registry_image.client.name
  # Keyed on the configured tag, not the live registry digest: a data source
  # re-read on every plan can report a "changed" digest with nothing actually
  # different (moving tags, multi-arch manifest quirks), which combined with
  # replace_triggered_by below would recreate the container - and everything
  # om_bootstrap installed in its writable layer, since this host has no
  # volume for anything but PMM identity - on every apply.
  pull_triggers = [var.image]
  keep_locally  = true
}

# Where the node keeps *who it is* in PMM: its pmm-agent config (agent id,
# service token) and Nomad client data directory (Nomad node id). Persisting
# it means a container recreate keeps the same PMM identity instead of
# re-registering as a brand-new node every time.
resource "docker_volume" "agent_state" {
  name = "${var.client_name}-agent-state"
}

resource "docker_container" "client" {
  name     = var.client_name
  hostname = var.client_name
  image    = docker_image.client.image_id

  cgroupns_mode = "host"
  security_opts = ["apparmor:unconfined", "seccomp:unconfined"]
  tmpfs = {
    "/run"      = ""
    "/run/lock" = ""
  }
  capabilities {
    add = ["SYS_ADMIN"]
  }

  mounts {
    type   = "bind"
    target = "/sys/fs/cgroup"
    source = "/sys/fs/cgroup"
  }
  mounts {
    type   = "volume"
    target = "/srv/agent-state"
    source = docker_volume.agent_state.name
  }

  env = [
    "ROLE=client",
    "PMM_SERVER=${var.pmm_host}:${var.pmm_port}",
    "PMM_USER=${var.pmm_server_user}",
    "PMM_PASSWORD=${var.pmm_server_pwd}",
  ]

  network_mode = "bridge"
  networks_advanced {
    name = var.network_name
  }

  wait    = false
  restart = "unless-stopped"

  lifecycle {
    replace_triggered_by = [docker_image.client]
  }
}
