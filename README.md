# CachyOS KVM configuration for the Beelink GTR9 Pro

**Version 7.0.0 · December 6, 2026**

Build a CachyOS guest for reviewing `ry-install` and `ry-verify`. Install with temporary network access, disconnect the VM, make a cold backup and boot a separate restored copy. An optional proxy VM adds restricted access for Claude Code after the restore drill.

**[Open the configuration guide](cachyos-kvm-configuration.md)** · [Phase map](cachyos-kvm-configuration.md#phase-map) · [Migrate a 6.5 installation](cachyos-kvm-configuration.md#moving-an-existing-65-installation) · [Version history](CHANGELOG.md)

## Before you start

- **Host.** CachyOS on a Beelink GTR9 Pro, AMD-V enabled and a working `/dev/kvm`. The reference build uses 16 vCPUs and 32 GiB of guest RAM. Check available memory after the host’s UMA reservation.
- **Storage.** Allow for a 60 GiB virtual disk, the ISO, a cold backup and a separate restore copy. Budget each filesystem independently. The guide uses a mounted backup volume with Unix permissions.
- **Access.** Use a local desktop, Fish and an account authorized for `qemu:///system`. The normal CachyOS installer downloads packages. The optional cloud profile also needs a second VM and credentials for the selected service. [CachyOS installation requirements](https://wiki.cachyos.org/installation/installation_prepare/)
- **Existing guest.** Start with the migration section. It covers the former shared network, firewall hook, DNS overrides and existing snapshots.

## Procedure

| Phases | Actions | Where to verify |
| --- | --- | --- |
| P0–P3 | Check resources, update the host, install libvirt and define the VM with its local console and verified ISO. | [Host checks](cachyos-kvm-configuration.md#p0--kvm-prerequisites) · [VM definition](cachyos-kvm-configuration.md#p3--vm-definition) |
| P4–P5 | Install systemd-boot on the guest disk, eject the ISO, verify the guest agent and stage the two source commits. | [Guest installation](cachyos-kvm-configuration.md#p4--guest-os-and-virtio-integration) · [Workspace](cachyos-kvm-configuration.md#p5--guest-workspace-preparation) |
| P6–P7 | Remove the provisioning NIC, check both live and persistent state, and set the guest to manual start. | [Network checks](cachyos-kvm-configuration.md#p6--network-containment) · [Persistence](cachyos-kvm-configuration.md#p7--persistence-and-autostart) |
| P8–P9 | Save the disk, domain XML and UEFI variables. Validate their contents and boot a separately named restore. | [Cold baseline](cachyos-kvm-configuration.md#p8--cold-baseline) · [Restore drill](cachyos-kvm-configuration.md#p9--recovery-and-restore-drill) |
| Optional, after P9 | Connect the review VM to a trusted proxy VM. Verify allowed and denied requests before authenticating. | [Connected review](cachyos-kvm-configuration.md#optional-connected-review-on-one-host) |

## Workload boundaries

The guest can parse Fish, compare source revisions and exercise guest UEFI and virtio behavior. Radeon 8060S, AMD XDNA, board firmware, physical NVMe and Wi-Fi checks require corresponding physical devices. A clean baseline contains the two pinned checkouts and excludes cloud login credentials. [Workload checks](cachyos-kvm-configuration.md#intended-workload)

## Release verification

| Check | Observed result |
| --- | --- |
| Fish and Git | All 47 Fish command blocks and both pinned source files parsed with Fish 3.6.0, 4.0.2 and 4.9.3. The checkout procedure fetched both specified commits and refused to overwrite a populated checkout. |
| Domain XML | The installation definition and both private-link interface examples validated against the libvirt 12.7.0 and 12.10.0 domain schemas. |
| Firewall and proxy | Linux 6.12 under QEMU software emulation loaded the nftables policy. With Squid 6.13 and controlled TLS origins, both approved hostnames produced successful tunnels. GitHub, an unrelated hostname and an IP literal received HTTP 403 from the proxy. Direct IPv4 and IPv6 route lookups failed. |
| Recovery checks | All 26 cases passed, including missing original files, a legacy internal snapshot, incomplete or altered manifests, damaged copies, external backing files and unintended guest devices. |
| UEFI recovery | A Q35/OVMF test guest wrote a nonvolatile EFI variable. A separate restored qcow2 and variables file booted and read that value after the fixture's original paths were removed. The restore harness simulated libvirt inventory and registration. |

The physical GTR9 Pro, a full CachyOS installation and an authenticated Claude session remain site-specific checks. Use the phase completion criteria to record results for the host where the guide is deployed.
