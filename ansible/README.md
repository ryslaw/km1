# Ansible

Everything Ansible lives in `ansible/`. Run all Ansible commands from the repo root: the root `ansible.cfg` points
Ansible at `ansible/inventory.yml`, and Ansible only looks for `ansible.cfg` in the current directory, not in parent
directories.

## Setup

The Ansible tools are pinned in `ansible/requirements.txt` and installed into their own virtual environment, separate
from the services' root `.venv` (which pins different versions of shared dependencies such as Jinja2). The collections
are pinned to exact versions in `ansible/requirements.yml` and installed from their GitHub repositories, so an outage
of Ansible Galaxy does not block CI.

```
python3 -m venv --prompt km1-ansible ansible/.venv
source ansible/.venv/bin/activate
pip install -r ansible/requirements.txt
ansible-galaxy collection install -r ansible/requirements.yml
```

`--prompt` makes the shell show `(km1-ansible)` instead of `(.venv)`, so it is obvious which environment is active.
`ansible-lint --version` and `molecule --version` should report the versions pinned in `ansible/requirements.txt`.

The role tests also need Podman, installed from the Ubuntu packages (`sudo apt-get install podman`); see
[Testing the roles](#testing-the-roles).

## Inventory

| Group | Hosts | Connection |
|---|---|---|
| `hypervisors` | `ubuntu1` (192.168.100.201), `ubuntu2` (192.168.100.202) | SSH |
| `lab_vms` | `k3s-server-1` (192.168.100.221), `k3s-agent-1` (192.168.100.222), `k3s-agent-2` (192.168.100.223), created by [Terraform](../terraform/lab/README.md#the-vms) | SSH |
| `lab` | parent group of `hypervisors` and `lab_vms` | SSH |
| `local` | `localhost` | local |

`ansible/inventory.yml` only says which host belongs to which group. How to reach each host lives in
`ansible/host_vars/` (`ansible_host`, `ansible_connection`). Settings shared by all hosts live in
`ansible/group_vars/all.yml` (`ansible_python_interpreter`). Settings for one group live in a directory named
after the group:

- `ansible/group_vars/lab/` holds what every lab machine gets: the SSH account and key (`connection.yml`), the SSH login
  policy (`ssh_hardening.yml`), and the common role groups, accounts and sudo rules (`users.yml`).
- `ansible/group_vars/hypervisors/` holds what only the physical hosts get: the `svc-terraform` account and the group
  membership of `ryslaw` (`users.yml`), the size of the VM storage and the expected members of the `libvirt` group
  (`hypervisor.yml`), and the network settings of the bridge (`host_bridge.yml`).
- `ansible/group_vars/lab_vms/` holds what only the VMs get. Today it only passes the common account list to the `users`
  role (`users.yml`).

**Lists are not merged between groups.** When a parent and a child group set the same variable, the value of the child
replaces the whole value of the parent. The account list is therefore built from two lists with different names:
`lab_users_accounts` (common) and `hypervisors_users_accounts` (physical hosts only). `users_accounts`, the list the
`users` role reads, joins them in `ansible/group_vars/hypervisors/users.yml`. The VMs have no accounts of their own, so
`ansible/group_vars/lab_vms/users.yml` sets `users_accounts` to `lab_users_accounts` alone. Do not set `users_accounts`
to a plain list in either file: the common accounts would silently drop out of it.

Check the result with:

```
ansible-inventory --graph
ansible-inventory --host ubuntu1
ansible ubuntu1 -m ansible.builtin.debug -a var=users_accounts
```

`ansible-inventory` prints variables without rendering templates, so it shows `users_accounts` as an expression. The
`debug` command shows the list the role gets.

## Network addresses

All hosts are on the home LAN 192.168.100.0/24. The router is the gateway and the DNS server (192.168.100.1). Its
DHCP pool is 192.168.100.2–199 and it cannot reserve addresses outside the pool, so everything that needs a fixed
address gets a static one from the rest of the subnet:

| Range | Use |
|---|---|
| 192.168.100.2–199 | Router DHCP pool: home devices and short-lived test guests |
| 192.168.100.201–209 | Physical hosts: `ubuntu1` .201, `ubuntu2` .202, .203 kept for a third host |
| 192.168.100.210–219 | Free, kept for other lab infrastructure |
| 192.168.100.220–239 | Kubernetes VMs, see [the VM list](../terraform/lab/README.md#the-vms); .220 kept for a virtual address of the cluster |

The address of each physical host is set in `ansible/host_vars/<host>.yml` twice: as `ansible_host`, the address
Ansible connects to, and as `host_bridge_net_address`, the address the `host_bridge` role puts on `br0` (see
[Network bridge on the physical hosts](#network-bridge-on-the-physical-hosts)). The role refuses to run when the two
differ. On the host, the address lives in `/etc/netplan/50-cloud-init.yaml`, which the role writes (cloud-init is
disabled, so nothing else rewrites the file). The address is not in the router, so a host that falls back to DHCP
gets a random pool address instead of its own.

Changing the address of a host is a console job: the role moves the address Ansible already connects to onto the
bridge, but it cannot move a host to a new address. At the console, keep a copy of the netplan file outside
`/etc/netplan/` (every `.yaml` file in that directory is read as configuration), change the address in the file,
check the merged result with `sudo netplan get`, and apply it with `sudo netplan try`, which rolls back by itself
unless confirmed. Then update `ansible_host` and `host_bridge_net_address` together, the `Host` line in
`~/.ssh/config` on the control node and on the workstation, and `known_hosts`: verify the host key fingerprint
again (`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` on the host) and remove the old entry with
`ssh-keygen -R <old address>`. The next playbook run must report `changed=0`; a change in the netplan file means the
hand-edited file differs from the role's template.

## Reaching the physical hosts

`ubuntu1` is the control node. Ansible connects to the `hypervisors` group as the technical account `svc-ansible`,
with its own key `~/.ssh/km1-svc-ansible` (set in `ansible/group_vars/lab/connection.yml`). The key has no
passphrase, because automation cannot type one, and `svc-ansible` has passwordless sudo. A normal run therefore
needs neither an SSH agent nor `-K`. Host key checking stays on: before the first connection, verify each host's
key fingerprint out-of-band and accept it with a manual `ssh`.

Check connectivity and privilege escalation:

```
ansible hypervisors -m ansible.builtin.ping
ansible hypervisors -b -m ansible.builtin.command -a id
```

`-b` runs the module via `sudo`, so the second command should report `uid=0(root)` on both hosts. The personal
account `ryslaw` is used only for the bootstrap run (see below).

## Managing accounts and sudo rules on the physical hosts

`ansible/hypervisors.yml` applies the `users` role, then the `ssh_hardening` role (see
[SSH policy on the physical hosts](#ssh-policy-on-the-physical-hosts)), then the `hypervisor` role (see
[KVM hypervisors on the physical hosts](#kvm-hypervisors-on-the-physical-hosts)), to the `hypervisors` group. The `users`
role reads four lists: role groups (`users_groups`), accounts with their SSH public keys (`users_accounts`), sudo rules
(`users_sudoers`), and extra groups for accounts it does not manage (`users_group_memberships`). A new account goes to
`lab_users_accounts` in `ansible/group_vars/lab/users.yml`, or to `hypervisors_users_accounts` in
`ansible/group_vars/hypervisors/users.yml` when only the physical hosts need it. The fields of each list are described in the
[users role README](roles/users/README.md#role-variables). Who gets which right, and why, is recorded in
[docs/access-model.md](../docs/access-model.md).

A normal run uses `svc-ansible`:

```
ansible-playbook ansible/hypervisors.yml --check --diff   # preview the changes
ansible-playbook ansible/hypervisors.yml
```

Running it again should report `changed=0` on both hosts.

**Bootstrap run.** `svc-ansible` is created by this same playbook, so the first run on a new host has to use the
personal account `ryslaw`. The same run also repairs `svc-ansible` if it has lost its key or its sudo rule. The key
`~/.ssh/km1-hypervisors` is passphrase-protected, and Ansible cannot ask for a passphrase, so load the key into an
agent first:

```
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/km1-hypervisors
ansible-playbook -K -e ansible_user=ryslaw -e ansible_ssh_private_key_file=~/.ssh/km1-hypervisors ansible/hypervisors.yml
```

Extra vars (`-e`) have the highest precedence, so for this one run they override the account and key from
`connection.yml`. `-K` asks for the sudo password of `ryslaw`. If the run fails with `Permission denied
(publickey)`, check with `ssh-add -l` that the key is in the agent. If `ryslaw` cannot log in either, the only way
back is the host's console. On a host where the SSH policy is already in place, the bootstrap run still works: `ryslaw`
logs in with a key and is a member of `km1-ssh-users`.

**Removing an account or a sudo rule.** Deleting an entry from the list deletes nothing on the hosts; see
[Removing an account or a sudo rule](roles/users/README.md#removing-an-account-or-a-sudo-rule).

**`--check` on a new host.** Check mode does not create anything, so on a host where `km1-ssh-users` does not
exist yet, a check run stops at the first task that needs the group. A real run creates the group first and
passes.

**`--check` with a new account.** A check run only reports that the account would be created. The key of an
account that does not exist yet is skipped, and the `libvirt` check of the `hypervisor` role ignores members that
are still missing. Both are checked fully in the real run; see [Check mode](roles/users/README.md#check-mode).

**The `libvirt` group on a new host.** `svc-terraform` lists `libvirt` among its groups, but the group is created
by the `libvirt-daemon-system` package, which the `hypervisor` role installs after the `users` role. On a host
without libvirt the first run therefore stops when it creates `svc-terraform`. Install the package by hand first
(`sudo apt-get install libvirt-daemon-system`), then run the playbook. The current hosts already have the group.

## SSH policy on the physical hosts

The `ssh_hardening` role sets the SSH login policy on both hosts:

- logins with an SSH key only: no passwords, no keyboard-interactive,
- no `root` login, not even with a key,
- only members of `km1-ssh-users` may log in (`ansible/group_vars/lab/ssh_hardening.yml`).

What the role writes and how it applies a change safely is described in the
[ssh_hardening role README](roles/ssh_hardening/README.md). Who is in `km1-ssh-users` and why is recorded in
[docs/access-model.md](../docs/access-model.md).

Membership of `km1-ssh-users` is managed by the `users` role. Accounts in `users_accounts` list the group
themselves. The personal account `ryslaw` is not managed by Ansible, so it gets the group through
`users_group_memberships`. Its password, keys, and other groups stay as they are. The password is still
needed for `sudo` and for the console.

### Rolling out a change

Change one host at a time, and keep a second SSH session with `sudo -i` open on that host until a new login
works. An open session survives a reload of sshd.

```
ansible-playbook -l ubuntu1 ansible/hypervisors.yml --check --diff
ansible-playbook -l ubuntu1 ansible/hypervisors.yml
```

Verify (below), then repeat for `ubuntu2`. If a new login fails, fix it from the open session. If no session
is left, the host's console still accepts the `ryslaw` password, because console logins do not go through sshd.

### Verifying the policy

```sh
# What the configuration files say (all files merged). This is not proof that the running sshd uses it:
# sshd -T reads the files again.
sudo sshd -T | grep -Ei '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|pubkeyauthentication|allowgroups) '

# The running sshd has reloaded since the change
sudo journalctl -u ssh --since "-10 min" | grep -i sighup
```

From a workstation:

```sh
# Key login works
ssh -o PreferredAuthentications=publickey ubuntu1 hostname

# Passwords are refused: expect "Permission denied (publickey)" without a password prompt.
# The list in parentheses is what the server offers, so only publickey is possible.
ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no ubuntu1
```

The negative tests for `AllowGroups` and for `root` need evidence in the log, because a refusal alone does
not show which rule refused it. They are described in [docs/access-model.md](../docs/access-model.md#verification).

### Adding a new workstation

Passwords are off, so a new workstation cannot copy its key with a password login. Generate a key on the new
workstation, move only the public key to a machine that already has access, and append it to
`~/.ssh/authorized_keys` of `ryslaw` on both hosts:

```sh
cat new-workstation.pub | ssh ubuntu1 'cat >> ~/.ssh/authorized_keys'
cat new-workstation.pub | ssh ubuntu2 'cat >> ~/.ssh/authorized_keys'
```

Give each workstation its own key, with a comment naming it (`ryslaw@<workstation>-km1`), so a single
workstation can be revoked. The keys of `ryslaw` are not managed by Ansible: when a workstation is retired,
remove its line from `authorized_keys` on both hosts by hand. Without a working workstation, add the key from
the host's console.

## Accounts and SSH policy on the lab VMs

`ansible/lab-vms.yml` applies the `users` role and then the `ssh_hardening` role to the `lab_vms` group. The VMs get the
same common accounts, sudo rules and SSH policy as the physical hosts, from `ansible/group_vars/lab/`. `svc-terraform`
and `ryslaw` have no account there. The VMs have to exist first, with verified host keys in `known_hosts` (see
[First login](../terraform/lab/README.md#first-login-to-a-vm)).

```
ansible-playbook ansible/lab-vms.yml
```

Running it again should report `changed=0` on all three VMs. No bootstrap run is needed: cloud-init creates
`svc-ansible` with its key and passwordless sudo on the first boot.

**The order of the roles matters.** On a new VM `svc-ansible` is the only account and is not yet in `km1-ssh-users`. The
`users` role adds it to the group; only then may `ssh_hardening` limit logins to that group. If the account were still
missing from the group, `ssh_hardening` would stop before changing sshd.

**`--check` on a new VM** stops with `Group km1-ssh-users does not exist` at `svc-ansible`, for the reason described in
[Managing accounts](#managing-accounts-and-sudo-rules-on-the-physical-hosts) (`--check` on a new host). The real run
passes.

**Rolling out a change.** Start with one VM and keep a second SSH session open on it until a new login works:

```
ansible-playbook -l k3s-agent-2 ansible/lab-vms.yml
ssh -i ~/.ssh/km1-svc-ansible svc-ansible@192.168.100.223 id
```

If no session is left, the console does not help, because no account on a VM has a password. The way back is to
[rebuild the VM](../terraform/lab/README.md#rebuilding-a-vm), which deletes its data, and run the playbook again.

Check the policy on all VMs at once:

```
ansible lab_vms -b -m ansible.builtin.shell -a 'sshd -T | grep -Ei "^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|pubkeyauthentication|allowgroups) "'
```

## KVM hypervisors on the physical hosts

The `hypervisor` role turns both hosts into KVM hypervisors managed by libvirt. After a run, each host has:

- QEMU and libvirt installed, with `libvirtd` enabled through its socket,
- a 200 GiB logical volume `vmstore` on the SSD, mounted at `/var/lib/libvirt/images` and registered as the
  libvirt storage pool `default` (active, autostart on),
- the default NAT network `default` (`virbr0`) stopped, with autostart off,
- a check that the `libvirt` group holds exactly the accounts in `hypervisor_libvirt_members`
  (`ansible/group_vars/hypervisors/hypervisor.yml`).

The role creates no VMs and does not change the host's network (the bridge comes from the `host_bridge` role).
What it does, the storage layout, and how to verify it are described in the
[hypervisor role README](roles/hypervisor/README.md). Membership of `libvirt` equals root on the host; who is in the
group and why is recorded in [docs/access-model.md](../docs/access-model.md).

Roll out one host at a time, `ubuntu2` first, because `ubuntu1` is the control node:

```
ansible-playbook -l ubuntu2 ansible/hypervisors.yml --check --diff
ansible-playbook -l ubuntu2 ansible/hypervisors.yml
```

On a new host the check run stops partway, because nothing is installed in check mode; the real run passes.
Running the playbook again should report `changed=0`.

**When the `libvirt` check fails.** The `libvirt-daemon-system` package adds every member of `sudo` to `libvirt`
on each install and upgrade, so a new admin makes the next run stop with a message naming the unexpected and the
missing members. Decide whether the account should manage VMs: remove it with `sudo gpasswd -d <user> libvirt`, or
add it to `hypervisor_libvirt_members` and record it in `docs/access-model.md` in the same pull request.

**Giving a managed account `libvirt`.** For an account from `hypervisors_users_accounts` (today only `svc-terraform`),
add `libvirt` to its `groups` and add the account to `hypervisor_libvirt_members`, in the same change. The `users` role
sets the membership, and the `hypervisor` role checks it. Record the reason in `docs/access-model.md`.

## Network bridge on the physical hosts

The `host_bridge` role moves each host's address from its network card (`eno1`) to a Linux bridge `br0`, so VMs
attached to `br0` get their own addresses on the home LAN and reach the VMs on the other host directly. It runs last
in `ansible/hypervisors.yml`. The network layout, how a change is applied behind a rollback timer, and how to recover
from the console are described in the [host_bridge role README](roles/host_bridge/README.md).

Roll out one host at a time, with the console of that host at hand, and `ubuntu1` last, because it is the control
node:

```
ansible-playbook -l ubuntu2 ansible/hypervisors.yml --check --diff
ansible-playbook -l ubuntu2 ansible/hypervisors.yml
```

**No Docker on a host with VMs.** Docker loads `br_netfilter`, which sends the traffic of every bridge, `br0`
included, through the iptables `FORWARD` chain, and sets that chain's policy to `DROP`. A VM on such a host gets no
address and no connection. Docker and k3d were removed from `ubuntu1` for this reason in
[#60](https://github.com/ryslaw/km1/issues/60). Check a host with:

```
sudo iptables -S FORWARD | head -1     # -P FORWARD ACCEPT
lsmod | grep br_netfilter              # no output
```

Rootless Podman, which runs the [role tests](#testing-the-roles) on `ubuntu1`, does not have this problem: without root
it cannot load kernel modules or change the host's iptables rules. Do not run Podman with `sudo` on these hosts.

## Running the Compose stack with Ansible

As an alternative to the manual steps in [Running locally](../services/README.md#running-locally), `ansible/playbook.yml` automates the
same two steps (create `.env` if missing, bring up the Compose stack) on the `local` group, so no SSH is involved:

```
ansible-playbook ansible/playbook.yml
```

It needs Docker on the machine it runs on. The control node (`ubuntu1`) has no Docker since
[#60](https://github.com/ryslaw/km1/issues/60), so run it on another Linux machine with Docker and Ansible.

Open http://localhost:8000 once all containers report healthy. Running the playbook again is safe: it won't
overwrite an existing `.env` and won't disrupt already-running containers.

## Linting

```
ansible-lint ansible/
```

Always pass `ansible/`: without a path, `ansible-lint` scans the whole repo, including the Compose, Kubernetes and
monitoring YAML. The same command runs in CI, and it includes a syntax check of every playbook. It is configured in
`.ansible-lint` at the repo root:

- `exclude_paths: .venv/` — `ansible-lint` does not honour `.gitignore`, so without this it would lint the thousands
  of files inside `ansible/.venv`.
- `offline: true` — `ansible-lint` does not install anything itself; collections come only from the pinned
  `ansible-galaxy collection install` step. (Its working directory `.ansible/` is git-ignored.)

## Testing the roles

[Molecule](https://docs.ansible.com/projects/molecule/) runs a role in a throwaway container, so a change can be tried
without touching a real host. Unlike the other commands, `molecule` runs from the directory of the role, with the
virtual environment active:

```
cd ansible/roles/users
molecule test
```

`molecule test` builds the image, starts a container, prepares its starting state, applies the role, applies it again and
fails if the second run changes anything (idempotence), checks the result (verify), then removes the container. Check
the exit code, not the summary table: the table says `Successful` for the idempotence step even when it failed.

While working on a role, keep the container between runs:

```
molecule converge                 # start the container if needed and apply the role
molecule verify                   # check the result
podman exec -it km1-users bash    # look around
molecule destroy                  # remove the container
```

| Role | Covered today |
|---|---|
| [`users`](roles/users/README.md#testing) | converge, idempotence, and the resulting accounts, groups, keys and sudo rules |

CI runs the same command on every pull request, in the `molecule` job, separate from `ansible-lint`. The linter only
checks how the code is written; Molecule also catches a role that fails, is not idempotent or leaves a wrong result. To
add a role with a scenario to CI, add its name to the `role` list of the job in [`ci.yml`](../.github/workflows/ci.yml).
After the merge, also add the new check (`molecule (<role>)`) to the required status checks of `main`, because a new job
does not block merging by itself.

The job runs on `ubuntu-24.04`, not `ubuntu-latest`, so it uses the same Ubuntu release and Podman version as `ubuntu1`.
Change it together with the release of the hosts.

How the tests are set up:

- **Rootless Podman, not Docker.** Docker on a host with VMs breaks their network, see
  [Network bridge on the physical hosts](#network-bridge-on-the-physical-hosts).
- **No Molecule driver plugin.** A scenario is plain Ansible: `create.yml` and `destroy.yml` manage the container with
  the `containers.podman` collection, and a small inventory connects to it without SSH.
- **`prerun: false`.** Without it, Molecule expects roles named as on Galaxy (`namespace.role`) and stops.
- **`include_role` in `converge.yml`.** `ansible-lint` runs from the repo root and does not know the `roles_path` set in
  `molecule.yml`, so it would not find a role listed under `roles:`.

Molecule tests the roles, not the hosts. Real SSH logins stay a manual test, described in
[docs/access-model.md](../docs/access-model.md#verification).
