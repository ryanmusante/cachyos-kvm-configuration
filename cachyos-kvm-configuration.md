# CachyOS KVM configuration for the Beelink GTR9 Pro

**Version 7.0.0 · December 6, 2026**

Build a CachyOS review guest on a GTR9 Pro, install the tools it needs, and keep a bootable copy of its clean state. The reference workload is a source review of `ry-install` and `ry-verify`. Use the **offline guest** for local work. For Claude Code, the optional configuration routes requests through a second VM that permits selected HTTPS destinations.

**Reference system.** The host is a CachyOS desktop with an AMD Ryzen AI Max+ 395, Radeon 8060S and 128 GB of installed unified memory. The initial allocation is 16 vCPUs, 32 GiB RAM and a single 60 GiB virtual disk. Read the available host memory and filesystem capacity in P0 before adopting those figures. The procedure assumes a local desktop session, a regular account authorized for system libvirt, and a clean VM with a per-domain OVMF variable store. Select an independent backup destination with room for the baseline. CachyOS documents VM compatibility issues and recommends a physical installation for general desktop use. The P4 boot and device checks establish whether this guest works on your host. [CachyOS preparation guide](https://wiki.cachyos.org/installation/installation_prepare/)

| Stage | Network access | When to move on |
| --- | --- | --- |
| Install and provision | One temporary virtio adapter backed by `passt`. Guest traffic can reach destinations available through the host. | Finish OS updates, both source checkouts and any optional client installation. |
| Establish the offline baseline | The VM has zero network adapters. Its display and QEMU guest-agent channel are still available to the host. | Check the inactive and live device lists, shut down cleanly, save the disk, XML and UEFI variables, then boot a separate restore. |
| Optional connected review | One private adapter links the review VM to an independently configured proxy VM. Only the proxy VM has an uplink. | Verify an allowed HTTPS tunnel, denied destinations and failed direct egress before signing in. |

## Phase map

Commands are **Fish**. Run each block on the **host**, **guest** or optional **proxy VM** named above it. A source file or configuration example has its own language label. An unexpected device, different storage path, failed command or mismatched expected result is a reason to inspect the current phase before continuing.

| Phase | Procedure | Completion check |
| --- | --- | --- |
| P0 | [KVM prerequisites](#p0--kvm-prerequisites) | Host advertises AMD-V and has resources for the guest and its recovery copies. |
| P1 | [Host update hygiene](#p1--host-update-hygiene) | Upgrade completes and the running kernel matches its modules. |
| P2 | [Host virtualization stack](#p2--host-virtualization-stack) | The system libvirt connection reports KVM and Q35 capabilities. |
| P3 | [VM definition](#p3--vm-definition) | The new VM boots the verified ISO with the intended disk and devices. |
| P4 | [Guest OS and virtio integration](#p4--guest-os-and-virtio-integration) | The guest boots independently from disk and responds through its guest agent. |
| P5 | [Guest workspace preparation](#p5--guest-workspace-preparation) | Both source IDs and syntax checks match. |
| P6 | [Network containment](#p6--network-containment) | The offline guest has zero NICs. Defer the optional proxy until after P9. |
| P7 | [Persistence and autostart](#p7--persistence-and-autostart) | The persistent lab guest is set to manual start. |
| P8 | [Cold baseline](#p8--cold-baseline) | A manifest covers the checked disk, domain XML and writable UEFI variables. |
| P9 | [Recovery and restore drill](#p9--recovery-and-restore-drill) | A separate copy boots and contains the expected source revisions. |

### Moving an existing 6.5 installation

First record the current guest and host configuration. Creating a new P3 disk or reapplying the example XML over an existing guest can damage an installation. Preserve important data and its current recovery materials before migrating. A new offline baseline can be taken once the guest matches P8. A standalone qcow2 with internal snapshots can supply the current state. Keep an independent snapshot-aware backup if you also need earlier restore points. External backing chains, TPM state and extra disks need a recovery procedure that covers those resources.

```fish
virsh -c qemu:///system list --all
virsh -c qemu:///system domblklist cachyos-guest --inactive --details
virsh -c qemu:///system domiflist cachyos-guest --inactive
virsh -c qemu:///system snapshot-list cachyos-guest --tree
virsh -c qemu:///system net-list --all
```

1. **Detach only this guest.** An installed guest can skip creation and ISO installation. If trusted provisioning is already complete, follow P6 to remove its existing NIC while shut off. Check the other devices against the P3 profile, especially shared filesystems, USB redirection, console listening and SPICE file transfers. An existing snapshot, TPM or custom firmware may carry state the P8 example cannot capture.
2. **Inspect the previous host hook.** Version 6.5 installed rules from `/etc/libvirt/hooks/network` that allowed forwarding from any guest on `virbr0`. Inspect the hook and the current rules by handle. Identify other guests using the bridge and preserve any unrelated hook logic. Removing the guest NIC has no effect on rules already active on the host. [libvirt hook lifecycle](https://libvirt.org/hooks.html) · [nftables rule handles](https://netfilter.org/projects/nftables/manpage.html)
3. **Retire only changes owned by the old guide.** In a maintenance window, back up the hook and firewall configuration. Remove the old hook stanza, or move the hook outside the hooks directory if the entire file came from 6.5. Reconcile its four runtime rules with your authoritative firewall configuration. Re-list the rules immediately before removing individual handles. A known-good host firewall configuration is the preferred recovery source. Coordinate a reload with other libvirt users, since a whole-ruleset reload can also clear generated rules.
4. **Review shared DNS and autostart separately.** If `default` exists, inspect its persistent XML. Remove the old GitHub-specific dnsmasq options only if you own that policy and have checked the effect on other guests. Schedule any needed network restart with all consumers. Remove legacy GitHub entries from the guest's `/etc/hosts` if they would mask P6 tests. Evaluate past group membership, daemon enablement, network autostart and the firewall backend against current host needs. P7 controls this guest's autostart.

```fish
sudo test -f /etc/libvirt/hooks/network; and sudo cat /etc/libvirt/hooks/network
sudo nft --handle list ruleset
virsh -c qemu:///system net-info default
virsh -c qemu:///system net-dumpxml default --inactive
```

When the old network is absent, the final two commands report that condition. Confirm the per-guest tests in P6 and verify service for any other users of the shared network before closing the maintenance window.

## P0 — KVM prerequisites

**Host · read-only.** This profile assumes the GTR9 Pro is the physical host, with a Ryzen AI Max+ 395 and 128 GB of installed unified memory. Size the guest against the running machine. The firmware UMA reservation and other host workloads affect available RAM.

```fish
uname -r
lscpu -e=CPU,CORE,SOCKET,ONLINE
grep -qw svm /proc/cpuinfo; and echo 'CPU advertises AMD-V'
ls -l /dev/kvm
free -h
df -hT /var/lib
```

- **CPU and firmware.** Enable **SVM Mode / AMD-V** in UEFI if it is disabled. Look for a character device at `/dev/kvm`. If it is missing, inspect `journalctl -k -b --grep='[kK][vV][mM]|[sS][vV][mM]'`. After checking firmware and that the running kernel has its modules installed, `sudo modprobe kvm_amd` loads the AMD driver for this boot. Recheck the device. P2 verifies the KVM capabilities of the system libvirt connection. [KVM FAQ](https://www.linux-kvm.org/page/FAQ)
- **IOMMU.** This guest uses emulated and virtio devices. It has no physical PCI assignment, so it requires no change to the host's IOMMU, AMD XDNA or boot parameters. Keep the existing host configuration. [Linux VFIO documentation](https://docs.kernel.org/driver-api/vfio.html)
- **Memory.** Check the **available** column before allocating 32 GiB. Leave headroom for the host desktop, GPU work and QEMU overhead. Reduce the guest allocation in P3 if needed.
- **Storage.** The working disk has **60 GiB of virtual capacity**. Allow for up to that amount of guest data, qcow2 metadata, a copy of the ISO and host free-space headroom. Budget separately for the cold baseline and the temporary restore copy in P8–P9. If several copies share a filesystem, add their space requirements. Before each copy, run `df -hT` against the actual mounted source and destination directories. A sparse disk's initial allocation can be much smaller than its eventual usage. [QEMU image documentation](https://www.qemu.org/docs/master/tools/qemu-img.html)

## P1 — Host update hygiene

**Host · system-wide package transaction.** Review the CachyOS and Arch notices for manual interventions. Before updating, check that your usual host backup or recovery path covers the root filesystem and the boot files used by this installation, including a separately mounted ESP. A full rolling upgrade can change many interdependent packages. Recovery may require the matched kernel, modules and boot files. [CachyOS release notices](https://cachyos.org/blog/) · [Arch news](https://archlinux.org/news/) · [Arch system maintenance](https://wiki.archlinux.org/title/System_maintenance)

```fish
findmnt --target /boot
sudo pacman -Syu --needed pacman-contrib
and sudo pacdiff --output
```

Review the listed configuration files and merge the changes your host needs. `--output` lists candidates. If the kernel changed, reboot at a suitable time and repeat P0. Complete a failed upgrade before installing the virtualization stack. Either a supported rolling or LTS kernel can serve this role when it supports the host hardware and passes the KVM checks. [pacdiff manual](https://man.archlinux.org/man/pacdiff.8.en)

## P2 — Host virtualization stack

**Host · package and local service changes.** Record the packages and daemon state already present. For rollback, keep services used by other VMs and remove only newly installed packages you no longer need. The pacman log identifies the transaction. Check active guests and other users of a daemon before stopping it.

```fish
pacman -Q qemu-desktop libvirt xmlstarlet virt-viewer edk2-ovmf passt qemu-img libxml2 jq
systemctl is-active libvirtd.socket libvirtd.service virtqemud.socket virtqemud.service
systemctl is-enabled libvirtd.socket libvirtd.service virtqemud.socket virtqemud.service
```

Missing packages and absent units are expected on a new host. Install the x86 desktop emulator, system hypervisor manager, XML and JSON tools for P8–P9, local display client, UEFI firmware, per-VM network helper and validation tools. An existing full QEMU installation can also provide the desktop components. Check executable ownership after installation with `pacman -Qo /usr/bin/virsh /usr/bin/virt-xml-validate /usr/bin/xmllint /usr/bin/gpg`. If you prefer a graphical management console, `virt-manager` can open the domain created in P3.

```fish
sudo pacman -Syu --needed qemu-desktop libvirt xmlstarlet virt-viewer edk2-ovmf passt qemu-img libxml2 jq
```

Rerun the two unit checks after installation. Use the host's existing daemon model. An active or enabled `virtqemud` socket/service indicates modular configuration. Use its QEMU and storage services as configured. On a modular host where only storage operations fail, inspect `systemctl status virtstoraged.socket` and start that socket if it belongs to the intended configuration. For a **fresh CachyOS installation** with neither model configured, the distribution documents the monolithic local socket. Enable it only for that case. A host with installed but stopped services may be intentionally disabled; check its configuration before selecting a daemon. [CachyOS QEMU setup](https://wiki.cachyos.org/virtualization/qemu_and_vmm_setup/) · [libvirt daemons](https://libvirt.org/daemons.html)

```fish
sudo systemctl enable --now libvirtd.socket
```

Use an authorized account in the local desktop session and authenticate at the polkit prompt if requested. Full system-libvirt management is a privileged host capability. The explicit connection URI also works when a user's default points to a session VM. This profile uses a per-VM userspace NIC during installation. It needs no libvirt NAT network, host forwarding hook or host firewall exception. If moving from 6.5, review the migration notes before retiring an old hook or restoring firewall policy. [Connection authentication](https://libvirt.org/auth.html) · [Userspace networking](https://libvirt.org/formatdomain.html#userspace-connection-using-passt)

```fish
virsh -c qemu:///system uri
virsh -c qemu:///system version
virsh -c qemu:///system domcapabilities --virttype kvm --arch x86_64 --machine q35
sudo virt-host-validate qemu
pacman -Ql edk2-ovmf | grep -E 'OVMF_(CODE|VARS)|/qemu/firmware/.*json$'
```

Confirm `qemu:///system`, a working KVM/Q35 entry, host-passthrough CPU support and EFI firmware support. Resolve KVM acceleration or device access failures before starting a VM. Assess checks about PCI assignment or confidential guests according to the features actually in use. [Domain capabilities](https://libvirt.org/formatdomaincaps.html) · [virt-host-validate](https://libvirt.org/manpages/virt-host-validate.html)

## P3 — VM definition

**Host · creates a persistent domain, one guest disk, a media copy and a writable UEFI variable store.** For a new build, use a fresh domain and disk. An existing `cachyos-guest` is an existing installation: inspect its inactive XML and storage, then use the applicable upgrade or recovery steps. Reapplying a template over a working VM can change its device identities or boot configuration. If a new build stops partway, its disk and ISO can remain on the host. Keep them until their ownership and contents are clear.

The inspected ry-install profile permits host output and established replies while dropping forwarded traffic. Those rules accommodate ordinary `passt` TCP/UDP connections because the helper opens host sockets. On a customized host, inspect `sudo nft list ruleset` for additional output restrictions. Verify guest HTTPS in P4 before starting the installer. [ry-install firewall definition](https://github.com/ryanmusante/ry-install/blob/72389257f3cfd604e6fa9fac1d21f36bb1002561/ry-install.fish#L885-L905) · [passt userspace transport](https://libvirt.org/formatdomain.html#userspace-connection-using-passt)

### Verify the installer

Download the CachyOS Desktop ISO, its matching detached signature and the published SHA-256 digest for that release. In the same Fish session, enter the ISO's absolute path. Compare the primary-key fingerprint below with CachyOS's current validation page, and compare the printed hash with the published digest. The signature check requires the named release key. The first step imports the public key from the installed CachyOS package keyring. If unavailable, the command tries the distribution's documented keyserver. Keep the official fingerprint check for either source. Proceed only after both checks succeed. [CachyOS downloads and validation](https://wiki.cachyos.org/cachyos_basic/download/) · [pacman-key export](https://man.archlinux.org/man/pacman-key.8.en) · [GnuPG signature verification](https://www.gnupg.org/documentation/manuals/gnupg/Operational-GPG-Commands.html)

```fish
read -P 'Absolute path to the CachyOS Desktop ISO: ' iso
set signer 882DCFE48E2051D48E2562ABF3B607488DB35A47
sudo pacman-key --export "$signer" | gpg --import
or gpg --keyserver hkps://keys.openpgp.org --recv-keys "$signer"
and gpg --assert-signer "$signer" --verify "$iso.sig" "$iso"
and sha256sum -- "$iso"
```

### Prepare storage

Use a **directory** storage pool targeting `/var/lib/libvirt/images`. Inspect the existing pool definitions in `virsh -c qemu:///system pool-list --all --details` and `pool-dumpxml` before choosing one. If a pool already points there, reuse it and start it if inactive. For a fresh host with no pool for that path, the following creates a transient directory pool for volume creation. The guest uses absolute file paths thereafter. When provisioning is complete, the newly created transient pool can be stopped with `virsh -c qemu:///system pool-destroy cachyos-images` once no other pool client needs it. For this directory pool, stopping removes the temporary pool definition and keeps the files. Leave pre-existing pools to their owners. [virsh storage pool and volume commands](https://libvirt.org/manpages/virsh.html#storage-pool-commands)

```fish
sudo mkdir -p /var/lib/libvirt/images
and virsh -c qemu:///system pool-create-as cachyos-images dir --target /var/lib/libvirt/images
```

Enter the actual pool name, such as `cachyos-images` or an existing `default`. Confirm its target, check available space and inspect the names before continuing. The path for the installation media below belongs to this guest.

```fish
read -P 'Directory pool name: ' pool
virsh -c qemu:///system pool-dumpxml "$pool"
sudo df -hT /var/lib/libvirt/images
virsh -c qemu:///system list --all
virsh -c qemu:///system pool-refresh "$pool"
and virsh -c qemu:///system vol-list "$pool"
```

Create the two files only if the domain and both filenames are unused. `vol-create-as` allocates the standalone qcow2 image. The copy refuses an existing media pathname. `cmp` verifies the installed copy byte for byte. If retrying, inspect existing files and resume at the incomplete step. Never repurpose an existing volume based solely on its filename.

```fish
set pool_path (virsh -c qemu:///system pool-dumpxml "$pool" | xmllint --xpath 'string(/pool[@type="dir"]/target/path)' -)
and if test "$pool_path" = /var/lib/libvirt/images
    virsh -c qemu:///system vol-create-as "$pool" cachyos-guest.qcow2 60GiB --allocation 0 --format qcow2
    and sudo cp -T --update=none-fail -- "$iso" /var/lib/libvirt/images/cachyos-guest-install.iso
    and sudo chmod 0644 /var/lib/libvirt/images/cachyos-guest-install.iso
    and sudo cmp -- "$iso" /var/lib/libvirt/images/cachyos-guest-install.iso
else
    echo 'Stop: select the directory pool targeting /var/lib/libvirt/images.' >&2
end
```

### Define the guest

Save the following **XML file** as `~/cachyos-guest-install.xml` with your text editor. It defines the VM in its temporary, **networked provisioning** state. The official CachyOS installer requires internet access. The userspace `passt` helper provides outbound access as allowed by the host, which may include LAN services. No incoming port forwarding is requested. Use this state for installation and provisioning through P5. P6 establishes the runtime network policy before workload execution. [CachyOS installation requirements](https://wiki.cachyos.org/installation/installation_prepare/) · [libvirt domain XML](https://libvirt.org/formatdomain.html) · [passt manual](https://man.archlinux.org/man/passt.1.en)

```xml
<domain type='kvm'>
  <name>cachyos-guest</name>
  <memory unit='GiB'>32</memory>
  <currentMemory unit='GiB'>32</currentMemory>
  <vcpu placement='static'>16</vcpu>
  <os firmware='efi'>
    <type arch='x86_64' machine='q35'>hvm</type>
    <firmware>
      <feature enabled='no' name='secure-boot'/>
    </firmware>
    <loader readonly='yes' type='pflash' format='raw'/>
    <nvram format='raw'/>
    <boot dev='hd'/>
    <boot dev='cdrom'/>
  </os>
  <features><acpi/><apic/></features>
  <cpu mode='host-passthrough'>
    <topology sockets='1' cores='8' threads='2'/>
  </cpu>
  <clock offset='utc'/>
  <devices>
    <controller type='scsi' index='0' model='virtio-scsi'/>
    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2' cache='writeback' io='threads' discard='unmap'/>
      <source file='/var/lib/libvirt/images/cachyos-guest.qcow2'/>
      <target dev='sda' bus='scsi'/>
    </disk>
    <disk type='file' device='cdrom'>
      <driver name='qemu' type='raw'/>
      <source file='/var/lib/libvirt/images/cachyos-guest-install.iso'/>
      <target dev='sdb' bus='sata'/>
      <readonly/>
    </disk>
    <interface type='user'>
      <model type='virtio'/>
      <backend type='passt'/>
    </interface>
    <channel type='unix'>
      <target type='virtio' name='org.qemu.guest_agent.0'/>
    </channel>
    <graphics type='spice'>
      <listen type='none'/>
      <clipboard copypaste='no'/>
      <filetransfer enable='no'/>
    </graphics>
    <video>
      <model type='virtio' heads='1' primary='yes'>
        <acceleration accel3d='no'/>
      </model>
    </video>
    <rng model='virtio'><backend model='random'>/dev/urandom</backend></rng>
    <memballoon model='virtio'/>
  </devices>
</domain>
```

| Setting | Reason and verification |
| --- | --- |
| Q35, x86-64 UEFI, Secure Boot off in the guest | The ISO boots with OVMF. Firmware autoselection follows the installed package. After definition inspect `/domain/os` for the local pflash loader and VARS path. P8 preserves the writable store. [Arch firmware package files](https://archlinux.org/packages/extra/any/edk2-ovmf/files/) · [libvirt UEFI selection](https://libvirt.org/kbase/secureboot.html) |
| 16 vCPUs, 1 socket × 8 cores × 2 threads | Guest topology describes what Linux sees. The host scheduler places the vCPU threads on available logical CPUs. This configuration reserves no physical cores. Check the allocation against P0 and verify with `lscpu` inside the installed guest. |
| Host-passthrough CPU | Suitable for a single GTR9 Pro. Check guest CPU features before selecting optimized packages. A move to a different processor, microcode or virtualization stack needs compatibility review. [libvirt CPU configuration](https://libvirt.org/formatdomain.html#cpu-model-and-topology) |
| 32 GiB RAM, virtio-scsi disk, virtio display | A 32 GiB initial allocation leaves room for an editor and builds on the reference system. The disk accepts discard requests. Threaded I/O and writeback use the host page cache and rely on guest flushes and the underlying storage for durability. |
| Local console and integration | The console connects through local libvirt graphics access. Clipboard, file transfer and 3D are disabled. The sole guest-agent channel supports host-initiated guest management. The profile includes no shared folder, USB redirection, physical device, TPM or host GPU. |

Validate the XML before defining the domain. Check the existing names first. A successful definition creates a stopped VM; it still needs to be started. Inspect the generated storage and NIC entries. Expect `sda` on the new qcow2, read-only optical media on `sdb`, and one `user` interface for provisioning. If the command encounters a collision or firmware/device error, inspect the existing domain or capabilities before proceeding.

```fish
set existing_domains (virsh -c qemu:///system list --all --name)
and if contains -- cachyos-guest $existing_domains
    echo 'Stop: cachyos-guest already exists. Inspect its definition and storage.' >&2
else
    virt-xml-validate "$HOME/cachyos-guest-install.xml" domain
    and virsh -c qemu:///system define --validate "$HOME/cachyos-guest-install.xml"
    and virsh -c qemu:///system dumpxml cachyos-guest --inactive --xpath '/domain/os'
    and virsh -c qemu:///system domblklist cachyos-guest --inactive --details
    and virsh -c qemu:///system domiflist cachyos-guest --inactive
end
```

Before the **first boot** of this new VM, confirm that the generated `<loader>` identifies a readable OVMF CODE file and that `<nvram>` shows a template and a local per-domain VARS path. A stale VARS file with the same name can survive a previous domain. The check below stops if that path already exists. Inspect any collision and choose a fresh domain-specific VARS path before provisioning. After the first boot, a VARS file at that location is expected. Open the installer from the local host desktop. A blank disk falls through to the optical boot entry. Closing the viewer leaves the VM running. Continue in the **guest** console at P4. [virsh domain commands](https://libvirt.org/manpages/virsh.html#domain-commands) · [virt-viewer manual](https://man.archlinux.org/man/virt-viewer.1.en)

```fish
set vars_path (virsh -c qemu:///system dumpxml cachyos-guest --inactive | xmllint --xpath 'string((/domain/os/nvram/source/@file | /domain/os/nvram/text()[normalize-space()])[1])' -)
and if string match -qr '^/' -- "$vars_path"; and sudo test ! -e "$vars_path"; and sudo test ! -L "$vars_path"
    virsh -c qemu:///system start cachyos-guest
    and virt-viewer --connect qemu:///system --attach cachyos-guest
else
    echo 'Stop: inspect the new domain’s NVRAM path before first boot.' >&2
end
```

## P4 — Guest OS and virtio integration

**Guest installer.** The supported path in this guide uses the temporary P3 network adapter. In the VM console, confirm the live environment booted in UEFI mode and identify the **60 GiB virtual disk**. A CD-ROM may also appear. Check the size, type and model before opening the partitioner.

```fish
test -d /sys/firmware/efi; and echo 'UEFI boot'
lsblk -o NAME,SIZE,TYPE,MODEL,FSTYPE,MOUNTPOINTS
ip -brief address
ip -4 route show default
curl --fail --show-error --silent --output /dev/null --max-time 15 https://cachyos.org/
and echo 'Guest HTTPS works'
```

**Install on the guest disk.** In Calamares select **systemd-boot**. For the reference layout choose GPT, a 2 GiB or larger FAT32 EFI System Partition mounted at `/boot` with the EFI/boot flag, and ext4 at `/` in the remaining space. Create a regular guest account. Review the installation summary in the VM console before applying it. Partitioning writes to the selected disk. The Q35 machine and Secure Boot setting belong to this VM. [CachyOS installation guide](https://wiki.cachyos.org/installation/installation_on_root/) · [CachyOS installer prerequisites](https://wiki.cachyos.org/installation/installation_prepare/)

**Host after installation.** Shut down cleanly from the guest. In the host terminal, check its state and eject the ISO from the P3 optical drive. Apply this block only after the installer reports success. It uses a state check before changing the persistent definition.

```fish
if test (env LC_ALL=C virsh -c qemu:///system domstate cachyos-guest) = 'shut off'
    virsh -c qemu:///system change-media cachyos-guest sdb --eject --config
    and virsh -c qemu:///system domblklist cachyos-guest --inactive --details
end
```

Expect the qcow2 path on `sda` and an empty source on the `sdb` CD-ROM. If the source is already empty, proceed. Boot from the installed disk and sign in at the console. [virsh change-media](https://libvirt.org/manpages/virsh.html#change-media)

```fish
virsh -c qemu:///system start cachyos-guest
and virt-viewer --connect qemu:///system --attach cachyos-guest
```

**Installed guest.** Install the QEMU guest agent while provisioning access is available. The distribution supplies the service and virtio-port udev rule. Start it now and check it again after a cold boot. The P3 display uses SPICE through the local viewer and omits the SPICE desktop agent channel. Use the guest's display settings to adjust resolution. [Arch guest-agent files](https://archlinux.org/packages/extra/x86_64/qemu-guest-agent/files/) · [QEMU guest agent](https://www.qemu.org/docs/master/interop/qemu-ga.html)

```fish
sudo pacman -Syu --needed qemu-guest-agent pciutils
and sudo systemctl start qemu-guest-agent.service
and systemctl is-active qemu-guest-agent.service
```

```fish
bootctl status
bootctl list
findmnt --mountpoint /boot
findmnt --mountpoint /
lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
lspci -nnk
ls -l /dev/virtio-ports/org.qemu.guest_agent.0
```

Confirm systemd-boot and at least one installed boot entry. Check for a separate vfat ESP at `/boot` and the guest root at `/`. To mirror the workload projects' boot layout, confirm Type #1 loader entries in `bootctl list`. Look for the virtio SCSI controller, display and provisioning NIC in the PCI listing. A SCSI disk may have an empty `TRAN` field in `lsblk`. Use the controller information and the host XML to identify its bus. If the upgrade replaced the kernel, reboot the **guest**, then repeat these checks.

**Host handshake.** With the installed guest running, the following commands query the guest agent. Expect guest OS information and the guest's interface addresses. A failed query calls for checking the named channel, device node and guest service before taking the baseline. [virsh guestinfo](https://libvirt.org/manpages/virsh.html#guestinfo)

```fish
virsh -c qemu:///system guestinfo cachyos-guest --os
virsh -c qemu:///system domifaddr cachyos-guest --source agent
```

## P5 — Guest workspace preparation

**Installed guest, regular user.** Stage the workload while the provisioning NIC is attached. Keep the source under `~/src` and reserve `~/ry-install` for the projects' runtime state. A plain invocation of the installer changes the system. The version and syntax checks below read the source without running either project. [ry-install requirements](https://github.com/ryanmusante/ry-install#requirements) · [ry-verify requirements](https://github.com/ryanmusante/ry-verify#requirements)

```fish
sudo pacman -Syu --needed git diffutils fish ripgrep
and mkdir -p -- "$HOME/src"
```

**Pinned review pair.** Both upstream projects identify this pair as **7.309.0**. Each repository has its own commit ID. For a later review, select matching release versions and record both full IDs again. The installer and verifier share settings, so comparing different revisions by version alone can give a misleading result. [Installer revision](https://github.com/ryanmusante/ry-install/commit/72389257f3cfd604e6fa9fac1d21f36bb1002561) · [Verifier revision](https://github.com/ryanmusante/ry-verify/commit/39caf4042bb16fd809f4f6ac4b010eb63b87f3b4)

```fish
function stage_review --argument-names repo revision
    set -l dir "$HOME/src/$repo"
    if test -e "$dir"; or test -L "$dir"
        printf 'Already exists. Inspect before reusing: %s\n' "$dir" >&2
        return 1
    end
    git clone --no-checkout --config user.name=Sandbox --config user.email=sandbox@kvm.invalid \
        "https://github.com/ryanmusante/$repo.git" "$dir"; or return 1
    git -C "$dir" switch --create sandbox "$revision"; or return 1
    test (git -C "$dir" rev-parse HEAD) = "$revision"; or return 1
    fish --no-config --no-execute "$dir/$repo.fish"; or return 1
    git -C "$dir" log -1 --format='%H %s'
end
stage_review ry-install 72389257f3cfd604e6fa9fac1d21f36bb1002561
and stage_review ry-verify 39caf4042bb16fd809f4f6ac4b010eb63b87f3b4
```

On a retry, inspect both checkouts first. If the installer is already staged, run only the outstanding verifier command. Preserve existing work. A fresh checkout should show the recorded commit, a local `sandbox` branch and no modified files. Save the two IDs outside the guest in your review notes for the P9 restore drill.

```fish
for repo in ry-install ry-verify
    git -C "$HOME/src/$repo" status --short --branch
    git -C "$HOME/src/$repo" rev-parse HEAD
    rg --max-count 1 'set -g VERSION ' "$HOME/src/$repo/$repo.fish"
end
```

**Optional cloud client.** Skip installation for an offline-only review. For Claude Code, download the official native installer in the guest as the regular user, inspect it, then run the inspected local file. The stable channel reduces release churn. No login is needed to stage the client. Save authentication for the restricted runtime after P9 so that reusable backup copies contain no account token. [Anthropic setup and release verification](https://code.claude.com/docs/en/setup)

```fish
set claude_setup_dir (mktemp -d)
and curl --proto '=https' --proto-redir '=https' -fsSL https://claude.ai/install.sh -o "$claude_setup_dir/install.sh"
and less -- "$claude_setup_dir/install.sh"
```

After reviewing the installer, run it from the same guest shell. Its own shebang selects the interpreter.

```fish
chmod u+x "$claude_setup_dir/install.sh"
and "$claude_setup_dir/install.sh" stable
and "$HOME/.local/bin/claude" --version
```

After the network acceptance checks and restore drill, launch a restricted cloud review from the checkout using `~/.local/bin/claude --permission-mode plan`. Keep permission prompts available. Plan mode supports source inspection and can issue exploratory commands. Review any change in mode or permissions before accepting it. Prompts and selected source material can be sent to the allowed service. The offline profile supports Git, Fish and an editor locally. [Claude Code permission modes](https://code.claude.com/docs/en/permission-modes) · [Fish syntax checking](https://fishshell.com/docs/current/cmds/fish.html)

## P6 — Network containment

The installation NIC gives the guest outbound network access. Remove it after the trusted installation, package downloads and source checkout. Use the offline configuration for the P8 baseline. Add the optional proxy link **after** the P9 recovery drill succeeds if the review needs Claude Code.

### Remove the provisioning NIC

**Host.** Shut down the guest normally. Run these checks before editing the definition.

```fish
virsh -c qemu:///system dominfo cachyos-guest
virsh -c qemu:///system domiflist cachyos-guest --inactive
virsh -c qemu:///system dumpxml cachyos-guest --inactive --xpath '/domain/devices/interface'
```

Expect `State: shut off`, `Managed save: no` and the single P3 installation interface of type `user` with backend `passt`. An older copy of the guide used a `network` interface on `default`. Record the type and MAC printed for your VM. If the VM has a managed save, resume its existing session and shut it down cleanly before editing. If several interfaces appear, identify each before proceeding.

```fish
virsh -c qemu:///system edit cachyos-guest
```

Remove the entire installation `<interface>…</interface>` element under `<devices>`. For an older guest, remove its attachment to `default` the same way. This is a per-domain operation. Confirm that the inactive definition has no NIC, then boot once and inspect the live definition.

```fish
virsh -c qemu:///system domiflist cachyos-guest --inactive
```

Proceed when the command succeeds and the table has zero interface rows.

```fish
virsh -c qemu:///system start cachyos-guest
and virsh -c qemu:///system domiflist cachyos-guest
and virsh -c qemu:///system dumpxml cachyos-guest
```

Expect zero live interface rows. In the full XML, verify the P3 local display, disk paths and guest-agent channel. Check for USB redirection, host devices, shared filesystems, vsock, network-backed character devices and custom QEMU arguments when reviewing an older VM. Any of those can provide another path across the guest boundary. An isolated libvirt bridge can also connect peers and the host. The offline profile uses no virtual network. [virsh interface and XML commands](https://libvirt.org/manpages/virsh.html#domiflist) · [libvirt network modes](https://libvirt.org/formatnetwork.html#isolated-network-config)

**Guest.** Run the following from its local console.

```fish
ip -brief link
ip -4 route show default
ip -6 route show default
```

On the clean guest, expect only loopback and no default route for either address family. Investigate any additional interface. A later guest-created software interface can exist without an uplink, so use the host-side device inventory for the decisive check. Power off the guest for the cold baseline in P8.

**Rollback for trusted maintenance.** With the guest shut off and no managed save, add the P3 installation NIC fragment back to its domain XML. Confirm its type and backend before booting. After maintenance, remove the NIC again and repeat both host checks before running the workload. Disconnecting a cable in the guest or editing its resolver merely changes guest state.

For local review, continue to [P7](#p7--persistence-and-autostart). Return here after the restore drill if the guest needs Claude Code.

### Optional connected review on one host

Use this profile when the review VM needs the Anthropic API while direct GitHub and other Internet destinations must stay blocked. A second, separately administered VM runs an explicit forward proxy. Only this proxy VM keeps its `passt` uplink. The review VM connects to it over a private Ethernet link carried between two QEMU processes on host loopback. The proxy accepts CONNECT requests for approved names on TCP 443. Its firewall drops forwarded packets. Host-local processes with access to the loopback transport are trusted. An organization with an equivalent managed proxy-only network can use that service and apply the same acceptance checks. [libvirt UDP unicast transport](https://libvirt.org/formatdomain.html#udp-unicast-tunnel) · [Claude Code network configuration](https://code.claude.com/docs/en/network-config)

| Setting | Trusted proxy VM | Review VM |
| --- | --- | --- |
| Domain | `cachyos-review-proxy` | `cachyos-guest` |
| Network devices | One uplink using P3's `passt` configuration and one private NIC | One private NIC |
| Private IPv4 | `192.168.248.1/30` | `192.168.248.2/30` |
| Private MAC | `52:54:00:58:06:01` | `52:54:00:58:06:02` |
| Host UDP port bound by QEMU | `27940` on loopback | `27941` on loopback |

**1. Prepare the proxy.** Install a fresh Linux VM using the P3–P4 procedure with the domain name `cachyos-review-proxy`. Substitute that name throughout the guards, definition, image creation and install/eject commands. Choose a new XML file, writable disk and NVRAM. If P3 stages the ISO under a guest-specific name, give the proxy its own staged copy. Let libvirt generate a new UUID. Verify both disks and NVRAM paths are distinct before first boot. A small CLI installation is sufficient. Give it no repository, cloud credentials or shared disks. This example assumes NetworkManager, nftables as the proxy VM's firewall manager, and Squid 6 or 7. Arch’s package listing shows the 7.x series. On this fresh proxy VM, install `squid` and `nftables` during a full package upgrade. Check the installed version. [Arch Squid package](https://archlinux.org/packages/extra/x86_64/squid/) · [Squid directives by version](https://www.squid-cache.org/Doc/config/http_access/)

```fish
sudo pacman -Syu --needed squid nftables
squid -v
```

Shut down both VMs cleanly. Check that the proposed private prefix does not overlap the uplink/VPN routes and that the example MACs and host UDP ports are unused. On the host, `ss -Huan 'sport = :27940 or sport = :27941'` should print no rows before first use.

**2. Wire the peers.** Use `virsh -c qemu:///system edit cachyos-review-proxy` on the host. Add this element inside its `<devices>`. The `source` port is its peer; the `local` port belongs to this process.

```xml
<interface type='udp'>
  <mac address='52:54:00:58:06:01'/>
  <source address='127.0.0.1' port='27941'>
    <local address='127.0.0.1' port='27940'/>
  </source>
  <model type='virtio'/>
</interface>
```

Boot **only the proxy VM**. Use `ip -brief link` to identify its private NIC by the MAC in the table and its uplink by the default IPv4 route. In NetworkManager's `nmtui edit`, create a manual Ethernet profile on the private NIC, enter `192.168.248.1/30`, leave gateway and DNS blank, select **Never use this network for default route**, and disable IPv6 for this profile. Activate the profile with `nmtui`. Keep automatic IPv4/DNS on the separate uplink. Verify the private address and the uplink's default route.

```fish
ip -brief address
ip -4 route show default
```

**3. Enforce the boundary inside the trusted proxy.** Save the following as `/etc/nftables.conf` **on the fresh proxy VM only**, after recording its previous contents. Replace the two example interface names with the actual names from step 2. This example assumes this disposable VM has no pre-existing firewall workload. On a previously managed proxy, integrate equivalent rules with its existing firewall manager. [nftables base chains and policies](https://netfilter.org/projects/nftables/manpage.html)

```nftables
#!/usr/bin/nft -f
# DANGER: replace firewall state only inside the fresh, dedicated proxy VM.
flush ruleset
define uplink = "enp1s0"
define private = "enp2s0"

table inet review_proxy {
    chain input {
        type filter hook input priority filter; policy drop;
        iifname "lo" accept
        iifname $uplink ct state established,related accept
        iifname $uplink udp sport 67 udp dport 68 accept
        iifname $uplink udp sport 547 udp dport 546 accept
        iifname $uplink meta l4proto ipv6-icmp accept
        iifname $private ip saddr 192.168.248.2 ip daddr 192.168.248.1 tcp dport 3128 accept
    }
    chain forward {
        type filter hook forward priority filter; policy drop;
    }
}
```

Verify kernel forwarding is disabled for both families. If necessary, set `net.ipv4.ip_forward = 0` and `net.ipv6.conf.all.forwarding = 0` in `/etc/sysctl.d/90-review-proxy.conf` and apply that file with `sudo sysctl -p /etc/sysctl.d/90-review-proxy.conf`. The forward-chain drop remains necessary even if another service later enables routing.

```fish
sysctl net.ipv4.ip_forward net.ipv6.conf.all.forwarding
sudo nft --check --file /etc/nftables.conf
```

After the syntax check succeeds, load and inspect the policy. These commands replace the disposable proxy VM's running nftables rules. The host firewall is outside this procedure.

```fish
# DANGER: run only in the fresh proxy VM after checking both interface names.
sudo systemctl enable nftables.service
sudo systemctl restart nftables.service
sudo nft list table inet review_proxy
```

**4. Set the proxy policy.** On the proxy VM, use the following as the complete `/etc/squid/squid.conf`. Preserve the packaged file separately. A permissive `http_access allow` line earlier in an existing file would win. This minimal policy targets the standalone CLI using a dedicated Anthropic API key. It checks the requested DNS name before looking up a destination and denies IP literals. Only the trusted proxy needs DNS. [Squid ACL reference](https://www.squid-cache.org/Doc/config/acl/) · [Squid rule evaluation](https://www.squid-cache.org/Doc/config/http_access/)

```conf
http_port 192.168.248.1:3128
acl review_client src 192.168.248.2/32
acl review_connect method CONNECT
acl review_tls port 443
acl review_hosts dstdomain -n api.anthropic.com platform.claude.com
acl review_private dst 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 ::1/128 fc00::/7 fe80::/10
http_access deny !review_client
http_access deny !review_connect
http_access deny !review_tls
http_access deny !review_hosts
http_access deny review_private
http_access allow review_client
http_access deny all
```

Run the checks below. Expect an active service and a listener on `192.168.248.1:3128`. Before attaching the review peer, shut down the proxy normally, boot it again and repeat the IP, forwarding, firewall, service and listener checks. If Squid starts before the private address is ready, activate the NetworkManager profile and restart Squid. Confirm these checks at each later session.

```fish
sudo squid -k parse
and sudo systemctl enable --now squid.service
and sudo systemctl restart squid.service
systemctl is-active nftables.service squid.service
ss -lnt 'sport = :3128'
```

First-run setup checks both `api.anthropic.com` and `platform.claude.com`. Subscription sign-in also uses the latter for token exchange and refresh. The browser sign-in flow uses `claude.com`, `claude.ai` and sometimes SSO, CAPTCHA or identity-provider endpoints. Prefer completing the browser step on a trusted device when the sign-in workflow offers it. Add only needed destinations to `review_hosts`, then parse and reload Squid. Keep updates in a separate trusted maintenance session. The policy excludes GitHub-hosted plugin marketplaces, release notes and optional integrations. Squid checks the requested CONNECT hostname and port. Encrypted tunnel contents and the HTTP authority sent inside are outside that check, particularly on shared hosting. An allowed API or server-side integration can receive or relay code and prompts. [Claude Code network requirements](https://code.claude.com/docs/en/network-config#network-access-requirements) · [Claude Code authentication](https://code.claude.com/docs/en/authentication) · [First-run connectivity checks](https://code.claude.com/docs/en/errors#unable-to-connect-to-anthropic-services)

**5. Connect the review VM.** After completing P8 and the P9 restore drill with the offline definition, shut down the review VM and confirm it has zero interfaces. Add this single element inside its `<devices>` with `virsh -c qemu:///system edit cachyos-guest`.

```xml
<interface type='udp'>
  <mac address='52:54:00:58:06:02'/>
  <source address='127.0.0.1' port='27940'>
    <local address='127.0.0.1' port='27941'/>
  </source>
  <model type='virtio'/>
</interface>
```

Start the review guest. Configure its private NIC in `nmtui` as in step 2, using `192.168.248.2/30`, no gateway, no DNS and disabled IPv6. On the host, `virsh -c qemu:///system domiflist cachyos-guest` and its `--inactive` form should each show exactly one `udp` NIC. On the proxy VM, recheck both forwarding values, its firewall and its listener before starting a session. [NetworkManager connection properties](https://networkmanager.dev/docs/api/latest/nm-settings-nmcli.html)

**6. Test before signing in.** In the review guest, use the IP-literal proxy URL so tests are independent of guest DNS. Each HTTPS probe prints the proxy CONNECT result, then the origin HTTP result. [curl result fields](https://curl.se/docs/manpage.html#-w)

```fish
set -l review_proxy http://192.168.248.1:3128
for site in https://api.anthropic.com/ https://platform.claude.com/ https://github.com/ https://example.org/ https://1.1.1.1/
    curl --disable --silent --show-error --max-time 12 --noproxy '' \
        --proxy "$review_proxy" --output /dev/null \
        --write-out '%{url_effective} CONNECT=%{http_connect} HTTP=%{response_code}\n' "$site"
end
ip -4 route get 1.1.1.1
ip -6 route get 2606:4700:4700::1111
curl --disable --silent --show-error --max-time 5 --noproxy '*' --output /dev/null https://1.1.1.1/
```

| Probe | Required result |
| --- | --- |
| Anthropic API and platform via proxy | Both show `CONNECT=200`, followed by a nonzero HTTPS status. A redirect or 4xx at a root URL is sufficient. |
| GitHub, an unrelated domain and an IPv4 literal via proxy | Each returns `CONNECT=403`. A timeout alone cannot verify the proxy policy. |
| Direct route lookups | Both report unreachable. |
| Direct HTTPS without proxy | Fails to connect. |

If any result differs, close the review session and inspect the host's two domain definitions and the proxy's running rules. Once the checks pass, launch Claude as the ordinary review user with the proxy variables scoped to that process. Supply only the credential intended for this review, after the P9 restore drill. Choose an authentication method compatible with the proxy policy. For a dedicated API key, provide it through the CLI's documented environment mechanism and keep it out of shell history. Run `/status` and one benign request to verify authorization separately.

```fish
set review_proxy http://192.168.248.1:3128
env https_proxy="$review_proxy" HTTPS_PROXY="$review_proxy" \
    http_proxy="$review_proxy" HTTP_PROXY="$review_proxy" no_proxy= NO_PROXY= \
    "$HOME/.local/bin/claude" --permission-mode plan
```

**Return to offline use.** Shut down the review VM cleanly. Remove its `udp` interface, repeat the inactive and live no-NIC checks, and power down the proxy VM. Recheck the selected profile after any VM definition restore.

## P7 — Persistence and autostart

**Host.** Keep this lab on manual start. A persistent libvirt domain keeps its definition across host reboots. Autostart is a separate setting. This keeps a guest with a bad boot or an unfinished experiment powered down until you choose to start it. [libvirt virsh](https://libvirt.org/manpages/virsh.html#autostart)

```fish
virsh -c qemu:///system dominfo cachyos-guest
virsh -c qemu:///system autostart --disable cachyos-guest
virsh -c qemu:///system list --all --persistent --no-autostart --name
```

Expect `cachyos-guest` in the last list. If this was an existing lab with intentional autostart, record its prior setting. After P9, restore it with `virsh -c qemu:///system autostart cachyos-guest` if needed. Reliable unattended startup also depends on the host starting its configured QEMU management daemon at boot. A socket-only configuration may first activate on a client connection. Review the daemon model from P2 before changing a service that manages other guests. [libvirt daemon guide](https://libvirt.org/daemons.html)

## P8 — Cold baseline

**Host.** Before the first workload run, save the inactive XML, the current bootable disk and the guest’s UEFI variables. The example assumes the P3 configuration and the offline state from P6. Shut down cleanly from the guest desktop. If the guest is running, you can instead issue `virsh -c qemu:///system shutdown cachyos-guest` once and monitor the console. That command only requests shutdown. A guest that stays running needs attention before any copy. Keep it powered off until the backup completes. Coordinate with other administrators and scheduled jobs for that interval. [virsh shutdown](https://libvirt.org/manpages/virsh.html#shutdown) · [QEMU offline image tools](https://www.qemu.org/docs/master/tools/qemu-img.html)

```fish
virsh -c qemu:///system domstate cachyos-guest --reason
virsh -c qemu:///system domblklist cachyos-guest --inactive --details
virsh -c qemu:///system dumpxml cachyos-guest --inactive
```

Expect a clean shutdown, one writable file-backed qcow2 disk, an empty or absent CD-ROM, a local raw UEFI variables file, and no NIC, TPM, shared directory or passthrough hardware. Check the loader and its variables template still exist on the host. Use auto-generated host socket paths for the guest agent and local console, as in P3. For a v6.5 VM with internal qcow2 snapshots, this procedure copies the current disk state. The original keeps its historical snapshots. Preserve the original image and snapshot metadata separately if you need to recover historical points. External backing chains, external data files, libvirt checkpoints, managed-save memory, custom firmware, secrets and extra devices require a matching backup procedure. If a managed-save image exists, resume it and shut down the guest normally. A qcow2 internal snapshot shares the original disk’s failure domain. An external snapshot can depend on an entire backing chain. A disk-only snapshot leaves UEFI variables outside the captured disk. [Domain firmware XML](https://libvirt.org/formatdomain.html#bios-bootloader) · [libvirt snapshot formats](https://libvirt.org/formatsnapshot.html)

Choose a writable backup location on a mounted filesystem with Unix permissions, preferably a different physical device. Use its actual mount point in the example. Check the device identity and capacity before running the copy. Do not save service tokens or signed-in cloud sessions in this baseline. Keep the backup private.

```fish
set kvm_backup_mount /mnt/vm-backup
findmnt --mountpoint "$kvm_backup_mount"
df -h "$kvm_backup_mount" /var/lib/libvirt/images
```

Run this block in one host Fish session. It uses `xmllint` (Arch package `libxml2`), `jq`, GNU coreutils, `virsh` and `qemu-img`. Each attempt uses a fresh private directory. The final `SHA256SUMS` appears only after the copies pass validation. On failure, read the last diagnostic and keep the VM powered down while investigating. Only a directory with a completed manifest is eligible for P9. On a VM created by v6.5, first bring the devices and display into the offline P3/P6 profile. The XML checks report which condition still differs.

```fish
function save_kvm_baseline --argument-names backup_mount
    set -e -g kvm_baseline
    mountpoint -q -- "$backup_mount"; or begin
        echo "Backup filesystem is not mounted at $backup_mount" >&2
        return 1
    end
    set -l conn -c qemu:///system
    set -l vm cachyos-guest
    set -l filters --all --state-shutoff --persistent --no-autostart --without-managed-save --without-checkpoint --name
    contains -- "$vm" (virsh $conn list $filters); or begin
        echo "Check power, persistence, autostart, managed-save and checkpoint state." >&2
        return 1
    end
    set -l dir (mktemp -d -- "$backup_mount/$vm.XXXXXXXX"); or return 1
    echo "Writing to $dir"
    set -l xml "$dir/domain.xml"
    virsh $conn dumpxml "$vm" --inactive > "$xml"; or return 1
    set -l disks '/domain/devices/disk'
    set -l disk_node "$disks"'[@device="disk" and @type="file" and driver/@type="qcow2" and not(readonly) and not(shareable)]'
    set -l vars_node '/domain/os/nvram[(not(@type) or @type="file") and (not(@format) or @format="raw")]'
    set -l cdrom "$disks"'[@device="cdrom" and not(source[@* or *])]'
    set -l profile "count($disks) = count($cdrom) + 1 and count($disk_node) = 1 and count($vars_node) = 1"
    set -l devices /domain/devices
    set -l known 'self::emulator or self::disk or self::controller or self::input or self::channel or self::serial or self::console or self::graphics or self::video or self::rng or self::memballoon or self::audio or self::watchdog'
    set -l agent 'channel[@type="unix" and target/@type="virtio" and target/@name="org.qemu.guest_agent.0" and not(source[@*[name()!="mode"] or *])]'
    set -l spice 'graphics[@type="spice" and not(@listen or @socket or @port!="-1" or @tlsPort!="-1" or @websocket!="-1") and count(listen)=1 and listen[@type="none" and not(@address or @network or @socket)] and clipboard/@copypaste="no" and filetransfer/@enable="no" and not(gl[@enable="yes"])]'
    set -l checks "$profile" \
        "not($devices/*[not($known)])" \
        "count($devices/channel)=1 and count($devices/$agent)=1" \
        "count($devices/graphics)=1 and count($devices/$spice)=1" \
        'not(/domain//*[namespace-uri()="http://libvirt.org/schemas/domain/qemu/1.0"] | /domain//@*[namespace-uri()="http://libvirt.org/schemas/domain/qemu/1.0"])' \
        'not(/domain/devices/*[self::serial or self::console][@type!="pty" or source[@path or @host or @service] or log])' \
        'not(/domain/devices/input[not(@type="mouse" or @type="keyboard" or @type="tablet") or source] | /domain/devices//log | /domain/devices//redirfilter)' \
        'not(/domain/devices/watchdog[not(@model="itco" and @action="reset")])' \
        'not(/domain/devices/audio[not(@type="none" or @type="spice") or *] | /domain/devices/video/model[@type!="virtio" or acceleration[@accel3d="yes" or @rendernode]])' \
        'not(/domain/devices/rng[not(@model="virtio" and backend/@model="random" and normalize-space(backend)="/dev/urandom") or backend/*])' \
        'not(/domain/devices/emulator[normalize-space()!="/usr/bin/qemu-system-x86_64"] | /domain/devices/disk/backingStore[source] | /domain/devices/disk//dataStore | /domain/devices/disk//reservations | /domain/devices/disk//auth | /domain/devices/disk//encryption)' \
        'not(/domain/devices//source/@path | /domain/devices//source/slices | /domain/devices//backenddomain | /domain//@file[not(parent::source[parent::disk[@device="disk"] or parent::nvram])])' \
        'not(/domain/os/kernel | /domain/os/initrd | /domain/os/dtb | /domain/os/shim | /domain/os/acpi | /domain/sysinfo | /domain/launchSecurity | /domain/memoryBacking/source[@type="file"] | /domain/devices//rom[@file])'
    for check in $checks
        test (xmllint --xpath "boolean($check)" "$xml") = true; or begin
            echo "Domain differs from the offline P3 profile. Failed XML check: $check" >&2
            return 1
        end
    end
    set -l disk (xmllint --xpath "string($disk_node/source/@file)" "$xml"); or return 1
    set -l nvram (xmllint --xpath "normalize-space(($vars_node/text()[normalize-space()] | $vars_node/source/@file)[1])" "$xml"); or return 1
    sudo test -f "$disk"; and sudo test -f "$nvram"; or return 1
    set -l image_info (sudo qemu-img info -f qcow2 --output=json "$disk"); or return 1
    set -l standalone '.format=="qcow2" and (has("backing-filename")|not) and (has("full-backing-filename")|not) and (."format-specific".data | type=="object" and (has("data-file")|not))'
    printf '%s\n' $image_info | jq --exit-status "$standalone" >/dev/null; or begin
        echo "Expected a standalone qcow2 without a backing file or external data file." >&2
        return 1
    end
    sudo qemu-img convert -f qcow2 -O qcow2 "$disk" "$dir/disk.qcow2"; or return 1
    sudo cp -- "$nvram" "$dir/uefi-vars.fd"; or return 1
    sudo qemu-img compare -f qcow2 -F qcow2 "$disk" "$dir/disk.qcow2"; or return 1
    sudo cmp -- "$nvram" "$dir/uefi-vars.fd"; or return 1
    sudo qemu-img check -f qcow2 "$dir/disk.qcow2"; or return 1
    contains -- "$vm" (virsh $conn list $filters); or return 1
    sudo chown -- (id -u):(id -g) "$dir/disk.qcow2" "$dir/uefi-vars.fd"; or return 1
    chmod 600 "$xml" "$dir/disk.qcow2" "$dir/uefi-vars.fd"; or return 1
    env -C "$dir" sha256sum domain.xml disk.qcow2 uefi-vars.fd > "$dir/sums.pending"; or return 1
    env -C "$dir" sha256sum --check sums.pending; or return 1
    mv -- "$dir/sums.pending" "$dir/SHA256SUMS"; or return 1
    set -g kvm_baseline "$dir"
    echo "Baseline ready: $kvm_baseline"
end
save_kvm_baseline "$kvm_backup_mount"
```

`qemu-img convert` makes an independent qcow2 containing the current guest-visible sectors. The comparison checks those sectors against the source. The consistency check verifies qcow2 structures. The manifest protects against subsequent accidental corruption of the three files. Keep a separately trusted copy of the manifest if you need protection against malicious replacement. A boot test in P9 also verifies that the disk, firmware settings and XML work together. [QEMU disk image utility](https://www.qemu.org/docs/master/tools/qemu-img.html)

## P9 — Recovery and restore drill

**Host.** Perform the drill once before the first workload and again after changes to storage or firmware. Use the same host or a compatible CPU, QEMU machine type and OVMF build. Keep the original powered off. The test creates another domain with a fresh name, UUID, disk and UEFI variables. Use a separate copy each time a known-good state is needed.

**Prepare the copy.** Use the exact directory printed by P8. In a new session, set `kvm_baseline` to that absolute path first. The default destination directories below are the local libvirt image and NVRAM directories for this setup. Confirm space on the destination filesystem. XMLStarlet reads the backed-up XML and points the new definition at the recovered files. This also works when the original disk and VARS paths no longer exist. [XMLStarlet editing guide](https://xmlstar.sourceforge.net/doc/UG/ch04s03.html) · [virsh define](https://libvirt.org/manpages/virsh.html#define)

```fish
function verify_kvm_baseline --argument-names baseline
    test -n "$baseline"; and test -f "$baseline/SHA256SUMS"; or return 1
    set -l sums (env -C "$baseline" sha256sum domain.xml disk.qcow2 uefi-vars.fd); or return 1
    printf '%s\n' $sums | cmp --silent -- - "$baseline/SHA256SUMS"; or begin
        echo "Baseline manifest differs from the expected three filenames and hashes." >&2
        return 1
    end
    echo "Verified domain.xml, disk.qcow2 and uefi-vars.fd"
end

function prepare_kvm_restore --argument-names baseline
    set -e -g kvm_restore_name
    verify_kvm_baseline "$baseline"; or return 1
    set -l conn -c qemu:///system
    set -l pool /var/lib/libvirt/images
    set -l vars_dir /var/lib/libvirt/qemu/nvram
    set -l disk (sudo mktemp --suffix=.qcow2 "$pool/cachyos-restore.XXXXXXXX"); or return 1
    set -l name (basename "$disk" .qcow2)
    set -l vars (sudo mktemp --suffix=_VARS.fd "$vars_dir/$name.XXXXXXXX"); or return 1
    set -l xml (mktemp --suffix=.xml); or return 1
    echo "Restore files: $disk  $vars  $xml"
    sudo cp --sparse=always --reflink=never -- "$baseline/disk.qcow2" "$disk"; or return 1
    sudo cp -- "$baseline/uefi-vars.fd" "$vars"; or return 1
    sudo cmp -- "$baseline/disk.qcow2" "$disk"; and sudo cmp -- "$baseline/uefi-vars.fd" "$vars"; or return 1
    set -l new_uuid (cat /proc/sys/kernel/random/uuid); or return 1
    xmlstarlet ed \
        -u /domain/name -v "$name" -u /domain/uuid -v "$new_uuid" \
        -u /domain/genid -v '' \
        -u '/domain/devices/disk[@device="disk"]/source/@file' -v "$disk" \
        -u '/domain/os/nvram[not(source)]' -v "$vars" \
        -u '/domain/os/nvram/source/@file' -v "$vars" \
        "$baseline/domain.xml" > "$xml"; or return 1
    set -l new_disk (xmllint --xpath 'string(/domain/devices/disk[@device="disk"]/source/@file)' "$xml"); or return 1
    set -l new_vars (xmllint --xpath 'normalize-space((/domain/os/nvram/text()[normalize-space()] | /domain/os/nvram/source/@file)[1])' "$xml"); or return 1
    test "$new_disk" = "$disk"; and test "$new_vars" = "$vars"; or return 1
    set -l fixed_sockets '/domain/devices/channel/source/@path | /domain/devices/graphics/@socket | /domain/devices/graphics/listen/@socket'
    test (xmllint --xpath "boolean($fixed_sockets)" "$xml") = false; or return 1
    test (xmllint --xpath 'string(/domain/name)' "$xml") = "$name"; or return 1
    set -l uuid (xmllint --xpath 'string(/domain/uuid)' "$xml"); or return 1
    test "$uuid" = "$new_uuid"; and test "$uuid" != (xmllint --xpath 'string(/domain/uuid)' "$baseline/domain.xml"); or return 1
    set -l names (virsh $conn list --all --name); or return 1
    set -l uuids (virsh $conn list --all --uuid); or return 1
    if contains -- "$name" $names; or contains -- "$uuid" $uuids
        echo "Restore identity already in use." >&2
        return 1
    end
    virsh $conn define "$xml" --validate; or return 1
    set -g kvm_restore_name "$name"
    echo "Prepared $kvm_restore_name"
end
prepare_kvm_restore "$kvm_baseline"
```

**Inspect, then boot.** Only proceed after `Prepared` prints. Compare the disk and variables paths in the inactive definition with the two new files printed above. Confirm zero interfaces, no shared folders, no host devices, no attached installation media and manual start. The firmware loader can be shared read-only. The original VM, backup and drill must have independent writable storage.

```fish
virsh -c qemu:///system domblklist "$kvm_restore_name" --inactive --details
virsh -c qemu:///system domiflist "$kvm_restore_name" --inactive
virsh -c qemu:///system dumpxml "$kvm_restore_name" --inactive
virsh -c qemu:///system dominfo "$kvm_restore_name"
```

```fish
virsh -c qemu:///system start "$kvm_restore_name"
and virt-viewer --connect qemu:///system --attach "$kvm_restore_name"
```

With the restored guest running, inspect its live definition on the **host**. Expect zero NIC rows, the new disk and UEFI variables paths, and the P3 local console and integration devices. Use the restored domain name for every P6 host check.

```fish
virsh -c qemu:///system domiflist "$kvm_restore_name"
virsh -c qemu:///system dumpxml "$kvm_restore_name"
```

In the local viewer, reach the installed desktop or login prompt. Check the guest root filesystem, UEFI boot and both P5 checkout revisions against your record. Repeat the P6 offline checks. Check once more after a normal shutdown and cold start if firmware entries were the original fault. Record the baseline path, restore domain name and test result. A successful hash alone cannot show these boot and application outcomes.

```fish
findmnt /
bootctl status
git -C ~/src/ry-install rev-parse HEAD
git -C ~/src/ry-verify rev-parse HEAD
```

| Symptom | Recovery |
| --- | --- |
| Worktree edits need to be set aside | Inside the guest, inspect `git status --short` and `git diff` in that checkout. Use `git worktree add --detach ../ry-install-review HEAD` from `~/src/ry-install` to create a clean tracked tree at the same commit. Keep the original checkout and untracked files. Use a new destination for the verifier. |
| A guest update, experiment or boot entry breaks the VM | Boot a new P9 restore from the last checked baseline. Select the new domain name in later host commands. Keep the broken disk and UEFI variables for diagnosis. |
| The network policy differs from the intended profile | Power down the guest, apply the P6 device and policy checks, then boot offline and retest. |
| The guest starts unexpectedly after a host reboot | Check this domain’s autostart flag in P7 and any host service or orchestrator that resumes saved guests. |
| Restore validation fails or the disk is full | Keep the baseline, original and emitted paths. Check the exact failure, space, image permissions and firmware compatibility before retrying with fresh destination files. |

At the end of the drill, shut down the restored guest normally. Verify its state on the host. Retain the tested copy as a recovery guest or reclaim its storage later after checking its unique name, UUID and two paths with the host inspection commands above. The original and backup remain available during that decision.

```fish
virsh -c qemu:///system domstate "$kvm_restore_name" --reason
verify_kvm_baseline "$kvm_baseline"
```

## Intended workload

Use the VM to inspect changes to the paired Fish scripts, including argument handling, Fish scoping and indexing, exit status propagation, boot-entry generation and package operations. Record the two P5 commit IDs with each review. File paths and line numbers then refer to the exact code under discussion. A syntax pass establishes that Fish can parse a file. Code paths that invoke tools, mutate the guest, or depend on devices require separate evidence. [Installer documentation](https://github.com/ryanmusante/ry-install) · [Verifier documentation](https://github.com/ryanmusante/ry-verify)

| What you need to establish | Where to check it |
| --- | --- |
| A source change parses and the paired settings agree | In either offline checkout, run `fish --no-config --no-execute` against the script. Compare the relevant values at the recorded revisions. |
| UEFI boot entries and the guest agent work after a change | Use the disposable restored VM. Reboot it and repeat the P4 and P9 checks. |
| A physical Radeon, AMD XDNA NPU, NVMe controller, Wi-Fi adapter or board-specific power setting behaves as intended | Read the relevant branch in the guest. Verify actual devices, firmware, drivers and runtime values on the corresponding physical system. The VM exposes its virtual devices. |
| A cloud review is authorized and still contained | Run the P6 proxy and direct-path checks, then issue one benign request through the authenticated client. Keep credentials out of the baseline. |
