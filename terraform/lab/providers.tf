provider "libvirt" {
  alias = "ubuntu1"
  uri   = "qemu+ssh://svc-terraform@192.168.100.201/${local.uri_suffix}"
}

provider "libvirt" {
  alias = "ubuntu2"
  uri   = "qemu+ssh://svc-terraform@192.168.100.202/${local.uri_suffix}"
}
