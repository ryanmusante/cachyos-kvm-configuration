# CachyOS KVM configuration for the Beelink GTR9 Pro

**Version 7.2.0 · December 7, 2026**

Build an offline CachyOS VM for reviewing `ry-install` and `ry-verify`. Use temporary network access to install the guest and stage the two source revisions. Then remove the network adapter, make a cold backup and boot a separate restore. The optional Claude Code profile adds a second VM that proxies approved HTTPS requests.

## Start here

| Starting point | Guide section |
| --- | --- |
| New VM on a CachyOS host | [P0 · Check KVM and host capacity](cachyos-kvm-configuration.pdf#page=3) |
| Existing 6.5 installation with a shared network or firewall hook | [Migrate the existing installation](cachyos-kvm-configuration.pdf#page=2) |
| Existing offline guest ready for backup | [P7 · Confirm manual start](cachyos-kvm-configuration.pdf#page=13), then [P8 · Create a cold baseline](cachyos-kvm-configuration.pdf#page=14) |
| Trusted baseline ready for a boot test | [P9 · Restore to a separate guest](cachyos-kvm-configuration.pdf#page=16) |
| Tested restore that needs approved cloud access | [Optional connected review](cachyos-kvm-configuration.pdf#page=18) |

## Reference configuration

| Resource | Assumption |
| --- | --- |
| Host | CachyOS, AMD-V enabled, a working `/dev/kvm`, a local desktop console, Fish, `sudo` and permission to manage `qemu:///system`. |
| Review VM | Q35, OVMF, 16 vCPUs, 32 GiB RAM and a 60 GiB virtual disk. Size RAM against the host’s available memory after its UMA reservation. |
| Storage | Budget for the installed disk, ISO, temporary conversion under `/var/tmp`, independent backup volume and separate restore. Add requirements for copies on the same filesystem. The backup volume must support Unix permissions. |
| Review source | Both scripts declare version **7.309.0**. [P5 describes how to verify each checkout](cachyos-kvm-configuration.pdf#page=11). |
| Optional proxy | A second VM uses two vCPUs, 4 GiB RAM, its own disk and writable UEFI variables. Only the proxy keeps an Internet uplink during connected review. |

## Using the guide

Follow the [phase map](cachyos-kvm-configuration.pdf#page=2) for a new build. Each phase identifies the machine to use and the result to check. The [workload table](cachyos-kvm-configuration.pdf#page=17) distinguishes tests the VM can run from checks that require the physical Radeon GPU, AMD XDNA NPU, NVMe controller or Wi-Fi adapter.

### Using the Fish companion

Open the [PDF guide](cachyos-kvm-configuration.pdf) and keep the [Fish companion](cachyos-kvm-configuration.fish) alongside it. Each Fish step in the guide identifies its selector and the machine where it belongs. XML, nftables and Squid configuration examples are in the PDF.

From the directory containing the companion, list its steps and preview the read-only P0 hardware checks.

```fish
fish ./cachyos-kvm-configuration.fish --list
fish ./cachyos-kvm-configuration.fish --show fish-003
```

At the host's Fish prompt, run those checks with the following command. Use the selector printed in the guide for each subsequent step. Sourcing a step in the same shell makes its variables and functions available to later steps. Starting a new terminal requires the phase's documented resume procedure.

```fish
source ./cachyos-kvm-configuration.fish fish-003
```

Keep a local copy on each machine that uses the script. Stage it on the installed review guest during provisioning, before removing its adapter in P6. A directory such as `~/kvm-guide/` keeps it outside the two source checkouts. A cold backup taken afterward includes that copy for the P9 restore drill. Stage a separate copy on the optional proxy when provisioning it. The live installer's filesystem is temporary.

If Fish is missing, open the companion in a text editor or preview the required listing on a machine that has Fish. Use the standalone host bootstrap commands in steps `fish-003` through `fish-005`, the live ISO probes in `fish-021` and the installed guest bootstrap in `fish-023` and `fish-024` on their respective machines. Read the guide's mount and target checks before running any package transaction.

For P8 and P9, load the recovery helpers in the host's current Fish session. This step defines the functions. The guide calls the backup and restore operations separately.

```fish
source ./cachyos-kvm-configuration.fish recovery-functions
```

## Verification

The 7.2.0 extraction checks are recorded in the [changelog](CHANGELOG.md). Earlier release testing covered the following exercises.

- **Commands and configuration.** Every Fish listing parsed under Fish 3.6.0 and 4.9.3. The full guest XML and both private network interfaces passed libvirt domain schema validation.
- **Network policy.** Two emulated guests exchanged traffic across the documented private UDP link. The proxy reached both approved test origins over TLS. It returned explicit denials for disallowed hosts and ports. The IPv4 and IPv6 direct-route probes failed as expected.
- **Recovery.** A Q35/OVMF test guest booted from an independently restored qcow2 and read a variable from the recovered OVMF store. The original writable paths were unavailable. A fresh variables file gave the expected negative-control result.

Physical KVM acceleration, a complete CachyOS installation on the GTR9 Pro and an authenticated Claude Code request require on-site verification. The [7.1.0 audit and version history](CHANGELOG.md) records the input coverage, corrections and test boundaries for those earlier exercises.

[MIT License](LICENSE)
