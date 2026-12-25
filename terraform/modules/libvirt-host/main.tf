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
  }
}
