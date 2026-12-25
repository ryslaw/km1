locals {
  keyfile      = pathexpand("~/.ssh/km1-svc-terraform")
  knownhosts   = pathexpand("~/.ssh/known_hosts")
  uri_suffix   = "system?keyfile=${local.keyfile}&knownhosts=${local.knownhosts}"
  image_path   = "/home/ryslaw/km1-images/release-20261213/ubuntu-24.04-server-cloudimg-amd64.img"
  image_sha256 = "ce8aacfc51dca2628edf87901336f21d0443bb9961d8523e727f33d76c2c77e2"
}
