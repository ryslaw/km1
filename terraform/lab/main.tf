resource "libvirt_volume" "ubuntu_base" {
  provider = libvirt.ubuntu2

  name     = "ubuntu-24.04-20261213.qcow2"
  pool     = "default"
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
