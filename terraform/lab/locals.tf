locals {
  keyfile    = pathexpand("~/.ssh/km1-svc-terraform")
  knownhosts = pathexpand("~/.ssh/known_hosts")
  uri_suffix = "system?keyfile=${local.keyfile}&knownhosts=${local.knownhosts}"
}
