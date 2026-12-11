# host_bridge

Moves the host's address from its physical network card to a Linux bridge `br0`, through netplan, so that VMs
attached to `br0` sit on the home LAN next to the hosts. The change is applied behind a rollback timer: if the
host stops answering or the new network does not work, the previous configuration comes back without Ansible and
without SSH.

## Network layout

Before the role, the card `eno1` holds the static host address. After it:

```text
            home LAN 192.168.100.0/24, gateway and DNS 192.168.100.1
                                 |
                          eno1 (no address)
                                 |
             br0  192.168.100.20x/24, MAC address of eno1
              |          |           |
            host       VM 1   ...   VM n      (each VM gets its own LAN address)
```

| Host | Card | Address on `br0` |
|---|---|---|
| ubuntu1 | `eno1` | 192.168.100.201/24 |
| ubuntu2 | `eno1` | 192.168.100.202/24 |

The same thing in Hyper-V terms: an External Virtual Switch with "Allow management operating system to share this
network adapter". There, too, the physical card loses its address to the host's virtual adapter.

**The bridge takes the MAC address of the card.** Without `macaddress`, systemd-networkd gives the bridge a
generated MAC address. The router, the ARP caches of other devices, and the router's client list would then see a
new device behind the old address, and every neighbour would have to learn it again. With the card's MAC
address, the IP address and the MAC address stay the same, so the move to `br0` causes no visible break in
`ping` from another host. The link-local IPv6 address (EUI-64, derived from the MAC address) also stays the same.

**No STP, no forward delay.** `stp: false` and `forward-delay: 0` put `eno1` in the `forwarding` state at once,
without the default ~30 s of `listening` and `learning`. The bridge has one physical port, so it cannot form a
loop in the LAN, and STP has nothing to protect.

## What the role does

In this order:

