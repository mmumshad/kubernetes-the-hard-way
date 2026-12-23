# Plan: Update the Apple Silicon build to Ubuntu 24.04 (NAT only)

## Context

The VirtualBox build moved to Ubuntu 24.04 in #377, which also changed the shared `docs/` (Calico manifest install, etcd version taken from the Kubernetes release, ed25519 SSH keys, health-endpoint checks). The Apple Silicon build uses those same docs but still launches Ubuntu 22.04 (`jammy`) VMs on Multipass, and has not been tested since. The changes in `docs/` apply to Apple Silicon without having been run there.

The CKA course's Apple Silicon kubeadm lab made the same move in kodekloudhub/certified-kubernetes-administrator-course#236, which needed two changes:
1. Launch the `24.04` image instead of `jammy`.
2. Restart `ssh` instead of `sshd`, because 24.04 has no `sshd` service. Without this, password login stays off and `ssh-copy-id` fails with `Permission denied (publickey)`.

That PR also explains why it stayed on 24.04 rather than 26.04: with Multipass 1.17, 26.04 VMs often stall for two minutes at boot waiting for an `eth0` that never appears.

This build is NAT only and stays that way. It has no bridge mode, so the CKA lab's bridge options, adapter detection and `BUILD_MODE` handling are not brought over.

**Intended outcome:** a fresh `./deploy-virtual-machines.sh` gives five Ubuntu 24.04 VMs, and following the shared docs on them produces the same working cluster as the VirtualBox build: Kubernetes v1.38.x, etcd 3.7.x, Calico, and passing smoke tests.

## Changes

### 1. `apple-silicon/deploy-virtual-machines.sh`
- `multipass launch ... jammy` becomes `multipass launch ... 24.04`. This is the one-line change from CKA#236.
- Keep everything else (VM specs, memory reduction below 15 GB, the rebuild prompt, hosts-file generation).

### 2. `apple-silicon/scripts/01-setup-hosts.sh`
- `sudo systemctl restart sshd` becomes `sudo systemctl restart ssh`. This is the same fix as `vagrant/ubuntu/ssh.sh` in #377 and CKA#236.
- Remove the duplicated `# Enable password auth in sshd ...` comment line.
- Keep `PRIMARY_IP` from the default route. With NAT the VM has a single interface, so that is correct.

### 3. Things to check on the first 24.04 boot, and fix only if they fail
- **Swap:** the bento box had swap enabled, which stopped kubelet. Multipass cloud images normally have none. Check `swapon --show` on a worker. If there is swap, add the same three lines used in `vagrant/ubuntu/setup-kernel.sh` (`swapoff -a`, comment out swap in fstab, delete the swap file) to `01-setup-hosts.sh`.
- **Execute bit after `multipass transfer`:** open PR #371 says `multipass exec $node -- /tmp/01-setup-hosts.sh` fails because the transferred file is not executable. If that happens, run it as `bash /tmp/01-setup-hosts.sh`, which is simpler than #371's `chmod` and doesn't depend on the bit. Then close #371 as superseded. If it doesn't happen, close #371 with a note that it couldn't be reproduced.
- **Interface name:** CKA#236 found no `eth0` rename problem on 24.04. Confirm `ip route` shows one default route and that `PRIMARY_IP` in `/etc/environment` is the VM's 192.168.64.x address.

### 4. `apple-silicon/scripts/02-setup-kernel.sh`
Nothing references it: the deploy script doesn't run it, and doc 09 already loads the modules and sets the sysctls on the workers. Leave it unchanged and mention it in the PR as dead code, following the "don't delete pre-existing dead code" rule.

### 5. Docs
- `apple-silicon/docs/01-prerequisites.md`: say the VMs run Ubuntu 24.04 LTS, and add a "last tested with Multipass x.y, macOS x.y, Mx Mac" line like the one #377 added for VirtualBox.
- `README.md`: the "Cluster Details" line currently says Ubuntu 24.04 "on VirtualBox". Change it to cover both builds.
- Shared `docs/`: no changes expected. Re-check that the Multipass notes still read correctly against what the VMs actually do: doc 03 (user `ubuntu`, password `ubuntu`), doc 04 (192.168.64.x addresses) and doc 08 (`multipass shell`).

### Out of scope (follow-ups to raise separately)
- **VirtualBox `cert_verify.sh` bug, found while planning:** `vagrant/ubuntu/cert_verify.sh` line 11 reads `PRIMARY_IP` from interface `enp0s8`, but the bento 24.04 box calls it `eth1`. So `PRIMARY_IP` is empty and the etcd and kube-apiserver unit checks in options 3 and 4 will report a mismatch on VirtualBox. Fix this in a small separate PR: read `PRIMARY_IP` from the environment, which provisioning already sets on both builds, instead of looking at an interface. That would also make the two `cert_verify.sh` copies identical (the Apple Silicon copy differs only on that line).
- Open PR #364, which rewrites the deploy script in Python, is a separate design decision.

## Files to change
- `apple-silicon/deploy-virtual-machines.sh`
- `apple-silicon/scripts/01-setup-hosts.sh`
- `apple-silicon/docs/01-prerequisites.md`
- `README.md`
- Possibly more `01-setup-hosts.sh` changes, depending on the step 3 checks

## Verification
This needs an Apple Silicon Mac with Multipass and jq. It can't run on the Windows host used so far.

1. From a clean state (`./delete-virtual-machines.sh`, then remove the stale entries from `/var/db/dhcpd_leases`), run `./deploy-virtual-machines.sh`. It should finish with no errors and with five VMs in `multipass list`.
2. On each VM, check:
   - `lsb_release -d` shows Ubuntu 24.04;
   - `/etc/environment` has `PRIMARY_IP` (192.168.64.x) and `ARCH=arm64`;
   - `swapon --show` is empty;
   - `/etc/hosts` lists all five VMs.
3. Build the cluster. Run `python3 tools/lab-script-generator.py` to regenerate `quick-steps/`, then run each `N-<hosts>.sh` on the hosts named in its file name, for example by piping it to `multipass exec <host> -- bash -s`. This runs exactly the doc commands, as was done for VirtualBox. As a spot check, also run the doc 03 SSH steps by hand, checking that `ssh-copy-id` works with password `ubuntu`.
4. Expected results:
   - doc 07: `Kubernetes v1.38.x recommends etcd v3.7.x` and both members started;
   - doc 08: the new `/readyz` and `/healthz` checks print `ok` on both controlplanes;
   - doc 13: `calico-node` rolled out, with node IPs on 192.168.64.x;
   - both nodes Ready, as `arm64` and Ubuntu 24.04;
   - all doc 16 smoke tests pass, including NodePort `curl` from both workers.
5. Commit on a branch, open a PR that references CKA#236 and lists what was tested (Mac model, macOS, Multipass version), and close or comment on #371 according to the result of step 3.
