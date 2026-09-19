####################
# Bare PMM Client
####################
#
# A host with a PMM client and nothing else - no mongod, no PBM, not even a
# database role. What it has is the Nomad client pmm-agent brings, which is
# the whole reason to want one: PMM lists it as a node and SEP's om_bootstrap
# app dispatches MongoDB replica-set bootstrap runs onto it, the same way a
# real, previously-unmanaged host would be onboarded. Every pmm-client in the
# rest of this project (mongodb_cluster, mongodb_replset) is a sidecar
# container tied to one specific database node instead - useless for this,
# since om_bootstrap needs to run systemctl and apt/dnf against the host
# itself, not observe a peer container over the network.
#
# Runs real systemd as PID 1 (openmanager/pmm-client-node[-rocky] images,
# built from this workspace's psmdb/Dockerfile) rather than the official
# percona/pmm-client image, which has no init system and cannot satisfy
# om_bootstrap's `systemctl enable/start mongod.service` pre-check.

variable "client_name" {
  description = "Name of this bare PMM client host"
  type        = string
}

variable "image" {
  description = "Docker image for this bare PMM client. Must run real systemd as PID 1 - the official percona/pmm-client image does not and cannot satisfy om_bootstrap's systemctl pre-check. ghcr.io/plebioda/pmm-client-node:3 (Ubuntu) and ghcr.io/plebioda/pmm-client-node-rocky:3 (Rocky) are built for this."
  type        = string
  default     = "ghcr.io/plebioda/pmm-client-node:3"
}

variable "pmm_host" {
  description = "Name of the PMM server this client registers against"
  type        = string
}

variable "pmm_port" {
  description = "Port of the PMM server inside the docker network"
  type        = string
  default     = "8443"
}

variable "pmm_server_user" {
  description = "Name of the PMM server admin user"
  type        = string
  default     = "admin"
}

variable "pmm_server_pwd" {
  description = "Password of the PMM server admin user"
  type        = string
  default     = "admin"
  sensitive   = true
}

variable "network_name" {
  type    = string
  default = "mongo-terraform"
}