1. **Validates the settings against the host** (see [Requirements](#requirements)). On a mismatch, the play stops
   with a message that names the expected and found values. Nothing is changed.
2. **Installs the rollback tools:** the backup directory `/var/lib/km1-host-bridge` (root, `0700`) and the script
   `/usr/local/sbin/km1-host-bridge-rollback` (root, `0700`).
3. **Compares the rendered netplan file** with `/etc/netplan/50-cloud-init.yaml` in check mode. When they are the
   same, the role stops here: the second run reports no changes.
4. **Applies the change** in one block (see [How a change is applied](#how-a-change-is-applied)), only when step 3
   found a difference and the run is not in check mode.

The role takes over `/etc/netplan/50-cloud-init.yaml` instead of adding a second file next to it. When netplan
merges files, a later file overwrites single values but appends lists
([netplan generate: handling multiple files](https://netplan.readthedocs.io/en/stable/netplan-generate/)), so an
extra file could not remove the address from `eno1`.

## How a change is applied

| Step | Task | What happens |
|---|---|---|
| 1 | Back up the current netplan config | The current file is copied to `/var/lib/km1-host-bridge/50-cloud-init.yaml`. |
| 2 | Arm the rollback timer | `systemd-run` creates the transient timer `km1-host-bridge-rollback.timer`. After `host_bridge_rollback_timeout` seconds, it runs the rollback script. |
| 3 | Announce the network change and the rollback timer | Prints the timer's name and time, the log command, and the console recovery. This is the last message you can still rely on if the connection drops. |
| 4 | Write the new netplan config | Writes the template to `50-cloud-init.yaml`. |
| 5 | Apply the netplan config | Runs `netplan apply` in the background (`async`, `poll: 0`), because it may cut the SSH connection that started it. |
| 6 | Wait for the host to answer again | Waits 10 s, then up to `timeout / 2` seconds, for a new SSH connection. |
| 7 | Verify the address and MAC address on the bridge | `br0` has the host address and the card's MAC address, and the card has no IPv4 address. |
| 8 | Ping the gateway through the bridge | 3 packets from `br0`, up to 5 attempts. |
| 9 | Disarm the rollback timer | `systemctl stop` on the timer. The change stays. |

If any step fails, the `rescue` tasks run:

- if the file was written (step 4), they run the rollback script at once and wait for the host to answer;
- they stop the timer (exit code 5, "unit not loaded", is accepted: the timer has already fired);
- they end the run with a failure that names the failed task and says whether the old configuration was restored.

If the host does not answer at all, `rescue` cannot reach it either: the run ends with `UNREACHABLE`, and the timer
restores the network on its own. The run is then marked as failed or unreachable even though the host is fine
again. That is the intended result: the change was not applied.

`host_bridge_rollback_timeout` must be at least 120 seconds. The wait in step 6 takes up to 10 + `timeout / 2`
seconds, and the ping in step 8 takes up to ~30 s more, so with less time the timer could roll back a change that is
still being verified.

### The rollback script

`/usr/local/sbin/km1-host-bridge-rollback`:

1. stops with an error if the backup file does not exist, and changes nothing;
2. deletes `br0` if it exists, because `netplan apply` does not remove a bridge that is no longer in the file;
3. restores the backup to `50-cloud-init.yaml` as `root:root 0600`;
4. runs `netplan apply`.

It can be run more than once. When the timer runs it, its output goes to the journal; when `rescue` runs it, the
output goes to Ansible.

**The backup holds the state before the last change, not before this role was first applied.** Each change
overwrites it. A rollback after a failed change of the gateway therefore restores the working `br0` configuration,
not the old address on `eno1`.

## Docker on the host

Do not run Docker on a host with this role. Docker loads `br_netfilter` and sets
`net.bridge.bridge-nf-call-iptables=1`, so every frame that `br0` forwards between its ports goes through the
iptables `FORWARD` chain. Docker also sets that chain's policy to `DROP` when it enables IP forwarding itself
([Docker on a router](https://docs.docker.com/engine/network/packet-filtering-firewalls/#docker-on-a-router)). The
host keeps working, because its own traffic does not pass `FORWARD`, but its VMs get no DHCP address and no
connection.

Seen on ubuntu1 before Docker was removed in [#60](https://github.com/ryslaw/km1/issues/60): the guest's `eth0` had
only a link-local IPv6 address, and the packet counter of the `DROP` policy went from 0 to 3520 within minutes. A
temporary rule `iptables -I DOCKER-USER -i br0 -o br0 -j ACCEPT` let the guest get an address at once. The rule was
not made permanent: Docker on ubuntu1 was only there for k3d, which nothing needed any more, so Docker was removed
instead.

## Requirements

- Ubuntu 24.04 with netplan and systemd-networkd (Ubuntu Server, no NetworkManager).
- No Docker on the host (see [Docker on the host](#docker-on-the-host)).
- `/etc/netplan/50-cloud-init.yaml` is the only file in `/etc/netplan`. A second file would be merged with the
  role's file, so the role refuses to run.
- cloud-init does not manage the network. In this repository cloud-init is disabled on both hosts, so the file
  name `50-cloud-init.yaml` is only a name.
- `host_bridge_net_address` equals `ansible_host`, so the address Ansible connects to is the address that moves
  to the bridge.
- The card `host_bridge_net_interface` exists and has a MAC address.
- Root access: every task that changes the system runs with `become: true`.
- Console access (monitor and keyboard) to the host during the first run and during tests. It is the only way in
  if both SSH and the timer fail.

## Role variables

| Variable | Default | Meaning |
|---|---|---|
| `host_bridge_name` | `br0` | Name of the bridge. |
| `host_bridge_net_interface` | none, required | Physical card that becomes the bridge's port. |
| `host_bridge_net_address` | none, required | Host address, without the mask. Must equal `ansible_host`. |
| `host_bridge_net_mask` | none, required | Prefix length, 1 to 32, as a string or number. |
| `host_bridge_net_gateway` | none, required | Default gateway. Also the target of the ping test. |
| `host_bridge_net_dns` | none, required | List of DNS servers. |
| `host_bridge_config_file` | `/etc/netplan/50-cloud-init.yaml` | The netplan file the role takes over. |
| `host_bridge_rollback_timeout` | `180` | Seconds from arming the timer to the rollback. At least 120. |
| `host_bridge_backup_dir` | `/var/lib/km1-host-bridge` | Where the previous netplan file is kept. |
| `host_bridge_rollback_unit` | `km1-host-bridge-rollback` | Name of the transient timer and its service. |
| `host_bridge_rollback_script` | `/usr/local/sbin/km1-host-bridge-rollback` | Path of the rollback script. |

In this repository the card and the address are set per host in `ansible/host_vars/ubuntu1.yml` and
`ansible/host_vars/ubuntu2.yml`. The mask, gateway and DNS are shared, in
`ansible/group_vars/hypervisors/host_bridge.yml`.

## Rolling out a change

One host at a time, with the console of that host at hand. ubuntu1 goes last: it is the control node, and a
broken network there also stops Ansible itself.

```sh
ansible-lint ansible/
ansible-playbook -l ubuntu2 ansible/hypervisors.yml --check --diff   # shows the netplan diff; the block is skipped
ansible-playbook -l ubuntu2 ansible/hypervisors.yml
ansible-playbook -l ubuntu2 ansible/hypervisors.yml                  # changed=0
```

While it runs, watch on the host's console:

```sh
watch -n1 'ip -br addr; echo; systemctl list-timers --all | grep km1'
journalctl -f -u km1-host-bridge-rollback.service
```

and from another host:

```sh
ping -O -D 192.168.100.202
```

`-O` prints a line for every packet without an answer, and `-D` prints a timestamp. Without `-O`, `ping` prints
nothing for lost packets, so a break is easy to miss.

**If something goes wrong, do nothing by hand until the timer has had time to fire** (`host_bridge_rollback_timeout`
seconds after the "Announce" message). The timer or `rescue` will undo the change.

## Recovering from the console

When the host does not answer after the timer's time:

```sh
systemctl list-timers --all | grep km1                       # is the timer still armed?
journalctl -u km1-host-bridge-rollback.service --no-pager    # did it run, and what did it print?
sudo /usr/local/sbin/km1-host-bridge-rollback                # restore the previous config now
ip -br addr; ip route
```

**The timer does not survive a reboot.** It is a transient unit, created by `systemd-run`. If the host is
restarted while the timer is armed, it comes back with the new configuration and no timer. Run the script by hand
from the console.

The script restores the state before the last change. To go back to the address on `eno1` (before this role), put
the old content into `/etc/netplan/50-cloud-init.yaml` by hand, delete `br0` with `sudo ip link delete br0`, and
run `sudo netplan apply`.

## Check mode

`--check --diff` shows the difference between the rendered template and the current file, in the task
"Preview the netplan config change", and skips the whole block. The preview task reports `changed` whenever the
files differ, in check mode and in a real run, because it always runs in check mode.

## Verifying

On the host, after a run:

```sh
ip -br addr show br0               # host address on br0
ip -br addr show eno1              # no IPv4 address
ip -br link show br0               # MAC address of eno1
bridge link                        # eno1 ... master br0 state forwarding
networkctl status br0 | grep -E 'Address|DNS|Gateway'
ip route | head -1                 # default via 192.168.100.1 dev br0
sudo netplan get                   # the merged netplan configuration
systemctl list-timers --all | grep km1   # nothing: no timer is armed
```

The rollback is tested on purpose, with the console at hand. Each test must end with the network restored, and a
normal run afterwards must report `changed=0`.

```sh
# 1. The connection stays, the network does not work: a gateway that does not exist.
#    Check first that nothing answers on the address (ping, then ip neigh shows FAILED).
#    Expected: the ping step fails, rescue rolls back, the run ends with failed=1 rescued=1.
ansible-playbook -l ubuntu2 ansible/hypervisors.yml -e host_bridge_net_gateway=192.168.100.250

# 2. The connection drops: a /32 mask leaves the host without a route to the LAN.
#    Expected: the run ends with unreachable=1, and the timer restores the network on its own.
ansible-playbook -l ubuntu2 ansible/hypervisors.yml \
  -e '{"host_bridge_net_mask": "32", "host_bridge_rollback_timeout": 120}'
```

Results on ubuntu2 (2026-12-10):

| Test | Result |
|---|---|
| First run | No lost packets in `ping`. 5 tasks changed, then `changed=0`. |
| Reboot | About 26 s without answers. After the start, `br0` is back with the same address and MAC address, `changed=0`. |
| Wrong gateway | 5 failed pings, rollback from `rescue`, `failed=1 rescued=1`. SSH stayed up during the whole run. |
| `/32` mask, timer 120 s | The run failed after 70 s with `No route to host`, then `UNREACHABLE` in `rescue`. The timer fired 120 s after it was armed, and the script took 1 s. No answers for ~120 s in total. |

Results on ubuntu1 (2026-12-11), the control node: the first run lost no packets in `ping -O` from ubuntu2, and the
k3d cluster that still ran there at the time kept running. After Docker and k3d were removed, a reboot brought
`br0` back with the same address, `FORWARD` policy `ACCEPT` and no `br_netfilter`.

### Test guests

A throwaway [CirrOS](https://download.cirros-cloud.net/) guest on each host, attached with
`virt-install … --network bridge=br0,model=virtio`, proved that VMs sit on the LAN:

| Check | Result (2026-12-11) |
|---|---|
| Guest on ubuntu2 | DHCP address from the router's pool (.44), default route via .1; reaches the gateway and both hosts |
| Guest on ubuntu1, with Docker | No IPv4 address; frames dropped by Docker's `FORWARD` policy (see [Docker on the host](#docker-on-the-host)) |
| Guest on ubuntu1, after Docker was removed | DHCP address (.45); reaches the gateway, both hosts and the internet; `FORWARD` policy counter stays at 0 |
| Guest to guest across hosts | `ping` both ways; each guest's ARP table shows the other guest's MAC address, so the traffic goes straight over the LAN |

The guests were deleted after the tests: the lab VMs are created by Terraform
([#50](https://github.com/ryslaw/km1/issues/50)).

## Dependencies

None. In this repository the role runs last in `ansible/hypervisors.yml`, after `users`, `ssh_hardening` and
`hypervisor`, so a network problem cannot block a repair of accounts, SSH or libvirt.

## Example playbook

```yaml
- name: Configure Hypervisor machines
  hosts: hypervisors
  connection: ssh
  gather_facts: false
  roles:
    - users
    - ssh_hardening
    - hypervisor
    - host_bridge
```
