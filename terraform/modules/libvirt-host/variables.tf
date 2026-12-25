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
