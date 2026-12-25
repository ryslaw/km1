# Terraform: the lab hypervisors

This stack manages what runs on the two KVM hypervisors of the lab, `ubuntu1` and `ubuntu2`. Today it puts a verified
Ubuntu 24.04 cloud image, the base for the disks of the lab VMs, into the `default` storage pool of both hosts. The VMs
themselves come next ([#91](https://github.com/ryslaw/km1/issues/91), [#92](https://github.com/ryslaw/km1/issues/92)).

The hosts have to be prepared first with the [`hypervisor`](../../ansible/roles/hypervisor/README.md) and
[`users`](../../ansible/roles/users/README.md) Ansible roles, which set up libvirt, the storage pool and the
`svc-terraform` account.

## Layout

| Path | What it holds |
|---|---|
| `terraform/lab/versions.tf` | Terraform version and the libvirt provider, pinned to an exact version |
| `terraform/lab/providers.tf` | One provider configuration per host |
| `terraform/lab/locals.tf` | Connection settings; the image release, its expected SHA-256, path and volume name |
| `terraform/lab/main.tf` | One call of the `libvirt-host` module per host |
| `terraform/modules/libvirt-host/` | What one hypervisor gets: the base image volume and its checksum check |

The module is called once per host because a resource with `for_each` cannot choose its provider per instance.

There is deliberately **no default provider**: both configurations have an alias (`libvirt.ubuntu1`,
`libvirt.ubuntu2`), so every module call has to say which host it is for and nothing lands silently on one of them.

## Requirements

Run the stack on the control node (`ubuntu1`), as the user who owns these files:

- Terraform in the version required by `versions.tf`
  ([install docs](https://developer.hashicorp.com/terraform/install)),
- `~/.ssh/km1-svc-terraform`, the private key of `svc-terraform`,
- `~/.ssh/known_hosts` with the verified host keys of 192.168.100.201 and 192.168.100.202,
- the image in `~/km1-images/release-<date>/` (next section).

Terraform connects to both hosts, `ubuntu1` included, over `qemu+ssh` as `svc-terraform`. The provider uses its own SSH
client, which does not read `~/.ssh/config`, so the key and the known_hosts file are passed in the connection URI. Host
key checking is on: an unknown or changed host key stops the run. Fix the `known_hosts` entry after verifying the
fingerprint; do not add `no_verify` to the URI. What the account may do is described in the
[access model](../../docs/access-model.md).

## Downloading and verifying the image

The image is downloaded once, to the control node, and Terraform uploads it to both hosts. Use a dated release folder,
never `current/` or `release/`: their content changes, so a pinned checksum would stop matching.

Set the release to the value of `image_release` in `locals.tf`:

```
release=20261213
mkdir -p ~/km1-images/release-$release
cd ~/km1-images/release-$release
base=https://cloud-images.ubuntu.com/releases/noble/release-$release
curl --fail --remote-name-all "$base/SHA256SUMS" "$base/SHA256SUMS.gpg" \
  "$base/ubuntu-24.04-server-cloudimg-amd64.img"
```

Then verify, in this order:

```
# 1. The checksum list is signed by Ubuntu: expect 'Good signature from "UEC Image Automatic Signing Key ..."'
gpgv --keyring /usr/share/keyrings/ubuntu-cloudimage-keyring.gpg SHA256SUMS.gpg SHA256SUMS

# 2. The image matches the list: expect "ubuntu-24.04-server-cloudimg-amd64.img: OK"
sha256sum --check --ignore-missing SHA256SUMS

# 3. The format is qcow2, despite the .img extension
qemu-img info ubuntu-24.04-server-cloudimg-amd64.img
```

The keyring comes from Ubuntu's `ubuntu-keyring` package. The signature protects against a replaced checksum list, the
checksum against a damaged or replaced image.

## Running the stack

From the repo root:

```
cd terraform/lab
terraform init
terraform plan
terraform apply
```

A second `terraform plan` must report `No changes`. To see the image on a host:

```
virsh -c "qemu+ssh://svc-terraform@192.168.100.202/system?keyfile=$HOME/.ssh/km1-svc-terraform" \
  vol-list default --details
```

**The checksum check.** Before anything is uploaded, a `precondition` in the module compares the SHA-256 of the local
file with `image_sha256`. If they differ, `terraform plan` stops with `Resource precondition failed`. Download and
verify the image again; do not copy the calculated hash into `locals.tf` to silence the error. The check reads the file
on every plan, so the image has to stay on the control node after the upload.

It covers the local file only: Terraform does not notice when the content of the volume on a host changes later.

## Changing the image release

1. Download and verify the new release as described above.
2. In `locals.tf`, change `image_release` and `image_sha256`. The path and the volume name follow from the release; take
   the hash from the verified `SHA256SUMS`:
   ```
   grep 'server-cloudimg-amd64.img$' ~/km1-images/release-<date>/SHA256SUMS
   ```
3. Run `terraform plan`. Expect `2 to add, 0 to change, 2 to destroy`: the new image **replaces** the old one on both
   hosts, they are not kept side by side.

This is safe only as long as no VM disk is built on the image. A disk that uses it as a backing file stops working when
the image is deleted.

## Updating the libvirt provider

The provider is pinned to an exact version because attribute names have changed between releases of its 0.9 series. To
update it, read the release notes, change the version in `versions.tf`, run `terraform init -upgrade`, and check that
`terraform plan` reports `No changes`. Commit `versions.tf` together with `.terraform.lock.hcl`.

## State

The state is a local file, `terraform/lab/terraform.tfstate`, and is not committed. It is the only record of what
Terraform created: without it, Terraform would try to create the volumes again. Run the stack from one place only, the
control node.
