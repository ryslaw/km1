resource "libvirt_volume" "base" {
  name = var.image_volume_name
  pool = var.pool
  create = {
    content = {
      url = var.image_path
    }
  }
  target = {
    format = {
      type = "qcow2"
    }
  }

  lifecycle {
    precondition {
      condition     = filesha256(var.image_path) == var.image_sha256
      error_message = "The SHA-256 of ${var.image_path} does not match the pinned hash. Download and verify the image again."
    }

    prevent_destroy = true
  }
}

resource "libvirt_volume" "disk" {
  for_each = var.vms

  name          = "${each.key}.qcow2"
  pool          = var.pool
  capacity      = each.value.disk_gib
  capacity_unit = "GiB"
  target = {
    format = {
      type = "qcow2"
    }
  }
  backing_store = {
    path = libvirt_volume.base.path
    format = {
      type = "qcow2"
    }
  }
}

resource "libvirt_cloudinit_disk" "vm" {
  for_each = var.vms

  name = each.key
  user_data = templatefile(
    "${path.module}/cloud-init/user-data.yaml.tftpl",
    {
      name           = each.key
      ssh_public_key = var.ansible_ssh_public_key
    }
  )
  meta_data = templatefile(
    "${path.module}/cloud-init/meta-data.yaml.tftpl",
    {
      name = each.key
    }
  )
  network_config = templatefile(
    "${path.module}/cloud-init/network-config.yaml.tftpl",
    {
      address = each.value.address
      mac     = each.value.mac
    }
  )
}

resource "libvirt_volume" "cloudinit" {
  for_each = var.vms

  name = "${each.key}-cloudinit.iso"
  pool = var.pool

  create = {
    content = {
      url = libvirt_cloudinit_disk.vm[each.key].path
    }
  }

  lifecycle {
    ignore_changes = [
      create
    ]
  }
}

resource "libvirt_domain" "vm" {
  for_each = var.vms

  name        = each.key
  type        = "kvm"
  vcpu        = each.value.vcpu
  memory      = each.value.memory_gib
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
            file = libvirt_volume.disk[each.key].path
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
            file = libvirt_volume.cloudinit[each.key].path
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
          address = each.value.mac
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
      libvirt_volume.disk[each.key]
    ]
  }
}
