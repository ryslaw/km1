# users

Manages role groups, user accounts with their SSH public keys, sudo rules, and group memberships of accounts it
does not otherwise manage, on Linux hosts. Managed accounts get a locked password, so they log in with their SSH
key only.

## Requirements

- The `ansible.posix` collection, pinned in `ansible/requirements.yml` (see [Setup](../../README.md#setup)).
- Root access on the managed hosts: every task runs with `become: true`.
- `sudo` with `/usr/sbin/visudo` on the managed hosts: each sudo rule is checked with `visudo -cf` before it is
  installed.

## Role variables

All four lists default to empty, so the role changes nothing until they are set. In this repository they are set in
`ansible/group_vars/lab/users.yml` (shared by all lab machines) and `ansible/group_vars/hypervisors/users.yml` (physical
hosts only), and passed to the VMs in `ansible/group_vars/lab_vms/users.yml`; see [Inventory](../../README.md#inventory).

### `users_groups`

Role groups (supplementary groups, not system ones), created before the accounts:

```yaml
users_groups:
  - role_group1
  - role_group2
```

### `users_accounts`

| Field | Required | Description |
|---|---|---|
| `name` | yes | Login name. |
| `state` | no | `present` (default) or `absent`. `absent` deletes the account, its home directory, and its primary group. |
| `groups` | when present | Full list of supplementary groups. The account is removed from any group not listed. The primary group (same name as the login) is created automatically. |
| `ssh_public_key` | when present | The only key allowed to log in. Any other key in `authorized_keys` is removed. |

Every group must already exist: either a system group or one listed in `users_groups`.

```yaml
users_accounts:
  - name: jdoe
    groups: ["adm", "role_group1"]
    ssh_public_key: "ssh-ed25519 XYZ...XYZ jdoe@example"
  - name: olduser
    state: absent
```

### `users_sudoers`

One file in `/etc/sudoers.d/` per entry.

| Field | Required | Description |
|---|---|---|
| `name` | yes | File name in `/etc/sudoers.d/`. No `.` and no trailing `~`, or sudo silently ignores the file. |
| `state` | no | `present` (default) or `absent`. `absent` deletes the file. |
| `principal` | when present | Who the rule is for: a group as `"%group"`, or a single account. |
| `commands` | when present | List of full command paths with exact arguments, or `["ALL"]`. Avoid wildcards. |
| `runas` | no | User the commands run as (default: `root`). |
| `nopasswd` | no | `true` to run the commands without a password (default: `false`). Accounts managed by this role have locked passwords, so they need it. |

```yaml
users_sudoers:
  - name: role_group1
    principal: "%role_group1"
    commands: ["/usr/bin/systemctl restart example"]
    nopasswd: true
  - name: oldrule
    state: absent
```

### `users_group_memberships`

Adds accounts that this role does not manage, for example a personal admin account created by the OS installer,
to supplementary groups. Nothing else about the account changes: not its password, shell, keys, or other groups.

| Field | Required | Description |
|---|---|---|
| `name` | yes | Login name of an existing account. If it does not exist, the play fails before any account is changed. |
| `groups` | yes | Groups to add the account to. Existing memberships are kept (`append: true`). |

Every group must already exist: either a system group or one listed in `users_groups`.

```yaml
users_group_memberships:
  - name: admin
    groups: ["role_group1"]
```

- This list only adds. Removing a group from an entry, or removing the entry, leaves the membership on the
  hosts. Remove it by hand: `sudo gpasswd -d <account> <group>`.
- An account must not be in both `users_accounts` and `users_group_memberships`. The first sets the full list
  of groups and the second adds to it, so every run would change the account back and forth and never report
  `changed=0`.

## Removing an account or a sudo rule

Deleting an entry from the list deletes nothing on the hosts, because the role leaves unlisted accounts and rules
alone. Instead, set the entry's `state` to `absent`, run the playbook, and remove the entry only after the run:

```yaml
users_accounts:
  - name: olduser
    state: absent
```

An absent account is deleted together with its home directory and its primary group. Close every session of that
account first, because a running process blocks the deletion. An absent sudo rule deletes its file in
`/etc/sudoers.d/`.

## Check mode

`--check` creates nothing, so an account that does not exist yet has no home directory where its key could be
checked. The role reads the accounts on the host with `getent` and, in check mode only, skips the key of an account
that is not there yet. The check run reports the account as `changed` and its key as `skipped`. The real run creates
the account first and installs its key. For existing accounts the key is checked in check mode as usual, including
the removal of keys that are not listed.

On a host where a role group does not exist yet, a check run still stops at the first task that needs the group,
because check mode does not create the group either.

## Testing

```
cd ansible/roles/users
molecule test
```

The `default` scenario runs in an Ubuntu 24.04 container. `prepare.yml` first puts the container into a known bad state,
`converge.yml` applies the role twice (the second run must change nothing), and `verify.yml` checks the result:

| Test data | State before the role | Checked after the role |
|---|---|---|
| `jdoe` | does not exist | in the role group, one SSH key, shell `/bin/bash` |
| `jsmith` | in an extra group, with a password and a foreign SSH key | in the role group only, password locked, only the listed key left |
| `olduser`, `state: absent` | account with a home directory | account and home directory are gone |
| `localadmin`, in `users_group_memberships` | in a group of its own | in the role group, and still in its own group |
| sudo rule `test-operators` | file with mode `0644` | owner `root`, mode `0440`; `jdoe` can run the listed command as root, and another command is refused |
| sudo rule `oldrule`, `state: absent` | file exists | file is gone |

The bad state matters: a new account has no password to lock and no foreign key to remove, so those checks would pass
even if the role did nothing. When you add a check, break the matching task in `tasks/main.yml` once and make sure the
verify step fails.

`prepare.yml` runs once per container. After changing it, run `molecule destroy` before `molecule converge`.

Not covered: check mode, and the failure when an account in `users_group_memberships` does not exist.

The accounts and keys exist only in the test. The container name must match the host name in
`molecule/default/inventory/hosts.yml`, because Ansible finds the container by that name. Setup and daily use are
described in [Testing the roles](../../README.md#testing-the-roles).

## Dependencies

None.

## Example playbook

`ansible/hypervisors.yml` applies the role to the `hypervisors` group, followed by the `ssh_hardening` role,
which relies on the group memberships set here. `ansible/lab-vms.yml` does the same for the `lab_vms` group:

```yaml
- name: Configure Hypervisor machines
  hosts: hypervisors
  connection: ssh
  gather_facts: false
  roles:
    - users
    - ssh_hardening
```

How to run it, including the bootstrap run, is described in
[Managing accounts and sudo rules on the physical hosts](../../README.md#managing-accounts-and-sudo-rules-on-the-physical-hosts)
and, for the VMs, in [Accounts and SSH policy on the lab VMs](../../README.md#accounts-and-ssh-policy-on-the-lab-vms).
