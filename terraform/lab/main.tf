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
  capacity      = local.ubuntu2_vms["k3s-agent-2"].disk_gib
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

  name = "k3s-agent-2"
  user_data = templatefile(
    "${path.module}/cloud-init/user-data.yaml.tftpl",
    {
      name           = "k3s-agent-2"
      ssh_public_key = local.ansible_ssh_public_key
    }
  )
  meta_data = templatefile(
    "${path.module}/cloud-init/meta-data.yaml.tftpl",
    {
      name = "k3s-agent-2"
    }
  )
  network_config = templatefile(
    "${path.module}/cloud-init/network-config.yaml.tftpl",
    {
      address = local.ubuntu2_vms["k3s-agent-2"].address
      mac     = local.ubuntu2_vms["k3s-agent-2"].mac
    }
  )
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

  lifecycle {
    ignore_changes = [
      create
    ]
  }
}

resource "libvirt_domain" "k3s_agent_2" {
  provider = libvirt.ubuntu2

  name        = "k3s-agent-2"
  type        = "kvm"
  vcpu        = local.ubuntu2_vms["k3s-agent-2"].vcpu
  memory      = local.ubuntu2_vms["k3s-agent-2"].memory_gib
  memory_unit = "GiB"
  running     = true
  autostart   = true

  os = {
    type         = "hvm"
    type_arch    = "x86_64"
    type_machine = "q35"
  }

  cpu = {
    mode = "host-passthrough"
  }

  features = {
    acpi = true
    apic = {}
  }

  devices = {
    disks = [
      {
        source = {
          file = {
            file = libvirt_volume.k3s_agent_2_disk.path
          }
        }
        target = {
          dev = "vda"
          bus = "virtio"
        }
        driver = {
          name = "qemu"
          type = "qcow2"
        }
      },
      {
        device = "cdrom"
        source = {
          file = {
            file = libvirt_volume.k3s_agent_2_cloudinit.path
          }
        }
        target = {
          dev = "sda"
          bus = "sata"
        }
      }
    ]
    interfaces = [
      {
        source = {
          bridge = {
            bridge = "br0"
          }
        }
        mac = {
          address = local.ubuntu2_vms["k3s-agent-2"].mac
        }
        model = {
          type = "virtio"
        }
      }
    ]
    consoles = [
      {
        target = {
          type = "serial"
          port = 0
        }
      }
    ]
  }

  lifecycle {
    replace_triggered_by = [
      libvirt_volume.k3s_agent_2_disk
    ]
  }
}
