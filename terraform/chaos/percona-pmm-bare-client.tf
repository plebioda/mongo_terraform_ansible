# Bare PMM client hosts: no MongoDB role, no PBM - just a PMM/Nomad agent.
# See ansible/pmm_bare_client_install.yml's own header comment for why this
# exists (om_bootstrap's dispatch targets). Two resources, not one with an
# `os` field, because CHAOS provisions one fixed `os` per resource rather
# than per-instance like terraform/docker's pmm_bare_client module can -
# splitting by count is what lets a single apply provision both flavors at
# once, exercising om_bootstrap's apt/dpkg and dnf/rpm install paths.

resource "chaos_instance" "pmm_bare_client_ubuntu" {
  count             = var.pmm_bare_client_ubuntu_count
  name              = "${local.pmm_host}-bare-client-ubuntu-${count.index}"
  os                = var.pmm_bare_client_ubuntu_os_image
  cpu_cores         = var.pmm_bare_client_cpu_cores
  memory            = var.pmm_bare_client_memory_gb
  disk              = var.pmm_bare_client_volume_size
  ssh_user          = var.my_ssh_user
  description       = "${var.prefix} – bare PMM client (Ubuntu), no MongoDB"
  delete_after_days = var.delete_after_days

  user_data = <<-CLOUDINIT
    #cloud-config
    runcmd:
      - hostnamectl set-hostname "${local.pmm_host}-bare-client-ubuntu-${count.index}"
      - echo "127.0.0.1 $(hostname) localhost" > /etc/hosts
  CLOUDINIT

  firewall_rules = toset([
    {
      source   = "10.30.0.0/16"
      port     = "4647"
      protocol = "tcp"
      comment  = "Allow Nomad RPC from the PMM server's embedded Nomad server"
    },
  ])
}

resource "chaos_instance" "pmm_bare_client_rocky" {
  count             = var.pmm_bare_client_rocky_count
  name              = "${local.pmm_host}-bare-client-rocky-${count.index}"
  os                = var.pmm_bare_client_rocky_os_image
  cpu_cores         = var.pmm_bare_client_cpu_cores
  memory            = var.pmm_bare_client_memory_gb
  disk              = var.pmm_bare_client_volume_size
  ssh_user          = var.my_ssh_user
  description       = "${var.prefix} – bare PMM client (Rocky), no MongoDB"
  delete_after_days = var.delete_after_days

  user_data = <<-CLOUDINIT
    #cloud-config
    runcmd:
      - hostnamectl set-hostname "${local.pmm_host}-bare-client-rocky-${count.index}"
      - echo "127.0.0.1 $(hostname) localhost" > /etc/hosts
  CLOUDINIT

  firewall_rules = toset([
    {
      source   = "10.30.0.0/16"
      port     = "4647"
      protocol = "tcp"
      comment  = "Allow Nomad RPC from the PMM server's embedded Nomad server"
    },
  ])
}
