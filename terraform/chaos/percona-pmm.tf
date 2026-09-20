resource "chaos_instance" "pmm" {
  count             = var.enable_pmm ? 1 : 0
  name              = local.pmm_host
  os                = var.os_image
  cpu_cores         = var.pmm_cpu_cores
  memory            = var.pmm_memory_gb
  disk              = var.pmm_volume_size
  ssh_user          = var.my_ssh_user
  description       = "${var.prefix} – Percona Monitoring and Management server"
  delete_after_days = var.delete_after_days

  user_data = <<-CLOUDINIT
    #cloud-config
    runcmd:
      - hostnamectl set-hostname "${local.pmm_host}"
      - echo "127.0.0.1 $(hostname) localhost" > /etc/hosts
      - mkdir -p /var/lib/docker
  CLOUDINIT

  firewall_rules = toset(concat(
    var.firewall_rules,
    length(var.firewall_rules) == 0 && var.source_ranges != "" ? [
      {
        source   = var.source_ranges
        port     = tostring(var.pmm_port)
        protocol = "tcp"
        comment  = "Allow PMM UI access"
      },
    ] : [],
    [
      {
        source   = "10.30.0.0/16"
        port     = tostring(var.pmm_port)
        protocol = "tcp"
        comment  = "Allow PMM access from subnet"
      },
    ],
    # PMM's embedded Nomad server's RPC port - every other host's Nomad
    # client (mongod nodes, bare clients) dials this directly to register,
    # the same way the bare-client pool's own firewall already opens it
    # for the reverse direction (see modules/pmm_bare_client). Without this,
    # a Nomad client can start, get a valid signed config from PMM, and
    # still never register - the RPC port simply isn't reachable, with no
    # error anywhere that points at why. Only relevant when SEP is enabled;
    # harmless to open otherwise since nothing listens on it.
    var.enable_sep ? [
      {
        source   = "10.30.0.0/16"
        port     = "4647"
        protocol = "tcp"
        comment  = "Allow Nomad RPC from subnet (SEP execution hosts)"
      },
    ] : []
  ))
}
