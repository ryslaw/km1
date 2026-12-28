locals {
  keyfile    = pathexpand("~/.ssh/km1-svc-terraform")
  knownhosts = pathexpand("~/.ssh/known_hosts")
  uri_suffix = "system?keyfile=${local.keyfile}&knownhosts=${local.knownhosts}"

  image_path        = pathexpand("~/km1-images/release-${local.image_release}/ubuntu-24.04-server-cloudimg-amd64.img")
  image_sha256      = "ce8aacfc51dca2628edf87901336f21d0443bb9961d8523e727f33d76c2c77e2"
  image_release     = "20261213"
  image_volume_name = "ubuntu-24.04-${local.image_release}.qcow2"

  ubuntu1_vms = {
    k3s-server-1 = {
      vcpu       = 2
      memory_gib = 4
      disk_gib   = 30
      address    = "192.168.100.221"
      mac        = "52:54:00:64:00:dd"
    },
    k3s-agent-1 = {
      vcpu       = 2
      memory_gib = 7
      disk_gib   = 50
      address    = "192.168.100.222"
      mac        = "52:54:00:64:00:de"
    }
  }

  ubuntu2_vms = {
    k3s-agent-2 = {
      vcpu       = 2
      memory_gib = 7
      disk_gib   = 50
      address    = "192.168.100.223"
      mac        = "52:54:00:64:00:df"
    }
  }

  ansible_ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMfn8p1P++qYOuVHaE2cMZWdVrgCwj9UcySqQP5yGKkH svc-ansible@km1"
}
