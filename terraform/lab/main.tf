resource "libvirt_volume" "ubuntu_base_ubuntu1" {
  provider = libvirt.ubuntu1

  name = "ubuntu-24.04-20261213.qcow2"
  pool = "default"
  create = {
    content = {
      url = "/home/ryslaw/km1-images/release-20261213/ubuntu-24.04-server-cloudimg-amd64.img"
    }
  }
  target = {
    format = {
      type = "qcow2"
    }
  }
}

resource "libvirt_volume" "ubuntu_base_ubuntu2" {
  provider = libvirt.ubuntu2

  name = "ubuntu-24.04-20261213.qcow2"
  pool = "default"
  create = {
    content = {
      url = "/home/ryslaw/km1-images/release-20261213/ubuntu-24.04-server-cloudimg-amd64.img"
    }
  }
  target = {
    format = {
      type = "qcow2"
    }
  }
}

moved {
  from = libvirt_volume.ubuntu_base
  to   = libvirt_volume.ubuntu_base_ubuntu2
}
