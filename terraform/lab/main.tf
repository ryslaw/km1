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

moved {
  from = libvirt_volume.ubuntu_base_ubuntu1
  to   = module.ubuntu1.libvirt_volume.base
}

moved {
  from = libvirt_volume.ubuntu_base_ubuntu2
  to   = module.ubuntu2.libvirt_volume.base
}
