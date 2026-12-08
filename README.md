# CachyOS KVM configuration for the Beelink GTR9 Pro

**Version 7.1.0 · December 7, 2026**

Build an offline CachyOS VM for reviewing `ry-install` and `ry-verify`. Use temporary network access to install the guest and stage the two source revisions. Then remove the network adapter, make a cold backup and boot a separate restore. The optional Claude Code profile adds a second VM that proxies approved HTTPS requests.

## Start here

| Starting point | Guide section |
| --- | --- |
| New VM on a CachyOS host | [P0 · Check KVM and host capacity](cachyos-kvm-configuration.md#p0--kvm-prerequisites) |
| Existing 6.5 installation with a shared network or firewall hook | [Migrate the existing installation](cachyos-kvm-configuration.md#moving-an-existing-65-installation) |
| Existing offline guest ready for backup | [P7 · Confirm manual start](cachyos-kvm-configuration.md#p7--persistence-and-autostart), then [P8 · Create a cold baseline](cachyos-kvm-configuration.md#p8--cold-baseline) |
| Trusted baseline ready for a boot test | [P9 · Restore to a separate guest](cachyos-kvm-configuration.md#p9--recovery-and-restore-drill) |
| Tested restore that needs approved cloud access | [Optional connected review](cachyos-kvm-configuration.md#optional-connected-review-on-one-host) |

## Reference configuration

| Resource | Assumption |
| --- | --- |
| Host | CachyOS, AMD-V enabled, a working `/dev/kvm`, a local desktop console, Fish, `sudo` and permission to manage `qemu:///system`. |
| Review VM | Q35, OVMF, 16 vCPUs, 32 GiB RAM and a 60 GiB virtual disk. Size RAM against the host’s available memory after its UMA reservation. |
| Storage | Budget for the installed disk, ISO, temporary conversion under `/var/tmp`, independent backup volume and separate restore. Add requirements for copies on the same filesystem. The backup volume must support Unix permissions. |
| Review source | Both scripts declare version **7.309.0**. [P5 records the independent Git commits](cachyos-kvm-configuration.md#p5--guest-workspace-preparation). |
| Optional proxy | A second VM uses two vCPUs, 4 GiB RAM, its own disk and writable UEFI variables. Only the proxy keeps an Internet uplink during connected review. |

## Using the guide

Follow the [phase map](cachyos-kvm-configuration.md#phase-map) for a new build. Each phase identifies the machine to use and the result to check. The [recovery functions](cachyos-kvm-configuration.md#recovery-functions) are included in the guide for use from a host Fish shell. The [workload table](cachyos-kvm-configuration.md#intended-workload) distinguishes tests the VM can run from checks that require the physical Radeon GPU, AMD XDNA NPU, NVMe controller or Wi-Fi adapter.

## Verification for this release

- **Commands and configuration.** Every Fish listing parsed under Fish 3.6.0 and 4.9.3. The full guest XML and both private network interfaces passed libvirt domain schema validation.
- **Network policy.** Two emulated guests exchanged traffic across the documented private UDP link. The proxy reached both approved test origins over TLS. It returned explicit denials for disallowed hosts and ports. The IPv4 and IPv6 direct-route probes failed as expected.
- **Recovery.** A Q35/OVMF test guest booted from an independently restored qcow2 and read a variable from the recovered OVMF store. The original writable paths were unavailable. A fresh variables file gave the expected negative-control result.

Physical KVM acceleration, a complete CachyOS installation on the GTR9 Pro and an authenticated Claude Code request require on-site verification. The [7.1.0 audit and version history](CHANGELOG.md) records the input coverage, corrections and test boundaries.

[MIT License](LICENSE)
