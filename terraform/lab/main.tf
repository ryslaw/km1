module "ubuntu1" {
  source = "../modules/libvirt-host"

  providers = {
    libvirt = libvirt.ubuntu1
  }

  image_path        = local.image_path
  image_sha256      = local.image_sha256
  image_volume_name = local.image_volume_name

  ansible_ssh_public_key = local.ansible_ssh_public_key
  vms                    = local.ubuntu1_vms
}

module "ubuntu2" {
  source = "../modules/libvirt-host"

  providers = {
    libvirt = libvirt.ubuntu2
  }

  image_path        = local.image_path
  image_sha256      = local.image_sha256
  image_volume_name = local.image_volume_name

  ansible_ssh_public_key = local.ansible_ssh_public_key
  vms                    = local.ubuntu2_vms
}
