# Terraform: the lab hypervisors

This stack manages what runs on the two KVM hypervisors of the lab, `ubuntu1` and `ubuntu2`: a verified Ubuntu 24.04
cloud image on both hosts, and the three lab VMs built on it, meant for a k3s cluster
([#51](https://github.com/ryslaw/km1/issues/51)).

The hosts have to be prepared first with the [`hypervisor`](../../ansible/roles/hypervisor/README.md),
[`host_bridge`](../../ansible/roles/host_bridge/README.md) and [`users`](../../ansible/roles/users/README.md) Ansible
roles, which set up libvirt, the storage pool, the `br0` bridge and the `svc-terraform` account.

## Layout

| Path | What it holds |
|---|---|
| `terraform/lab/versions.tf` | Terraform version and the libvirt provider, pinned to an exact version |
| `terraform/lab/providers.tf` | One provider configuration per host |
| `terraform/lab/locals.tf` | Connection settings; the image release; the VMs of each host; the public key of `svc-ansible` |
| `terraform/lab/main.tf` | One call of the `libvirt-host` module per host |
| `terraform/modules/libvirt-host/` | What one hypervisor gets: the base image and, for every VM, its disk, cloud-init data and definition |
| `terraform/modules/libvirt-host/cloud-init/` | Templates of the cloud-init files |

The module is called once per host because a resource with `for_each` cannot choose its provider per instance.

There is deliberately **no default provider**: both configurations have an alias (`libvirt.ubuntu1`,
`libvirt.ubuntu2`), so every module call has to say which host it is for and nothing lands silently on one of them.

## The VMs

| VM | Host | vCPU | Memory | Disk | Address | MAC |
|---|---|---|---|---|---|---|
| `k3s-server-1` | `ubuntu1` | 2 | 4 GiB | 30 GiB | 192.168.100.221 | `52:54:00:64:00:dd` |
| `k3s-agent-1` | `ubuntu1` | 2 | 7 GiB | 50 GiB | 192.168.100.222 | `52:54:00:64:00:de` |
| `k3s-agent-2` | `ubuntu2` | 2 | 7 GiB | 50 GiB | 192.168.100.223 | `52:54:00:64:00:df` |

**Addresses.** 192.168.100.220–239 is reserved for Kubernetes (see
[Network addresses](../../ansible/README.md#network-addresses)). The MAC follows from the IP address: `52:54:00` is the
usual KVM prefix, `64` is 100 in hex (the third part of the address), `00` is fixed, and the last byte is the last part
of the address in hex (223 = `df`; `printf '%x\n' 223`).

**Disks** are thin overlays of the base image: the VM reads the system from the image and writes only to its own file,
so 50 GiB is the limit, not the space taken on the host.

**Memory on `ubuntu1`.** This host is also the control node, so its VMs must not take all of its memory. They are given
11 GiB of 15.5 GiB, which leaves about 4.5 GiB for the host itself; it uses about 2 GiB. Count the memory given to the
VMs, not what `free` shows: the host hands memory to a VM only when the VM first uses it, so a new VM looks much smaller
than it can become. `virsh dommemstat <vm>` shows both numbers in KiB: `actual` is the limit, `rss` is what the VM takes
on the host now.

**First boot.** cloud-init sets the hostname, the static address and one account, `svc-ansible`, with its SSH key and
passwordless sudo. The default `ubuntu` user is not created and no account has a password. The public key in `locals.tf`
is a copy of the one in `ansible/group_vars/lab/users.yml`: change both together.

To add a VM, add it to the map of its host in `locals.tf` and make sure the module call of that host gets the map as
`vms`.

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

A second `terraform plan` must report `No changes`. To see the VMs and their files on a host:

```
U="qemu+ssh://svc-terraform@192.168.100.202/system?keyfile=$HOME/.ssh/km1-svc-terraform"
virsh -c "$U" list --all
virsh -c "$U" vol-list default --details
```

**After a reboot of the control node** the plan shows one `libvirt_cloudinit_disk` to add for every VM. The provider
keeps the generated ISO files in `/tmp`, which Ubuntu clears at boot. Applying the plan only writes the local files
again; the VMs are not touched.

**The checksum check.** Before anything is uploaded, a `precondition` in the module compares the SHA-256 of the local
file with `image_sha256`. If they differ, `terraform plan` stops with `Resource precondition failed`. Download and
verify the image again; do not copy the calculated hash into `locals.tf` to silence the error. The check reads the file
on every plan, so the image has to stay on the control node after the upload.

It covers the local file only: Terraform does not notice when the content of the volume on a host changes later.

## First login to a VM

A new VM generates its own SSH host keys and prints their fingerprints on the serial console during the first boot.
Watch the console in a second terminal, started before `terraform apply` (`U` as above, with the address of the host
the VM runs on; leave with `Ctrl+]`):

```
until virsh -c "$U" console k3s-agent-2; do sleep 1; done
```

Write down the ED25519 fingerprint (`SHA256:...`) of each VM, then log in:

```
ssh -i ~/.ssh/km1-svc-ansible svc-ansible@192.168.100.223
```

At the question `(yes/no/[fingerprint])` paste the fingerprint from the console instead of typing `yes`: `ssh` compares
it and connects only if it matches. Do not turn host key checking off. The console is reached through the host, so it
confirms the key by a different way than the connection that is being checked.

On the VM, `cloud-init status --long` must report `status: done` and no errors. The console is for watching only: no
account has a password to log in with.

A new VM has only the `svc-ansible` account. Run `ansible/lab-vms.yml` to add the other accounts and the SSH policy (see
[Accounts and SSH policy on the lab VMs](../../ansible/README.md#accounts-and-ssh-policy-on-the-lab-vms)).

## Rebuilding a VM

cloud-init applies its data only on the first boot, so changing the templates or an address in `locals.tf` does **not**
reconfigure the system on a running VM. Accounts and keys on a running VM are Ansible's job. To build the VM again from
the current code, ask for it explicitly, with the module of its host and its name:

```
terraform apply \
  -replace='module.ubuntu2.libvirt_volume.disk["k3s-agent-2"]' \
  -replace='module.ubuntu2.libvirt_volume.cloudinit["k3s-agent-2"]'
```

**This deletes everything on the disk of the VM.** Expect the disk, the cloud-init volume and the VM, which follows its
disk, to be replaced, and nothing else on the hosts. Both options are needed: without the second one the new VM starts
with the old cloud-init data, and without the first one it keeps the old disk, where cloud-init has already run.

The rebuilt VM has new host keys, so `ssh` refuses to connect with `REMOTE HOST IDENTIFICATION HAS CHANGED`. This is
expected only right after a rebuild. Run `ssh-keygen -R 192.168.100.223`, then log in as described in
[First login to a VM](#first-login-to-a-vm) and run the playbook. Start watching the console only after confirming the
plan, or it attaches to the old VM.

## Recreating the whole lab

This destroys all VMs **with all their data**, and the base image on both hosts, and creates them again. The image file
on the control node stays and is uploaded again. `terraform plan` must report `No changes` before you start.

1. Remove `prevent_destroy = true` from `terraform/modules/libvirt-host/main.tf`. Without this, Terraform refuses with
   `Instance cannot be destroyed`.
2. Run `terraform destroy`. With three VMs the plan must show `14 to destroy`: the base image on each of the two hosts
   and four resources per VM.
3. Put the protection back before creating anything: `git restore terraform/modules/libvirt-host/main.tf` (from the repo
   root). Never commit its removal.
4. Start watching the console of every VM, then run `terraform apply` (`14 to add`).
5. Remove the old host keys and log in to every VM as described in [First login to a VM](#first-login-to-a-vm):
   ```
   for ip in 221 222 223; do ssh-keygen -R 192.168.100.$ip; done
   ```
6. From the repo root, run `ansible-playbook ansible/lab-vms.yml` twice. The second run must report `changed=0`.
7. `terraform plan` must report `No changes`.

## Changing the image release

The base image is protected with `prevent_destroy`, because a VM stops working when the image under its disk is
deleted. Terraform refuses any plan that would delete it, including `terraform destroy` of the whole stack, with
`Instance cannot be destroyed`. A new release therefore means **rebuilding every VM**, with the loss of its data:

1. Download and verify the new release as described above.
2. In `locals.tf`, change `image_release` and `image_sha256`. The path and the volume name follow from the release; take
   the hash from the verified `SHA256SUMS`:
   ```
   grep 'server-cloudimg-amd64.img$' ~/km1-images/release-<date>/SHA256SUMS
   ```
3. Remove `prevent_destroy = true` from `terraform/modules/libvirt-host/main.tf` for this one change.
4. Run `terraform apply` with both `-replace` options from [Rebuilding a VM](#rebuilding-a-vm) for **every** VM. The
   plan must replace the image on both hosts and the disk, the cloud-init volume and the domain of each VM. If a disk is
   to be `updated in-place`, stop: its `-replace` is missing, and the provider cannot change an existing disk.
5. Put `prevent_destroy = true` back.

## Updating the libvirt provider

The provider is pinned to an exact version because attribute names have changed between releases of its 0.9 series. To
update it, read the release notes, change the version in `versions.tf`, run `terraform init -upgrade`, and check that
`terraform plan` reports `No changes`. Commit `versions.tf` together with `.terraform.lock.hcl`.

## Troubleshooting

**`Could not open '...ubuntu-24.04-....qcow2': Permission denied` when a VM starts.** AppArmor blocks the base image. The
disks in the module use `source.file` for this reason: with `source.volume`, libvirt on Ubuntu does not add the base
image to the AppArmor profile of the VM
([Launchpad 1677398](https://bugs.launchpad.net/ubuntu/+source/libvirt/+bug/1677398),
[provider issue 1354](https://github.com/dmacvicar/terraform-provider-libvirt/issues/1354)). Do not work around it with
`security_driver = "none"`, which turns the protection off for every VM on the host.

## State

The state is a local file, `terraform/lab/terraform.tfstate`, and is not committed. It is the only record of what
Terraform created: without it, Terraform would try to create the volumes and VMs again. Run the stack from one place only, the
control node.
