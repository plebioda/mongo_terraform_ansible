# Prepare the template for PBM docker image with the MongoDB binary of the version in use (required for physical restore)
locals {
  pbm_mongod_image_dockerfile_content = templatefile("${path.module}/pbm-mongod.Dockerfile.tmpl", {
    psmdb_image    = var.psmdb_image
    pbm_image      = var.pbm_image
    base_os_image  = var.base_os_image
    psmdb_digest   = data.docker_registry_image.psmdb.sha256_digest
    pbm_digest     = data.docker_registry_image.pbm.sha256_digest
    base_os_digest = data.docker_registry_image.base_os.sha256_digest
  })
}

data "docker_registry_image" "psmdb" {
  name = var.psmdb_image
}

resource "docker_image" "psmdb" {
  name = data.docker_registry_image.psmdb.name
  # Keyed on the tag, not the live registry digest - see docker_image.client
  # in modules/pmm_bare_client for why: a digest read at plan time can look
  # "changed" with nothing really different, which combined with
  # replace_triggered_by would recreate the container on every apply.
  pull_triggers = [var.psmdb_image]
  keep_locally  = true
}

data "docker_registry_image" "pbm" {
  name = var.pbm_image
}

resource "docker_image" "pbm" {
  name          = data.docker_registry_image.pbm.name
  pull_triggers = [var.pbm_image]
  keep_locally  = true
}

data "docker_registry_image" "base_os" {
  name = var.base_os_image
}

resource "docker_image" "base_os" {
  name          = data.docker_registry_image.base_os.name
  pull_triggers = [var.base_os_image]
  keep_locally  = true
}

# Write PBM Dockerfile to disk
resource "local_file" "pbm_mongod_image_dockerfile_content" {
  filename = "${path.module}/${var.cluster_name}-${replace(var.pbm_mongod_image, "/", "-")}.Dockerfile"
  content  = local.pbm_mongod_image_dockerfile_content
}

# Build PBM custom Docker image 
resource "docker_image" "pbm_mongod" {
  depends_on = [
    local_file.pbm_mongod_image_dockerfile_content,
    docker_image.psmdb,
    docker_image.pbm,
    docker_image.base_os
  ]
  name = "${var.cluster_name}-${var.pbm_mongod_image}"
  build {
    context    = path.module
    dockerfile = "${var.cluster_name}-${replace(var.pbm_mongod_image, "/", "-")}.Dockerfile"
  }
}
