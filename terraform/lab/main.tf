resource "libvirt_volume" "ubuntu_base_ubuntu1" {
  provider = libvirt.ubuntu1

  name = "ubuntu-24.04-20261213.qcow2"
  pool = "default"
  create = {
    content = {
      url = local.image_path
    }
  }
  target = {
    format = {
      type = "qcow2"
    }
  }

  lifecycle {
    precondition {
      condition     = filesha256(local.image_path) == local.image_sha256
      error_message = "The SHA-256 of ${local.image_path} does not match the pinned hash. Download and verify the image again."
    }
  }
}

resource "libvirt_volume" "ubuntu_base_ubuntu2" {
  provider = libvirt.ubuntu2

  name = "ubuntu-24.04-20261213.qcow2"
  pool = "default"
  create = {
    content = {
      url = local.image_path
    }
  }
  target = {
    format = {
      type = "qcow2"
    }
  }

  lifecycle {
    precondition {
      condition     = filesha256(local.image_path) == local.image_sha256
      error_message = "The SHA-256 of ${local.image_path} does not match the pinned hash. Download and verify the image again."
    }
  }
}

moved {
  from = libvirt_volume.ubuntu_base
  to   = libvirt_volume.ubuntu_base_ubuntu2
}
