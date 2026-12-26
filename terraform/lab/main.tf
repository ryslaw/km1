module "ubuntu1" {
  source = "../modules/libvirt-host"

  providers = {
    libvirt = libvirt.ubuntu1
  }

  image_path        = local.image_path
  image_sha256      = local.image_sha256
  image_volume_name = local.image_volume_name
}

module "ubuntu2" {
  source = "../modules/libvirt-host"

  providers = {
    libvirt = libvirt.ubuntu2
  }

  image_path        = local.image_path
  image_sha256      = local.image_sha256
  image_volume_name = local.image_volume_name
}

resource "libvirt_volume" "k3s_agent_2_disk" {
  provider = libvirt.ubuntu2

  name          = "k3s-agent-2.qcow2"
  pool          = "default"
  capacity      = 50
  capacity_unit = "GiB"
  target = {
    format = {
      type = "qcow2"
    }
  }
  backing_store = {
    path = "/var/lib/libvirt/images/ubuntu-24.04-20261213.qcow2"
    format = {
      type = "qcow2"
    }
  }
}

resource "libvirt_cloudinit_disk" "k3s_agent_2" {
  provider = libvirt.ubuntu2

  name           = "k3s-agent-2"
  user_data      = file("${path.module}/cloud-init/user-data.yaml")
  meta_data      = file("${path.module}/cloud-init/meta-data.yaml")
  network_config = file("${path.module}/cloud-init/network-config.yaml")
}

resource "libvirt_volume" "k3s_agent_2_cloudinit" {
  provider = libvirt.ubuntu2

  name = "k3s-agent-2-cloudinit.iso"
  pool = "default"

  create = {
    content = {
      url = libvirt_cloudinit_disk.k3s_agent_2.path
    }
  }
}
