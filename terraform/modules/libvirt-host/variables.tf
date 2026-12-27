variable "image_path" {
  type        = string
  description = "Absolute path to the Ubuntu cloud image on the machine that runs Terraform."
}

variable "image_sha256" {
  type        = string
  description = "Expected SHA-256 of the image file, copied from the release's SHA256SUMS."
}

variable "image_volume_name" {
  type        = string
  description = "Name of the base image volume in the storage pool."
}

variable "pool" {
  type        = string
  description = "libvirt storage pool that holds the volume."
  default     = "default"
}

variable "vms" {
  type = map(object({
    vcpu       = number
    memory_gib = number
    disk_gib   = number
    address    = string
    mac        = string
  }))
  description = "VMs to create on this host, keyed by VM name."
  default     = {}
}

variable "ansible_ssh_public_key" {
  type        = string
  description = "Public SSH key of svc-ansible, installed on every VM by cloud-init."
}
