module "ubuntu1" {
  source = "../modules/libvirt-host"

  providers = {
    libvirt = libvirt.ubuntu1
  }

  image_path        = local.image_path
  image_sha256      = local.image_sha256
  image_volume_name = local.image_volume_name

  ansible_ssh_public_key = local.ansible_ssh_public_key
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

moved {
  from = libvirt_volume.k3s_agent_2_disk
  to   = module.ubuntu2.libvirt_volume.disk["k3s-agent-2"]
}

moved {
  from = libvirt_cloudinit_disk.k3s_agent_2
  to   = module.ubuntu2.libvirt_cloudinit_disk.vm["k3s-agent-2"]
}

moved {
  from = libvirt_volume.k3s_agent_2_cloudinit
  to   = module.ubuntu2.libvirt_volume.cloudinit["k3s-agent-2"]
}

moved {
  from = libvirt_domain.k3s_agent_2
  to   = module.ubuntu2.libvirt_domain.vm["k3s-agent-2"]
}
