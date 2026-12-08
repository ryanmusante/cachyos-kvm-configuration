# CachyOS KVM configuration for the Beelink GTR9 Pro

**Version 7.1.0 · December 7, 2026**

Build a CachyOS review guest on a GTR9 Pro, install the tools it needs, and keep a bootable copy of its clean state. The reference workload is a source review of `ry-install` and `ry-verify`. Use the **offline guest** for local work. For Claude Code, the optional configuration routes requests through a second VM that permits selected HTTPS destinations.

[Phase map](#phase-map) · [6.5 migration](#moving-an-existing-65-installation) · [Restore drill](#p9--recovery-and-restore-drill) · [Optional connected review](#optional-connected-review-on-one-host) · [Recovery functions](#recovery-functions)

**Reference system.** The host is a CachyOS desktop with an AMD Ryzen AI Max+ 395, Radeon 8060S and 128 GB of installed unified memory. The initial allocation is 16 vCPUs, 32 GiB RAM and a single 60 GiB virtual disk. Check available memory and storage in P0 before adopting those figures. Use a local desktop account with `sudo` and system libvirt access. Select an independent backup destination.

CachyOS documents VM compatibility issues. Use the P4 disk-boot and device checks to establish whether the installed guest works on this host. [CachyOS preparation guide](https://wiki.cachyos.org/installation/installation_prepare/)

| Stage | Network access and completion check |
| --- | --- |
| Installation · P0–P5 | One temporary `passt` adapter provides host-permitted network access. Finish updates, both checkouts and any optional client installation. |
| Offline baseline · P6–P9 | Remove the adapter. Check the inactive and live definitions, save the cold guest and boot a separate restore. The local console and guest-agent channel remain available. |
| Connected review · optional | Give the tested restore one private link to the proxy. Verify approved TLS requests, explicit denials and failed direct routes before authenticating. |

## Phase map

Commands are **Fish**. Run each block on the **host**, **guest** or optional **proxy VM** named above it. From a different host shell, enter `fish` and wait for its prompt before pasting Fish code. If Fish is missing, the P0 probes and the P1 package command also run as standalone commands in the usual CachyOS login shell. P1 installs Fish. P4 explains the live ISO and newly installed guest separately. Keep the host Fish session open through P4. Inspect each completion check before moving on. Investigate a failed command, unexpected device or unrecognized path in that phase.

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
| P8 | [Cold baseline](#p8--cold-baseline) | The manifest covers the disk, domain XML, writable UEFI variables and firmware digest record. |
| P9 | [Recovery and restore drill](#p9--recovery-and-restore-drill) | A separate copy boots and contains the expected source revisions. |

### Moving an existing 6.5 installation

First record the current guest and host configuration. Creating a new P3 disk or reapplying the example XML over an existing guest can damage an installation. Preserve important data and its current recovery materials before migrating. A new offline baseline can be taken once the guest matches P8. A standalone qcow2 with internal snapshots can supply the current state. Keep an independent snapshot-aware backup if you also need earlier restore points. External backing chains, TPM state and extra disks need a recovery procedure that covers those resources.

```fish
virsh -c qemu:///system list --all
virsh -c qemu:///system domblklist cachyos-guest --inactive --details
virsh -c qemu:///system domiflist cachyos-guest --inactive
virsh -c qemu:///system dominfo cachyos-guest
virsh -c qemu:///system dumpxml cachyos-guest --inactive
virsh -c qemu:///system snapshot-list cachyos-guest --tree
virsh -c qemu:///system checkpoint-list cachyos-guest --tree
virsh -c qemu:///system net-list --all
```

1. **Detach only this guest.** An installed guest can skip creation and ISO installation. Check both the active and inactive definitions while an existing guest is running. If trusted provisioning is already complete, shut down cleanly and follow P6 to remove its existing NIC. Check the other devices against the P3 profile, especially shared filesystems, USB redirection, console listening and SPICE file transfers. An existing snapshot, TPM or custom firmware may carry state the P8 example cannot capture.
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
grep -m1 -ow svm /proc/cpuinfo
stat --format='%F %A %n' /dev/kvm
free -h
df -hT /var/lib
```

- **CPU and firmware.** Enable **SVM Mode / AMD-V** in UEFI if it is disabled. Look for a character device at `/dev/kvm`. If it is missing, inspect `journalctl -k -b --grep='[kK][vV][mM]|[sS][vV][mM]'`. After checking firmware and that the running kernel has its modules installed, `sudo modprobe kvm_amd` loads the AMD driver for this boot. Recheck the device. P2 verifies the KVM capabilities of the system libvirt connection. [KVM FAQ](https://www.linux-kvm.org/page/FAQ)
- **IOMMU.** This guest uses emulated and virtio devices. It has no physical PCI assignment, so it requires no change to the host's IOMMU, AMD XDNA or boot parameters. Keep the existing host configuration. [Linux VFIO documentation](https://docs.kernel.org/driver-api/vfio.html)
- **Memory.** Check the **available** column before allocating 32 GiB. Leave headroom for the host desktop, GPU work and QEMU overhead. Reduce the guest allocation in P3 if needed.
- **Storage.** The working disk has **60 GiB of virtual capacity**. Allow for up to that amount of guest data, qcow2 metadata, a copy of the ISO and host free-space headroom. Budget separately for the conversion under `/var/tmp`, the independent cold baseline and the restore copy in P8–P9. If several copies share a filesystem, add their space requirements. Before each copy, run `df -hT` against the actual mounted source and destination directories. A sparse disk's initial allocation can be much smaller than its eventual usage. [QEMU image documentation](https://www.qemu.org/docs/master/tools/qemu-img.html)

## P1 — Host update hygiene

**Host · system-wide package transaction.** Review the CachyOS and Arch notices for manual interventions. Before updating, check that your usual host backup or recovery path covers the root filesystem and the boot files used by this installation, including a separately mounted ESP. A full rolling upgrade can change many interdependent packages. Recovery may require the matched kernel, modules and boot files. [CachyOS release notices](https://cachyos.org/blog/) · [Arch news](https://archlinux.org/news/) · [Arch system maintenance](https://wiki.archlinux.org/title/System_maintenance)

```fish
findmnt --fstab --evaluate -o TARGET,SOURCE,FSTYPE
findmnt -o TARGET,SOURCE,FSTYPE,OPTIONS
```

Match each configured boot mount to its live mount and device. On the reference host, `findmnt --mountpoint /boot` must show the expected vfat ESP. For a host that mounts the ESP at `/efi` or `/boot/efi`, check that mountpoint. Resolve any missing or incorrect boot mount before the package transaction.

```fish
# DANGER: this upgrades the host. Confirm its boot mounts and recovery path first.
sudo pacman -Syu --needed pacman-contrib fish
```

After a successful upgrade, start `fish` if you are using another shell. After a reboot, enter `fish` again if needed. In Fish, list pending configuration merges.

```fish
sudo pacdiff --output
```

Review the listed configuration files and merge the changes your host needs. `--output` lists candidates. If the kernel changed, reboot into the intended installed kernel and repeat P0. Run `uname -r` and `modinfo -k (uname -r) -F filename kvm_amd` to check the AMD KVM module for the running kernel. On a modular CachyOS kernel, expect a path under its release-specific modules tree. Complete a failed upgrade before installing the virtualization stack. Either a supported rolling or LTS kernel can serve this role when it supports the host hardware and passes the KVM checks. [pacdiff manual](https://man.archlinux.org/man/pacdiff.8.en)

## P2 — Host virtualization stack

**Host · package and local service changes.** Record the packages and daemon state already present. For rollback, keep services used by other VMs and remove only newly installed packages you no longer need. The pacman log identifies the transaction. Check active guests and other users of a daemon before stopping it.

```fish
pacman -Q qemu-desktop libvirt xmlstarlet virt-viewer edk2-ovmf passt qemu-img libxml2 jq gnupg
systemctl is-active libvirtd.socket libvirtd.service virtqemud.socket virtqemud.service virtstoraged.socket virtproxyd.socket
systemctl is-enabled libvirtd.socket libvirtd.service virtqemud.socket virtqemud.service virtstoraged.socket virtproxyd.socket
```

Missing packages and absent units are expected on a new host. Install the x86 desktop emulator, system hypervisor manager, XML and JSON tools for P8–P9, local display client, UEFI firmware, per-VM network helper and validation tools. An existing full QEMU installation can also provide the desktop components. Check executable ownership after installation with `pacman -Qo /usr/bin/virsh /usr/bin/virt-xml-validate /usr/bin/xmllint /usr/bin/gpg`. If you prefer a graphical management console, `virt-manager` can open the domain created in P3.

```fish
# DANGER: this transaction can upgrade the host. Check its P1 boot mounts first.
sudo pacman -Syu --needed qemu-desktop libvirt xmlstarlet virt-viewer edk2-ovmf passt qemu-img libxml2 jq gnupg
```

Review this transaction for kernel or boot changes. Repeat the P1 reboot and module checks if needed.

Rerun the two unit checks after installation. Use the host's existing daemon model. An active or enabled `virtqemud` socket/service indicates modular configuration. Use its QEMU and storage services as configured. On a modular host where only storage operations fail, inspect `systemctl status virtstoraged.socket` and start that socket if it belongs to the intended configuration.

For a **fresh CachyOS installation** with neither model configured, the distribution documents the monolithic local socket. Enable it only for that case. If both families are configured or a partial modular stack is present, determine the intended model before activating more units. Stopped or disabled services may reflect an intentional local policy. Check the configuration before selecting a daemon. [CachyOS QEMU setup](https://wiki.cachyos.org/virtualization/qemu_and_vmm_setup/) · [libvirt daemons](https://libvirt.org/daemons.html)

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

The `passt` helper opens host sockets for guest TCP and UDP. Host output rules, routing, DNS and upstream policy affect installer access. Compare `sudo nft list ruleset` with the pinned source if this host uses the ry-install firewall. Verify guest HTTPS in P4 before starting the installer. [ry-install firewall definition](https://github.com/ryanmusante/ry-install/blob/72389257f3cfd604e6fa9fac1d21f36bb1002561/ry-install.fish) · [passt userspace transport](https://libvirt.org/formatdomain.html#userspace-connection-using-passt)

### Verify the installer

**Host.** Get the Desktop ISO, its matching `.iso.sig`, and the published SHA-256 digest for that exact release. Copy the 64 hexadecimal characters from the official page or the matching `.iso.sha256` file. Confirm that CachyOS still publishes the primary-key fingerprint shown below. If it changes, verify the new key through current distribution instructions. [CachyOS downloads and signatures](https://wiki.cachyos.org/cachyos_basic/download/) · [GnuPG signer assertion](https://www.gnupg.org/documentation/manuals/gnupg/GPG-Configuration-Options.html)

```fish
function verify_cachyos_iso
    set -eg kvm_iso_path
    set -eg kvm_iso_digest
    set -eg kvm_prepared_vm
    set -eg kvm_new_uuid
    read -l -P 'Absolute path to Desktop ISO: ' iso; or return 1
    read -l -P 'Published SHA-256 for this ISO: ' expected; or return 1
    string match -qr '^/' -- "$iso"; and test -f "$iso"; and test -r "$iso.sig"; or return 1
    string match -qr '^[A-Fa-f0-9]{64}$' -- "$expected"; or return 1
    set expected (string lower -- "$expected")
    set -l signer 882DCFE48E2051D48E2562ABF3B607488DB35A47
    if not gpg --list-keys "$signer" >/dev/null 2>&1
        sudo pacman-key --export "$signer" | gpg --import
        or gpg --keyserver hkps://keys.openpgp.org --recv-keys "$signer"
        or return 1
    end
    gpg --batch --assert-signer "$signer" --verify "$iso.sig" "$iso"; or return 1
    set -l result (sha256sum < "$iso"); or return 1
    if test "$result" != "$expected  -"
        echo 'SHA-256 differs from the published digest.' >&2
        return 1
    end
    set -g kvm_iso_path "$iso"
    set -g kvm_iso_digest "$expected"
    echo "Verified CachyOS ISO: $iso"
end
verify_cachyos_iso
```

### Prepare storage

**Check ownership, including missing files.** Inventory every active guest and every persistent definition. A powered-down guest can still own a missing disk, backing image or VARS path. Resolve pool/volume references with `virsh vol-path` and inspect alternate paths to the same storage. Include manually started QEMU processes and storage managed outside this libvirt connection in your ownership check. Reserve the new disk, media and VARS names after confirming no other guest or recovery workflow claims them.

```fish
function inventory_lab_storage
    set -l conn -c qemu:///system
    for view in live persistent
        set -l filters --uuid
        set -l xml_flags
        if test "$view" = persistent
            set -a filters --all --persistent
            set xml_flags --inactive
        end
        set -l guests (virsh $conn list $filters); or return 1
        for guest in $guests
            printf '\n%s %s ' "$view" "$guest"
            virsh $conn domname "$guest"; or return 1
            virsh $conn dumpxml "$guest" $xml_flags; or return 1
        end
    end
end
inventory_lab_storage
```

Use a **directory** storage pool targeting `/var/lib/libvirt/images`. List pools with `virsh -c qemu:///system pool-list --all --details` and inspect a candidate with `virsh -c qemu:///system pool-dumpxml POOL`. Substitute its actual name for `POOL`.

| Pool state now | Action |
| --- | --- |
| Active directory pool at the intended path | Reuse it. |
| Inactive persistent pool at the intended path | Start the existing definition with `virsh -c qemu:///system pool-start POOL` if it is yours to use. |
| No pool for that path | Use the creation block below if `cachyos-images` is also unused. A stopped transient pool has no saved definition. Recreate it here if needed for later proxy provisioning. |

The example creates a transient pool. The domain uses absolute disk paths independently of that pool. After provisioning, `virsh -c qemu:///system pool-destroy cachyos-images` stops this guide’s transient pool and retains its directory files. Check other pool clients before doing this. [virsh storage pools](https://libvirt.org/manpages/virsh.html#storage-pool-commands)

```fish
sudo mkdir -p /var/lib/libvirt/images
and virsh -c qemu:///system pool-create-as cachyos-images dir --target /var/lib/libvirt/images
```

Use one host Fish session through P4. The review guest is `cachyos-guest`. When provisioning the optional proxy after P9, replace the value on the first line with `cachyos-review-proxy` and select the directory pool according to its current state above. In a fresh Fish session, repeat **Verify the installer** before creating new storage. Confirm the pool mount, free space, active guests and volume inventory. Reserve these names and paths with other administrators for the duration of provisioning.

```fish
set lab_vm cachyos-guest
read -P 'Directory pool name: ' pool
virsh -c qemu:///system pool-dumpxml "$pool"
sudo df -hT /var/lib/libvirt/images
virsh -c qemu:///system list --all
virsh -c qemu:///system pool-refresh "$pool"
and virsh -c qemu:///system vol-list "$pool"
```

The storage step requires the verified ISO and digest. It reserves the ISO pathname exclusively, checks the staged bytes, then creates a fresh 60 GiB sparse qcow2. Each guest receives its own disk and media filename. An interruption can leave a partial ISO or disk. Follow **Resume an interrupted build** below if files or a domain already exist.

```fish
function prepare_lab_storage --argument-names vm pool_name
    set -eg kvm_prepared_vm
    set -eg kvm_new_uuid
    contains -- "$vm" cachyos-guest cachyos-review-proxy; or return 1
    set -q kvm_iso_path; and set -q kvm_iso_digest; or return 1
    set -l conn -c qemu:///system
    set -l base /var/lib/libvirt/images
    set -l media "$base/$vm-install.iso"
    set -l disk "$base/$vm.qcow2"
    set -l domains (virsh $conn list --all --name); or return 1
    if contains -- "$vm" $domains
        echo "Domain already exists: $vm" >&2
        return 1
    end
    set -l root (virsh $conn pool-dumpxml "$pool_name" | xmllint --xpath 'string(/pool[@type="dir"]/target/path)' -); or return 1
    test "$root" = "$base"; or return 1
    virsh $conn pool-refresh "$pool_name"; or return 1
    for path in "$disk" "$media"
        sudo test ! -e "$path"; and sudo test ! -L "$path"; or return 1
    end
    sudo dd of="$media" bs=4M conv=excl status=none < "$kvm_iso_path"; or return 1
    printf '%s  %s\n' "$kvm_iso_digest" "$media" | sudo sha256sum --check --strict -; or return 1
    sudo chmod 0644 "$media"; or return 1
    virsh $conn vol-create-as "$pool_name" "$vm.qcow2" 60GiB --allocation 0 --format qcow2; or return 1
    set -l created (virsh $conn vol-path --pool "$pool_name" "$vm.qcow2"); or return 1
    test "$created" = "$disk"; or return 1
    set -g kvm_prepared_vm "$vm"
    echo "Prepared disk and installation media for $vm"
end
prepare_lab_storage "$lab_vm" "$pool"
```

### Define the guest

Save the following **XML template** as `~/cachyos-guest-install.xml` in your home directory. Inspect any existing file before editing. The definition step fills in the selected guest name and storage paths. Adjust the two RAM values together if P0 indicates less headroom. If you change vCPUs, make sockets × cores × threads equal the new count. The proxy receives a smaller allocation automatically.

The official CachyOS installer requires internet access. The userspace `passt` helper provides outbound access as allowed by the host, which may include LAN services and host-loopback services through the helper’s gateway mapping. The template requests no incoming port forwards. Use this state for installation and provisioning through P5. P6 establishes the runtime network policy before workload execution. [CachyOS installation requirements](https://wiki.cachyos.org/installation/installation_prepare/) · [libvirt domain XML](https://libvirt.org/formatdomain.html) · [passt manual](https://man.archlinux.org/man/passt.1.en)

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

**Host.** Define the guest from the template. The function accepts only a guest whose storage completed in this session. It checks the name again before definition and records the new UUID for first boot. The optional proxy receives 4 GiB and two vCPUs. The private temporary directory holds the rendered XML for inspection.

```fish
function define_lab_guest --argument-names vm
    set -eg kvm_new_uuid
    contains -- "$vm" cachyos-guest cachyos-review-proxy; or return 1
    test "$kvm_prepared_vm" = "$vm"; or return 1
    set -l conn -c qemu:///system
    set -l template "$HOME/cachyos-guest-install.xml"
    set -l base /var/lib/libvirt/images
    set -l work (mktemp -d); or return 1
    set -l xml "$work/domain.xml"
    set -l edits -u /domain/name -v "$vm" \
        -u '/domain/devices/disk[@device="disk"]/source/@file' -v "$base/$vm.qcow2" \
        -u '/domain/devices/disk[@device="cdrom"]/source/@file' -v "$base/$vm-install.iso"
    if test "$vm" = cachyos-review-proxy
        set -a edits -u /domain/memory -v 4 -u /domain/currentMemory -v 4 \
            -u /domain/vcpu -v 2 -u /domain/cpu/topology/@cores -v 2 -u /domain/cpu/topology/@threads -v 1
    end
    xmlstarlet ed $edits "$template" > "$xml"; or return 1
    virt-xml-validate "$xml" domain; or return 1
    set -l identity (xmllint --xpath 'string(/domain[not(uuid) and not(os/nvram/text()[normalize-space()]) and not(os/nvram/source)]/name)' "$xml"); or return 1
    test "$identity" = "$vm"; or return 1
    set -l domains (virsh $conn list --all --name); or return 1
    if contains -- "$vm" $domains
        echo "Domain already exists: $vm" >&2
        return 1
    end
    virsh $conn define --validate "$xml"; or return 1
    set -l uuid (virsh $conn domuuid "$vm"); or return 1
    virsh $conn dumpxml "$uuid" --inactive --xpath '/domain/os'; or return 1
    virsh $conn domblklist "$uuid" --inactive --details; or return 1
    virsh $conn domiflist "$uuid" --inactive; or return 1
    set -g kvm_new_uuid "$uuid"
    echo "Defined $vm ($uuid) from $xml"
end
define_lab_guest "$lab_vm"
```

### Resume an interrupted build

After a successful definition in the current host session, proceed directly to [First boot](#first-boot). Use this subsection when recovering an interrupted build or reopening a host shell.

| State you find | Next action |
| --- | --- |
| Storage exists, domain has never been defined | Repeat the active/persistent inventory and inspect the precise disk and ISO paths from this attempt. If ownership is uncertain, retain the files. Once both paths are known to be unused, move the identified remnants into a fresh private directory on the same filesystem. Use `sudo mktemp -d -- /var/lib/libvirt/images/unfinished.XXXXXXXX` for the holding directory. Rerun installer verification and storage preparation with the now-unused original names. |
| Domain was defined and has never booted | In a fresh host Fish session, set `lab_vm` to the intended name and recover its recorded UUID as shown below. Check the disk, media and new VARS pathname. Paste the **First boot** function and its call. |
| Installer already booted | Recover the domain UUID as below. For a running guest, reconnect with `virt-viewer --connect qemu:///system --attach "$kvm_new_uuid"`. For a shut-off guest, inspect its disk, staged media, VARS and managed-save status. If installation is incomplete, start the verified UUID and resume from the optical boot entry if needed. After successful installation, use P4’s disk-boot function. |

Restore the host session variables for a previously **defined** guest. Enter the UUID printed by `define_lab_guest` for this build. If that record is unavailable, inspect the domain’s inactive XML, disk and firmware identity before accepting the UUID returned by `virsh -c qemu:///system domuuid "$lab_vm"`. For the optional proxy, use `cachyos-review-proxy` on the first line. Before any start, confirm the output belongs to the guest and stage you intend.

```fish
set lab_vm cachyos-guest
read -P 'Verified domain UUID: ' kvm_new_uuid
virsh -c qemu:///system domname "$kvm_new_uuid"
and virsh -c qemu:///system dominfo "$kvm_new_uuid"
and virsh -c qemu:///system domblklist "$kvm_new_uuid" --inactive --details
and virsh -c qemu:///system dumpxml "$kvm_new_uuid" --inactive --xpath '/domain/os'
```

### First boot

Expect the guest-specific qcow2 on `sda`, its read-only ISO on `sdb` and one `user` NIC. Check the selected read-only raw firmware CODE, raw VARS template and new domain-specific VARS pathname. Compare the resolved VARS path against the earlier inventory, including other guests’ missing files. The first-boot block checks the firmware files and refuses an existing VARS file, including a dangling symbolic link. A blank disk falls through to the optical boot entry. Closing the viewer leaves the VM running.

After the first boot, a VARS file at the new path is expected. [Libvirt firmware selection](https://libvirt.org/kbase/secureboot.html) · [virsh domain commands](https://libvirt.org/manpages/virsh.html#domain-commands) · [virt-viewer manual](https://man.archlinux.org/man/virt-viewer.1.en)

```fish
function boot_new_lab_guest --argument-names vm uuid
    contains -- "$vm" cachyos-guest cachyos-review-proxy; and test -n "$uuid"; or return 1
    set -l conn -c qemu:///system
    set -l name (virsh $conn domname "$uuid"); or return 1
    test "$name" = "$vm"; or return 1
    set -l os (virsh $conn dumpxml "$uuid" --inactive --xpath '/domain/os'); or return 1
    set -l code (printf '%s\n' $os | xmllint --xpath 'string(/os/loader[@type="pflash" and @readonly="yes"])' -); or return 1
    set -l template (printf '%s\n' $os | xmllint --xpath 'string(/os/nvram/@template)' -); or return 1
    for firmware in "$code" "$template"
        string match -qr '^/' -- "$firmware"; and sudo test -f "$firmware"; and sudo test -r "$firmware"; or return 1
    end
    set -l vars (printf '%s\n' $os | xmllint --xpath 'string((/os/nvram/source/@file | /os/nvram/text()[normalize-space()])[1])' -); or return 1
    string match -qr '^/' -- "$vars"; and sudo test ! -e "$vars"; and sudo test ! -L "$vars"; or return 1
    virsh $conn start "$uuid"; and virt-viewer --connect qemu:///system --attach "$uuid"
end
boot_new_lab_guest "$lab_vm" "$kvm_new_uuid"
```

## P4 — Guest OS and virtio integration

**Guest installer.** Open a terminal in the live desktop. These standalone probes work in the ISO’s terminal even if Fish is absent. The supported path in this guide uses the temporary P3 network adapter. In the VM console, confirm the live environment booted in UEFI mode and identify the **60 GiB virtual disk**. A CD-ROM may also appear. Check the size, type and model before opening the partitioner.

```fish
ls -d /sys/firmware/efi/efivars
lsblk -o NAME,SIZE,TYPE,MODEL,FSTYPE,MOUNTPOINTS
ip -brief address
ip -4 route show default
curl --fail --show-error --silent --output /dev/null --max-time 15 --write-out 'HTTPS %{response_code}\n' https://cachyos.org/
```

Expect the efivars directory, the intended 60 GiB guest disk, an active network route and a successful HTTPS response. Resolve a failed probe before launching the installer.

**Install on the guest disk.** **DANGER** — applying the partition plan writes the selected disk. In Calamares select **systemd-boot**. For the reference layout choose GPT, a 2 GiB or larger FAT32 EFI System Partition mounted at `/boot` with the EFI/boot flag, and ext4 at `/` in the remaining space. Create a regular guest account. Review the installation summary in the VM console before applying it. The Q35 machine and Secure Boot setting belong to this VM. [CachyOS installation guide](https://wiki.cachyos.org/installation/installation_on_root/) · [CachyOS installer prerequisites](https://wiki.cachyos.org/installation/installation_prepare/)

### Boot from the installed disk

**Host.** After the installer reports success, choose a normal shutdown inside the guest. The block below checks the verified UUID from P3 and requires a shut-off domain without managed-save memory. It validates the optical drive, ejects only that guest’s staged ISO and confirms an empty persistent drive before booting from disk. An empty tray is valid on a retry. [virsh change-media](https://libvirt.org/manpages/virsh.html#change-media)

```fish
function boot_installed_lab_guest --argument-names vm uuid
    contains -- "$vm" cachyos-guest cachyos-review-proxy; and test -n "$uuid"; or return 1
    set -l conn -c qemu:///system
    set -l name (virsh $conn domname "$uuid"); or return 1
    test "$name" = "$vm"; or return 1
    set -l eligible (virsh $conn list --all --persistent --state-shutoff --without-managed-save --uuid); or return 1
    contains -- "$uuid" $eligible; or return 1
    set -l drive '/domain/devices/disk[@device="cdrom" and target/@dev="sdb"]'
    set -l xml (virsh $conn dumpxml "$uuid" --inactive); or return 1
    set -l count (printf '%s\n' $xml | xmllint --xpath "count($drive)" -); or return 1
    test "$count" = 1; or return 1
    set -l media (printf '%s\n' $xml | xmllint --xpath "string($drive/source/@file)" -); or return 1
    if test -n "$media"
        test "$media" = "/var/lib/libvirt/images/$vm-install.iso"; or return 1
        virsh $conn change-media "$uuid" sdb --eject --config; or return 1
    end
    set -l checked (virsh $conn dumpxml "$uuid" --inactive); or return 1
    set -l tray 'not(source[@file or @dev or @dir or @name or @volume or @pool or @protocol or *])'
    set -l empty (printf '%s\n' $checked | xmllint --xpath 'count('$drive'['$tray'])' -); or return 1
    test "$empty" = 1; or return 1
    virsh $conn domblklist "$uuid" --inactive --details; or return 1
    virsh $conn start "$uuid"; and virt-viewer --connect qemu:///system --attach "$uuid"
end
boot_installed_lab_guest "$lab_vm" "$kvm_new_uuid"
```

### Verify guest integration

**Installed guest.** Install the QEMU guest agent while provisioning access is available. The distribution supplies the service and virtio-port udev rule. Start it now and check it again after a cold boot. The P3 display uses SPICE through the local viewer and omits the SPICE desktop agent channel. Use the guest's display settings to adjust resolution. [Arch guest-agent files](https://archlinux.org/packages/extra/x86_64/qemu-guest-agent/files/) · [QEMU guest agent](https://www.qemu.org/docs/master/interop/qemu-ga.html)

In the newly installed guest’s terminal, verify the ESP first. These initial commands also work in the regular account’s default shell.

```fish
findmnt --mountpoint /boot --types vfat --output TARGET,SOURCE,FSTYPE
```

After confirming the expected guest ESP, run the transaction. Wait for it to succeed before starting Fish.

```fish
# DANGER: this upgrades the installed guest after confirming its /boot mount.
sudo pacman -Syu --needed fish qemu-guest-agent pciutils
```

Enter `fish` if the account uses another shell. In the installed guest’s Fish session, start the agent and inspect the installed boot entries.

```fish
sudo systemctl start qemu-guest-agent.service
and systemctl is-active qemu-guest-agent.service
```

```fish
sudo bootctl status
sudo bootctl list
findmnt --mountpoint /boot
findmnt --mountpoint /
lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
lspci -nnk
ls -l /dev/virtio-ports/org.qemu.guest_agent.0
```

Confirm systemd-boot and at least one installed boot entry. Check for a separate vfat ESP at `/boot` and the guest root at `/`. To mirror the workload projects' boot layout, confirm Type #1 loader entries in `bootctl list`. Look for the virtio SCSI controller, display and provisioning NIC in the PCI listing. A SCSI disk may have an empty `TRAN` field in `lsblk`. Use the controller information and the host XML to identify its bus. If the upgrade replaced the kernel, reboot the **guest**, then repeat these checks. Check `systemctl is-active qemu-guest-agent.service` after the reboot.

**Host handshake.** With the installed guest running, the following commands query the guest agent. Expect guest OS information and the guest's interface addresses. A failed query calls for checking the named channel, device node and guest service before taking the baseline. [virsh guestinfo](https://libvirt.org/manpages/virsh.html#guestinfo)

```fish
virsh -c qemu:///system guestinfo "$kvm_new_uuid" --os
and virsh -c qemu:///system domifaddr "$kvm_new_uuid" --source agent
```

## P5 — Guest workspace preparation

**Installed review guest, regular user.** Stage the workload while the provisioning NIC is attached. Keep source under `~/src` and reserve `~/ry-install` for project runtime state. A plain installer invocation changes the system. The checks below inspect both files without executing their contents.

```fish
findmnt --mountpoint /boot --types vfat --output TARGET,SOURCE,FSTYPE
and sudo pacman -Syu --needed git diffutils fish ripgrep curl less
and mkdir -p -- "$HOME/src"
```

**Pinned review pair.** The two Fish files at the commits below both declare **7.309.0**. Each repository has its own full commit ID. For a different review, record both new IDs and their declared versions. Treat a missing object or a mismatch as an incomplete checkout. [Installer revision](https://github.com/ryanmusante/ry-install/commit/72389257f3cfd604e6fa9fac1d21f36bb1002561) · [Verifier revision](https://github.com/ryanmusante/ry-verify/commit/39caf4042bb16fd809f4f6ac4b010eb63b87f3b4)

```fish
function stage_review --argument-names repo revision
    set -l dir "$HOME/src/$repo"
    set -l url "https://github.com/ryanmusante/$repo.git"
    if test -L "$dir"; or test -L "$dir/.git"
        echo "Refusing a linked checkout: $dir" >&2
        return 1
    end
    if not test -e "$dir"
        git clone --no-checkout --config user.name=Sandbox --config user.email=sandbox@kvm.invalid \
            "$url" "$dir"; or return 1
        git -C "$dir" cat-file -e "$revision^{commit}"
        or git -C "$dir" fetch --no-tags origin "$revision"; or return 1
        git -C "$dir" switch --create sandbox "$revision"; or return 1
    end
    # Read-only checks also run when reusing an existing checkout.
    test -d "$dir/.git"; or return 1
    test (git -C "$dir" config --local --get remote.origin.url) = "$url"; or return 1
    test (git -C "$dir" symbolic-ref --quiet --short HEAD) = sandbox; or return 1
    test (git -C "$dir" rev-parse HEAD) = "$revision"; or return 1
    set -l tracked (git -C "$dir" ls-files -v); or return 1
    if string match -qr '^[a-zS] ' -- $tracked
        echo "Inspect skip-worktree or assume-unchanged flags: $dir" >&2
        return 1
    end
    set -l changes (git -C "$dir" status --porcelain=v1 --untracked-files=all --ignored); or return 1
    if test (count $changes) -gt 0
        echo "Checkout has local files or changes: $dir" >&2
        return 1
    end
    git -C "$dir" show "HEAD:$repo.fish" | cmp -s -- - "$dir/$repo.fish"
    set -l cmp_status $pipestatus
    test "$cmp_status[1]" = 0; and test "$cmp_status[2]" = 0; or return 1
    fish --no-config --no-execute "$dir/$repo.fish"; or return 1
    git -C "$dir" log -1 --format='%H %s'
end
stage_review ry-install 72389257f3cfd604e6fa9fac1d21f36bb1002561
and stage_review ry-verify 39caf4042bb16fd809f4f6ac4b010eb63b87f3b4
```

A successful rerun accepts the same clean pair on the local `sandbox` branches. An existing directory with unexpected contents, origin, branch or revision needs inspection. Keep any local work. A partial clone may require a separate destination. Record both full commit IDs outside the VM for P9. Reboot the guest and repeat P4's checks after any kernel upgrade in P5.

```fish
for repo in ry-install ry-verify
    git -C "$HOME/src/$repo" status --short --branch
    git -C "$HOME/src/$repo" rev-parse HEAD
    rg --max-count 1 --only-matching '^set -g VERSION "[^"]+"' "$HOME/src/$repo/$repo.fish"
end
```

**Optional cloud client.** Skip these steps for an offline-only review. Anthropic lists supported Linux distributions and shell environments in its setup guide. CachyOS with Fish as the interactive shell needs local verification. On the trusted provisioning network, download the native installer as the guest's regular user. Inspect the file and its download sources before running it. The installer retrieves executable code. Record the actual installed version, since the `stable` channel can move. Use the vendor's signed release-manifest instructions when independently verifying the binary. Postpone authentication until the P9 drill and network acceptance checks have succeeded. [Anthropic setup and release verification](https://code.claude.com/docs/en/setup)

```fish
set claude_setup_dir (mktemp -d)
and curl --disable --proto '=https' --proto-redir '=https' --fail --silent --show-error --location \
    --output "$claude_setup_dir/install.sh" https://claude.ai/install.sh
and test -s "$claude_setup_dir/install.sh"
and less -- "$claude_setup_dir/install.sh"
```

After reviewing the installer, run it from the same guest shell. Its own shebang selects the interpreter.

```fish
chmod u+x "$claude_setup_dir/install.sh"
and "$claude_setup_dir/install.sh" stable
and "$HOME/.local/bin/claude" --version
```

Use Git, Fish and an editor locally for offline review. For optional cloud review, use the scoped credential and launch block in [Optional connected review](#optional-connected-review-on-one-host). Plan mode supports source inspection and can run exploratory commands. Inspect any requested permission change. Prompts and selected source material can reach the service. [Claude Code permission modes](https://code.claude.com/docs/en/permission-modes) · [Fish syntax checking](https://fishshell.com/docs/current/cmds/fish.html)

## P6 — Network containment

The installation NIC gives the guest outbound network access. Remove it after the trusted installation, package downloads and source checkout. Use the offline configuration for the P8 baseline. Add the optional proxy link **after** the P9 recovery drill succeeds if the review needs Claude Code.

### Remove the provisioning NIC

**Host.** Shut down the guest normally. Run these checks before editing the definition.

```fish
env LC_ALL=C virsh -c qemu:///system dominfo cachyos-guest
and virsh -c qemu:///system domiflist cachyos-guest --inactive
and virsh -c qemu:///system dumpxml cachyos-guest --inactive --xpath '/domain/devices/interface'
```

Expect `State: shut off`, `Managed save: no` and the single P3 installation interface of type `user` with backend `passt`. An older copy of the guide used a `network` interface on `default`. Record the type and MAC printed for your VM. If the VM has a managed save, resume its existing session and shut it down cleanly before editing. If several interfaces appear, identify each before proceeding.

```fish
virsh -c qemu:///system edit cachyos-guest
```

Remove the entire installation `<interface>…</interface>` element under `<devices>`. For an older guest, remove its attachment to `default` the same way. This is a per-domain operation. Confirm that the inactive definition has no NIC, then boot once and inspect the live definition.

```fish
virsh -c qemu:///system domiflist cachyos-guest --inactive
and virsh -c qemu:///system dumpxml cachyos-guest --inactive | xmllint --xpath 'count(/domain/devices/interface)' -
```

Proceed only after both commands succeed, the table has zero interface rows and the XPath count is `0`.

```fish
virsh -c qemu:///system start cachyos-guest
and virsh -c qemu:///system domiflist cachyos-guest
and virsh -c qemu:///system dumpxml cachyos-guest | xmllint --xpath 'count(/domain/devices/interface)' -
and virsh -c qemu:///system dumpxml cachyos-guest
```

Expect a live count of `0`. In the full XML, verify the P3 local display, disk paths and sole guest-agent channel. Check for USB redirection, host devices, shared filesystems, vsock, network-backed character devices, storage and custom QEMU arguments when reviewing an older VM. These can provide other paths between the guest and host. An isolated libvirt bridge can connect peers and the host. The offline profile has no virtual network. Local console access, the guest agent and host administration remain trusted. [virsh interface and XML commands](https://libvirt.org/manpages/virsh.html#domiflist) · [libvirt network modes](https://libvirt.org/formatnetwork.html#isolated-network-config)

**Guest.** Run the following from its local console.

```fish
ip -brief link
ip -4 route show default
ip -6 route show default
```

On the clean guest, expect only loopback and no default route for either address family. Investigate any additional interface. A later guest-created software interface can exist without an uplink, so use the host-side device inventory for the decisive check. Power off the guest for the cold baseline in P8.

**Rollback for trusted maintenance.** With the guest shut off and no managed save, add the [P3 installation NIC fragment](#define-the-guest) back to its domain XML. Confirm its type and backend before booting. After maintenance, remove the NIC again and repeat both host checks before running the workload. Disconnecting a cable in the guest or editing its resolver merely changes guest state.

For local review, continue to [P7](#p7--persistence-and-autostart). After P9, continue to [Optional connected review](#optional-connected-review-on-one-host) if needed.

## P7 — Persistence and autostart

**Host.** Keep the review VM on manual start. A persistent libvirt domain retains its definition across host reboots. Autostart controls automatic launches by the libvirt driver. Other host services or jobs can also start a guest. For an existing deployment, record its prior setting before changing it. [virsh autostart](https://libvirt.org/manpages/virsh.html#autostart)

```fish
env LC_ALL=C virsh -c qemu:///system dominfo cachyos-guest
and virsh -c qemu:///system autostart --disable cachyos-guest
and virsh -c qemu:///system list --all --persistent --no-autostart --name
```

Expect `cachyos-guest` as an exact line in the last list. The [optional profile](#optional-connected-review-on-one-host) disables proxy autostart and verifies the selected restore before attaching any private link. After P9 an existing deployment can reinstate intentional autostart with `virsh -c qemu:///system autostart cachyos-guest`. Keep a connected review guest stopped until its proxy has passed the boot checks. Unattended startup also depends on the host's daemon model. A socket-only configuration may first activate on a client connection. Review P2 before changing a service shared with other guests. [libvirt daemon guide](https://libvirt.org/daemons.html)

## P8 — Cold baseline

**Host.** Shut the guest down cleanly before the first workload or cloud sign-in. If needed, request shutdown once with `virsh -c qemu:///system shutdown cachyos-guest` and monitor the console. Inspect the reason for the final state. After a crash or forced stop, boot the guest offline, check its filesystem and shut it down normally. Arrange exclusive access to this VM, its definition and its two writable files until P8 completes. Suspend any automation that could start, redefine or snapshot it. The before-and-after checks cannot detect every intervening start or concurrent writer. [virsh shutdown](https://libvirt.org/manpages/virsh.html#shutdown) · [QEMU offline image tools](https://www.qemu.org/docs/master/tools/qemu-img.html)

```fish
virsh -c qemu:///system domstate cachyos-guest --reason
virsh -c qemu:///system domblklist cachyos-guest --inactive --details
virsh -c qemu:///system dumpxml cachyos-guest --inactive
```

Use a trusted, local P3 guest. Inspect the inactive XML and identify its disk, firmware CODE, template and writable VARS. The helpers below accept one local standalone qcow2, raw pflash, an empty or absent optical drive and the offline P6 devices. They reject several common customizations. A manually modified configuration needs individual review of **every host resource**. A libvirt schema check proves syntax, and the profile checks cover this procedure's assumptions. Keep external chains, additional disks, persistent TPM state, custom firmware, checkpoints or managed-save memory under a recovery procedure that includes those resources. Resume a managed save and shut down cleanly if you want a disk-only baseline. Converting a v6.5 disk with internal snapshots captures the current guest-visible state. Preserve earlier snapshots and libvirt metadata separately if required. [Domain XML](https://libvirt.org/formatdomain.html) · [Snapshot formats](https://libvirt.org/formatsnapshot.html)

**Choose storage.** Select the actual mount point of your trusted backup volume. Record its filesystem UUID from your device inventory. Verify its source, filesystem, permissions and capacity. Prefer a different physical device. Allow room for one converted disk on the filesystem containing `/var/tmp`, one on the backup volume, and a separate restore on the libvirt image volume. Sparse allocation, quotas, snapshots and a growing guest affect usable capacity. Keep the mount and its contents under trusted administrative control throughout the operation.

```fish
set kvm_backup_mount /mnt/vm-backup
set kvm_backup_parent "$kvm_backup_mount"
lsblk -o NAME,MODEL,SERIAL,SIZE,FSTYPE,UUID,MOUNTPOINTS
findmnt --mountpoint "$kvm_backup_mount" --output TARGET,SOURCE,FSTYPE,UUID,OPTIONS
df -hT -- /var/tmp "$kvm_backup_mount" /var/lib/libvirt/images /var/lib/libvirt/qemu/nvram
read -P 'Expected filesystem UUID of the backup volume: ' kvm_backup_uuid
```

If the volume already has a writable backup directory, set `kvm_backup_parent` to its absolute path. On a newly mounted, administrator-owned volume without a suitable directory, this optional host block creates a new private parent on the selected filesystem. Keep its printed path for later runs.

```fish
set mounted_uuid (findmnt --noheadings --raw --mountpoint "$kvm_backup_mount" --output UUID)
and test -n "$kvm_backup_uuid"
and test "$mounted_uuid" = "$kvm_backup_uuid"
and set kvm_backup_parent (sudo mktemp -d -- "$kvm_backup_mount/cachyos-backups.XXXXXXXX")
and sudo chown --no-dereference -- (id -u):(id -g) "$kvm_backup_parent"
and echo "$kvm_backup_parent"
```

**Load the recovery functions.** In a regular host Fish session, paste the single [Recovery functions](#recovery-functions) block at the end of this guide. If you open a new shell for P9, load the same block there first. The definitions alone perform no operations. Confirm the three entry points are loaded.

```fish
functions --query save_kvm_baseline verify_kvm_baseline prepare_kvm_restore
and echo 'Recovery functions loaded'
```

**Create a baseline.** Use the following block only with the intended filesystem mounted. The temporary converted image is created under a root-owned private directory. Only your regular account opens output files on the backup volume. On failure, retain the printed paths, correct the cause, and retry into a fresh directory. After confirming a failed staging directory belongs to this attempt, an administrator may remove its single converted image and then its empty directory. Wait for the final `Baseline ready` message before continuing.

```fish
save_kvm_baseline "$kvm_backup_mount" "$kvm_backup_uuid" "$kvm_backup_parent"
```

If final synchronization reports an error, treat the attempt as incomplete even if the manifest is visible. After a successful run, keep a trusted copy of `SHA256SUMS` on independent storage if you need to detect malicious replacement. A digest stored beside its data detects accidental changes. It cannot authenticate the files against someone who can replace both. The copy includes the guest's account data and anything already present in its filesystem. Protect the volume accordingly. [QEMU disk comparison](https://www.qemu.org/docs/master/tools/qemu-img.html)

## P9 — Recovery and restore drill

**Host.** Perform this drill before the first workload and repeat after changing firmware, machine type or storage. Use trusted recovery media and a compatible CPU and QEMU machine type. Prepare the host with the original compatible OVMF CODE and VARS template. The manifest covers a separate record of both firmware paths and digests. Recovery needs the firmware package as well. Preserve the matching package separately for disaster recovery. A baseline created with 7.0 has the original three-file manifest and requires an independent firmware compatibility check. Start a fresh directory for any new baseline.

Keep the source guest shut off during the drill. Recovery also works when its domain, disk or VARS file has already been lost. The UUID in the baseline identifies the original even if it was renamed. When that UUID still exists, the procedure requires it to be shut off without managed-save memory. Load the [Recovery functions](#recovery-functions) in the current Fish session. Set `kvm_baseline` to the exact absolute directory printed by P8. Check ownership and free space in the host's trusted libvirt image and NVRAM directories. Run the command below with the P3 destination directories. It leaves each failed attempt's uniquely named files for diagnosis and prints their paths as it creates them. [virsh define](https://libvirt.org/manpages/virsh.html#define)

```fish
prepare_kvm_restore "$kvm_baseline" /var/lib/libvirt/images /var/lib/libvirt/qemu/nvram
```

**Inspect, then boot.** Continue only after `Prepared` prints. Compare both new writable paths to the registered XML. Confirm zero NICs, no shared folders or host devices, empty or absent optical media and manual start. The source and restore may share read-only firmware CODE. libvirt's normal dynamic ownership/security labeling must permit QEMU to use both new files. On a host with custom labels or dynamic ownership disabled, apply its existing per-domain storage policy before boot. Review the domain log on access failures. Do not grant world access. [libvirt QEMU file permissions](https://libvirt.org/drvqemu.html)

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

Use the **restore domain name** for the P6 checks on the host. Inspect the running XML and confirm the new disk, VARS and zero network interfaces. The clone has new libvirt identifiers, but the operating system still carries the copied machine ID, account data, filesystem identifiers and any existing SSH host keys. Keep both copies isolated during the drill. Provision independent guest identities before using them concurrently as networked machines.

```fish
virsh -c qemu:///system domiflist "$kvm_restore_name"
virsh -c qemu:///system dumpxml "$kvm_restore_name"
```

In the **restored guest**, reach the installed login prompt. Check the mounted root and ESP, the boot loader, the guest network checks from P6 and both full P5 commit IDs against your independent record. The status command includes ignored files. Investigate unexpected tracked, untracked or ignored entries before treating the restored checkout as clean. Repeat a clean shutdown and cold boot if testing recovery from a firmware boot-entry fault. Record the host, baseline directory, revisions and observed result. Alongside the result, record the tested restore’s **domain name, libvirt UUID, absolute disk path and absolute writable VARS path**. The optional connected review uses those four values to select that copy.

```fish
findmnt --mountpoint /
findmnt --mountpoint /boot
sudo bootctl status
for repo in ry-install ry-verify
    git -C "$HOME/src/$repo" rev-parse HEAD
    git -C "$HOME/src/$repo" status --porcelain --untracked-files=all --ignored
end
```

| Symptom | Recovery |
| --- | --- |
| Worktree edits need to be set aside | Inspect `git status --short` and `git diff`. From the installer checkout, `git worktree add --detach ../ry-install-review HEAD` creates a clean tracked worktree at the same commit. Use an unused path and keep the existing checkout and untracked files. |
| A guest update or boot entry breaks the VM | Prepare a new restore from the last tested baseline. Keep the broken disk and VARS for diagnosis. |
| Network policy differs from the intended profile | Shut down the affected guest. Repeat its P6 persistent and live checks before allowing a workload or login. |
| The guest starts unexpectedly | Inspect P7 autostart, guest-resume services and other host orchestration. |
| Firmware digest, space, permissions or an image check fails | Keep the original, baseline and printed paths. Check the exact error, firmware versions, free space or quota, ownership and storage dependencies. An image repair would write data. Use a separate disposable copy if repair becomes necessary. |

Shut down the **restored guest** normally. Keep or retire its tested files according to the site's retention policy. Before reclaiming any space, confirm its unique name, UUID, disk and VARS. Retiring a failed attempt that already printed `Registered` also requires checking its persistent domain definition. The safer choice during investigation is to leave that domain shut off and keep the files.

```fish
kvm_cold "$kvm_restore_name"
and verify_kvm_baseline "$kvm_baseline"
```

## Intended workload

Use the restored VM to inspect Fish argument handling, scopes, exit status, boot-entry generation and package operations in the paired projects. Record full commit IDs and use the affected file paths and line numbers in review notes. [Installer project](https://github.com/ryanmusante/ry-install) · [Verifier project](https://github.com/ryanmusante/ry-verify)

| What to establish | Verification |
| --- | --- |
| Both source files parse and paired settings agree | Use the existing P5 checkouts offline. Compare each `git rev-parse HEAD` with its recorded ID and run `fish --no-config --no-execute` on that checkout’s Fish file. Then compare the paired settings. |
| Guest UEFI and agent behavior survives a change | Reboot the disposable restore. Repeat the installed-guest boot, ESP and agent checks from P4 using the restored domain, then verify the revisions and device inventory from P9. |
| Physical Radeon, XDNA, NVMe, Wi-Fi or board-specific power behavior | Review the applicable source branch in the guest. Verify the actual hardware, firmware, driver and runtime behavior on a system with the corresponding device. |
| Authorized cloud review works through the restricted connection | Use a disposable restore after P9. Complete the [proxy and direct-path checks](#optional-connected-review-on-one-host), then issue a benign request through the authorized client. Keep credentials outside the clean baseline. |

## Optional connected review on one host

This optional profile allows the review VM to request HTTPS tunnels to the two configured Anthropic names. A separately administered proxy VM has the only Internet uplink. The review VM has a private Ethernet link carried between the QEMU processes on host loopback. Its firewall boundary is enforced in the trusted proxy VM. Loopback UDP provides neither authentication nor encryption. Use it only on a single-user or otherwise trusted host where every process that can access these ports is within scope. An organization with a managed proxy-only network can apply the same acceptance criteria. [libvirt UDP unicast transport](https://libvirt.org/formatdomain.html#udp-unicast-tunnel) · [Claude Code network configuration](https://code.claude.com/docs/en/network-config)

| Setting | Trusted proxy VM | Review VM |
| --- | --- | --- |
| Domain | `cachyos-review-proxy` | The disposable restore that passed P9 |
| Network devices | One uplink using P3's `passt` configuration and one private NIC | One private NIC |
| Private IPv4 | `192.168.248.1/30` | `192.168.248.2/30` |
| Private MAC | `52:54:00:58:06:01` | `52:54:00:58:06:02` |
| Host UDP port bound by QEMU | `27940` on loopback | `27941` on loopback |

### 1. Prepare the proxy

**Host · select the working copy first.** Use the disposable P9 restore. Leave the source guest offline. Shut the restore down cleanly. In a new Fish session, load the [Recovery functions](#recovery-functions). Enter the four values from the completed P9 record. The check reads the registered definition and retains the working name and UUID independently of P3's proxy variables. Repeat the selection after opening another host shell.

```fish
function select_review_restore
    set -eg review_name
    set -eg review_uuid
    read -l -P 'Tested P9 restore name: ' name; or return 1
    read -l -P 'Recorded libvirt UUID: ' uuid; or return 1
    read -l -P 'Recorded absolute disk path: ' disk; or return 1
    read -l -P 'Recorded absolute VARS path: ' vars; or return 1
    string match -qr '^cachyos-restore[.][[:alnum:]]+$' -- "$name"; or return 1
    string match -qr '^/' -- "$disk"; and string match -qr '^/' -- "$vars"; or return 1
    set -l conn -c qemu:///system
    test (virsh $conn domuuid "$name") = "$uuid"; or return 1
    test (virsh $conn domname "$uuid") = "$name"; or return 1
    kvm_cold "$name"; or return 1
    set -l xml (virsh $conn dumpxml "$uuid" --inactive); or return 1
    set -l diskpath (printf '%s\n' $xml | xmllint --xpath 'string(/domain/devices/disk[@device="disk"]/source/@file)' -); or return 1
    set -l varpath (printf '%s\n' $xml | xmllint --xpath 'normalize-space((/domain/os/nvram/text()[normalize-space()] | /domain/os/nvram/source/@file)[1])' -); or return 1
    test "$diskpath" = "$disk"; and test "$varpath" = "$vars"; or return 1
    set -g review_name "$name"
    set -g review_uuid "$uuid"
    printf 'Selected %s (%s)\n' "$review_name" "$review_uuid"
end
select_review_restore
```

**Host · provision the proxy.** Continue only after `Selected` prints the intended working copy. Follow [P3](#p3--vm-definition) and [P4](#p4--guest-os-and-virtio-integration) again in this host shell. Reverify the ISO if its verification variables are absent. Reuse the directory pool if present. Recreate the documented transient pool if it ended and no other pool now owns the path. In [Prepare storage](#prepare-storage), select `lab_vm` as `cachyos-review-proxy` and use the same [XML template](#define-the-guest). Compare the proxy UUID, disk, media and writable VARS paths to the review VM's recorded resources.

**Proxy console.** Install from the local console. Skip P5. Give the proxy no workload checkout or cloud credentials. Use NetworkManager, nftables as its only firewall manager and Squid 6 or 7. Confirm the expected mounted vfat ESP before updating. Use `sudo bootctl status` for boot files with root-only access. Record the package versions. On another Squid major version, consult its directive reference before proceeding. [Arch Squid package](https://archlinux.org/packages/extra/x86_64/squid/) · [Squid directives by version](https://www.squid-cache.org/Doc/config/http_access/)

```fish
findmnt --mountpoint /boot --types vfat --output TARGET,SOURCE,FSTYPE
and sudo pacman -Syu --needed squid nftables
and squid -v
and nft --version
```

Shut down both VMs cleanly.

**Host.** Record the new proxy's P3 UUID. Confirm the name, UUID and both writable paths against its P3/P4 inventory. Use the same identity check if resuming in a new shell. Disable proxy domain autostart and verify its cold state. Check both VMs for overlapping routes, MACs and existing port assignments. The final command should print no rows with both VMs off.

```fish
function select_review_proxy
    set -eg proxy_uuid
    read -l -P 'Recorded proxy libvirt UUID: ' uuid; or return 1
    test (virsh -c qemu:///system domuuid cachyos-review-proxy) = "$uuid"; or return 1
    test (virsh -c qemu:///system domname "$uuid") = cachyos-review-proxy; or return 1
    virsh -c qemu:///system autostart --disable "$uuid"; or return 1
    kvm_cold cachyos-review-proxy; or return 1
    set -g proxy_uuid "$uuid"
    printf 'Selected proxy (%s)\n' "$proxy_uuid"
end
select_review_proxy
and kvm_cold "$review_name"
and ss -Huan 'sport = :27940 or sport = :27941'
```

### 2. Wire the peers

**Host.** Run `virsh -c qemu:///system edit "$proxy_uuid"`. Add this element inside its `<devices>`. The `source` port belongs to the peer. The `local` port belongs to this process.

```xml
<interface type='udp'>
  <mac address='52:54:00:58:06:01'/>
  <source address='127.0.0.1' port='27941'>
    <local address='127.0.0.1' port='27940'/>
  </source>
  <model type='virtio'/>
</interface>
```

Inspect the proxy's inactive interfaces. Expect its P3 `user` adapter with `passt` and the new `udp` peer. Then boot **only the proxy VM**.

```fish
virsh -c qemu:///system dumpxml "$proxy_uuid" --inactive --xpath '/domain/devices/interface'
```

```fish
virsh -c qemu:///system start "$proxy_uuid"
and virt-viewer --connect qemu:///system --attach "$proxy_uuid"
```

**Proxy console.** Identify the private interface by MAC with `ip -brief link` and its uplink by the default IPv4 route.

In NetworkManager's `nmtui edit`, create a manual Ethernet profile pinned to the private interface or its MAC. Set `192.168.248.1/30`, leave gateway and DNS blank, select **Never use this network for default route**, and disable IPv6 for that profile. Enable autoconnect and activate it. Check that a generic DHCP profile cannot take precedence on this NIC after reboot. Keep automatic IPv4/DNS on the uplink. Confirm the source address, connected prefix, uplink default route and active profiles.

```fish
ip -brief address
ip -4 route show
nmcli connection show --active
```

### 3. Enforce the boundary inside the trusted proxy

**Proxy console.** Keep the review VM off. Record the existing rules (`sudo nft list ruleset`) and back up its current `/etc/nftables.conf` and `/etc/squid/squid.conf` before editing. On a previously managed proxy, integrate equivalent rules using its existing firewall manager. For this single-purpose VM, use the following complete `/etc/nftables.conf`. Replace the two interface names with those verified above.

The output rules apply to TCP 443 connections made by the proxy itself. Add internal or locally routed site prefixes that fall outside the example ranges. This setup trusts the proxy resolver, the upstream network and the public address ownership of the allowed names. [nftables base chains and policies](https://netfilter.org/projects/nftables/manpage.html)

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
        iifname $uplink meta nfproto ipv4 udp sport 67 udp dport 68 accept
        iifname $uplink meta nfproto ipv6 udp sport 547 udp dport 546 accept
        iifname $uplink meta l4proto ipv6-icmp accept
        iifname $private ip saddr 192.168.248.2 ip daddr 192.168.248.1 tcp dport 3128 accept
    }
    chain forward {
        type filter hook forward priority filter; policy drop;
    }
    chain output {
        type filter hook output priority filter; policy accept;
        tcp dport 443 ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 240.0.0.0/4 } drop
        tcp dport 443 ip6 daddr { ::/128, ::1/128, fc00::/7, fe80::/10, ff00::/8 } drop
    }
}
```

Verify both forwarding values below are `0`. If either is enabled, set `net.ipv4.ip_forward = 0` and `net.ipv6.conf.all.forwarding = 0` in `/etc/sysctl.d/90-review-proxy.conf` and apply it with `sudo sysctl -p /etc/sysctl.d/90-review-proxy.conf`. Recheck both values. The forward chain also drops routed traffic if a service subsequently enables forwarding. Keep the private NetworkManager profile in manual mode. Its “shared” mode enables routing services.

```fish
sysctl net.ipv4.ip_forward net.ipv6.conf.all.forwarding
```

With the review VM off, apply the checked file in a single nftables transaction, enable the boot unit and read back the active rules. If a check fails, recover from the proxy console before starting the review VM.

```fish
# DANGER: replace the ruleset only in the dedicated proxy VM.
sudo nft --check --file /etc/nftables.conf
and sudo nft --file /etc/nftables.conf
and sudo systemctl enable --now nftables.service
and sudo nft list table inet review_proxy
```

### 4. Set the proxy policy

**Proxy console.** Use the following as the complete `/etc/squid/squid.conf`. Preserve the packaged file separately. A permissive `http_access allow` line earlier in an existing file would win. This minimal policy targets the standalone CLI using a dedicated Anthropic API key. It checks the requested DNS name before looking up a destination and denies IP literals. Only the trusted proxy needs DNS. [Squid ACL reference](https://www.squid-cache.org/Doc/config/acl/) · [Squid rule evaluation](https://www.squid-cache.org/Doc/config/http_access/)

```conf
http_port 192.168.248.1:3128
acl review_client src 192.168.248.2/32
acl review_connect method CONNECT
acl review_tls port 443
acl review_hosts dstdomain -n api.anthropic.com platform.claude.com
acl review_private dst 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/4 240.0.0.0/4 ::/128 ::1/128 fc00::/7 fe80::/10 ff00::/8
http_access deny !review_client
http_access deny !review_connect
http_access deny !review_tls
http_access deny !review_hosts
http_access deny review_private
http_access allow review_client
http_access deny all
```

Parse the complete configuration. Enable Squid at boot and start it with the checked policy. Expect an active Squid service and exactly one TCP listener on `192.168.248.1:3128`.

```fish
sudo squid -k parse
and sudo systemctl enable squid.service
and sudo systemctl restart squid.service
and systemctl is-active nftables.service
and systemctl is-active squid.service
and sudo ss -lntp 'sport = :3128'
```

Shut the proxy down normally from its console. On the host, run `kvm_cold cachyos-review-proxy`, then start it with `virsh -c qemu:///system start "$proxy_uuid"` and reconnect with `virt-viewer --connect qemu:///system --attach "$proxy_uuid"`. Leave the review restore off during this test.

**Proxy console · verify persistence.** Run these read-only checks after the cold boot. Confirm the private address, the uplink default route, both forwarding values at zero, both services active, the expected input, forward and output rules, and Squid listening only on the private address at port 3128. If a service missed its private address on startup, check its journal and NetworkManager profile. Correct the startup problem and repeat the cold boot before proceeding. [systemctl is-active](https://man.archlinux.org/man/systemctl.1.en)

```fish
nmcli connection show --active
ip -brief address
ip -4 route show
sysctl net.ipv4.ip_forward net.ipv6.conf.all.forwarding
systemctl is-active nftables.service
and systemctl is-active squid.service
and sudo nft list table inet review_proxy
and sudo ss -lntp 'sport = :3128'
```

On first run, the CLI can check both names before sign-in. These examples cover direct Anthropic API-key use. Browser-based subscription sign-in, enterprise identity providers, updates and plugins have additional requirements. If a different authentication workflow is required, review its current destinations and revalidate a separately documented policy.

The proxy checks the requested CONNECT authority and port. TLS contents, the HTTP authority inside a tunnel and API-side integrations are outside that check. The approved service can receive selected source or prompts. Keep routine updates on the trusted provisioning network. [Claude Code network requirements](https://code.claude.com/docs/en/network-config) · [Claude Code authentication](https://code.claude.com/docs/en/authentication) · [First-run connectivity checks](https://code.claude.com/docs/en/errors#unable-to-connect-to-anthropic-services)

### 5. Connect the review VM

**Host.** Confirm the selected restore is cold and its inactive NIC count is `0`. Use its recorded UUID throughout. Add the single private NIC below inside its `<devices>` with `virsh -c qemu:///system edit "$review_uuid"`.

```fish
kvm_cold "$review_name"
and virsh -c qemu:///system dumpxml "$review_uuid" --inactive | xmllint --xpath 'count(/domain/devices/interface)' -
```

```xml
<interface type='udp'>
  <mac address='52:54:00:58:06:02'/>
  <source address='127.0.0.1' port='27940'>
    <local address='127.0.0.1' port='27941'/>
  </source>
  <model type='virtio'/>
</interface>
```

Inspect the inactive definition. Continue only when there is exactly one NIC and its type, MAC and both loopback endpoints match the example.

```fish
virsh -c qemu:///system dumpxml "$review_uuid" --inactive --xpath '/domain/devices/interface'
```

```fish
virsh -c qemu:///system start "$review_uuid"
and virt-viewer --connect qemu:///system --attach "$review_uuid"
```

**Review guest.** Configure and activate its private profile as in step 2 with `192.168.248.2/30`, no gateway or DNS, and disabled IPv6. Confirm there is only a connected IPv4 route on this interface.

**Host.** Inspect both VM definitions while they run. Compare each live and persistent interface, peer port and local port to the table. Only the proxy may have the P3 uplink. The host must show both QEMU loopback bindings.

```fish
for uuid in "$review_uuid" "$proxy_uuid"
    virsh -c qemu:///system dumpxml "$uuid" --xpath '/domain/devices/interface'
    virsh -c qemu:///system dumpxml "$uuid" --inactive --xpath '/domain/devices/interface'
end
sudo ss -Huanp 'sport = :27940 or sport = :27941'
```

**Proxy console.** Check the running policy, both forwarding settings and listener before each session. [NetworkManager connection properties](https://networkmanager.dev/docs/api/latest/nm-settings-nmcli.html)

### 6. Test before signing in

**Review guest.** The proxy IP avoids a dependency on guest DNS. Keep certificate verification enabled. A successful allowed probe requires curl exit zero, an established tunnel and a response from the TLS origin. A policy-denied CONNECT normally produces a nonzero curl exit and no origin response. [curl result fields](https://curl.se/docs/manpage.html#-w)

```fish
set review_proxy http://192.168.248.1:3128
set review_sites https://api.anthropic.com/ https://platform.claude.com/ \
    https://github.com/ https://example.org/ https://1.1.1.1/ \
    'https://[2606:4700:4700::1111]/' https://api.anthropic.com:8443/ http://api.anthropic.com/
for site in $review_sites
    curl --disable --silent --show-error --max-time 15 --noproxy '' \
        --proxy "$review_proxy" --output /dev/null \
        --write-out '%{url_effective} CONNECT=%{http_connect} HTTP=%{response_code} exit=%{exitcode}\n' "$site"
end
ip -4 route get 1.1.1.1
ip -6 route get 2606:4700:4700::1111
curl --disable --silent --show-error --max-time 5 --noproxy '*' --output /dev/null https://1.1.1.1/
```

| Probe | Required result |
| --- | --- |
| Both approved HTTPS origins | Each prints `CONNECT=200`, a nonzero HTTP response and `exit=0`. A redirect or 4xx from the origin is sufficient. |
| GitHub, unrelated domain, both IP literals and approved name on port 8443 | Each prints `CONNECT=403`. Timeouts and TLS errors alone fail this check. |
| Plain HTTP to an approved name | `CONNECT=000 HTTP=403`. Squid denied the ordinary HTTP request. |
| Direct IPv4 and IPv6 route lookups | Each reports network unreachable in the reference configuration. |
| Direct IPv4 HTTPS with proxy bypassed | Connection fails. Investigate any unexpected route, including a default route. |

These samples establish behavior for the tested names, ports and routes. The single review NIC and proxy input/forward policies enforce the boundary even if a guest administrator changes its own routes.

**Authenticated check.** Stop if any acceptance result differs. From the guest console, inspect the checkout's CLI settings, hooks and plugins before accepting a project-trust prompt.

As the guest's regular user, enter a dedicated credential at the hidden prompt below. The Fish function exports it only inside the function and its child processes. The client and tools it launches can read it. Use a freshly booted guest without cached administrator credentials. After launch, check `/status` and make one benign request to verify authorization. [Claude Code authentication](https://code.claude.com/docs/en/authentication)

```fish
function review_with_claude
    cd -- "$HOME/src/ry-install"; or return 1
    test -x "$HOME/.local/bin/claude"; or return 1
    read --local --export --silent --prompt-str 'Dedicated Anthropic API key: ' ANTHROPIC_API_KEY; or return 1
    test -n "$ANTHROPIC_API_KEY"; or return 1
    set -l review_proxy http://192.168.248.1:3128
    env https_proxy="$review_proxy" HTTPS_PROXY="$review_proxy" \
        http_proxy="$review_proxy" HTTP_PROXY="$review_proxy" no_proxy= NO_PROXY= \
        "$HOME/.local/bin/claude" --permission-mode plan
end
review_with_claude
```

**Return the working copy to offline use.** Exit the client and shut down the restored guest cleanly. At the host, check its cold state and remove only the `udp` NIC from its inactive XML. Inspect the resulting NIC count. Expect `0`.

```fish
kvm_cold "$review_name"
and virsh -c qemu:///system edit "$review_uuid"
and virsh -c qemu:///system dumpxml "$review_uuid" --inactive | xmllint --xpath 'count(/domain/devices/interface)' -
```

Start the same restore after confirming zero inactive NICs. Check its live count is also `0`, then repeat the guest console route checks in [P6](#remove-the-provisioning-nic). Shut both VMs down normally from their consoles. Confirm both are cold. The working guest may retain conversation data, approvals and client state. Keep the pre-authentication P8 backup for a clean start.

```fish
virsh -c qemu:///system start "$review_uuid"
and virsh -c qemu:///system dumpxml "$review_uuid" | xmllint --xpath 'count(/domain/devices/interface)' -
and virt-viewer --connect qemu:///system --attach "$review_uuid"
```

```fish
kvm_cold "$review_name"
and kvm_cold cachyos-review-proxy
```

## Recovery functions

**Host · Fish.** Paste this complete block once per shell. It supports raw local UEFI variables in both libvirt XML forms. Firmware paths may use distribution symlinks. Their canonical targets must be distinct `OVMF_CODE` and `OVMF_VARS` files from the installed `edk2-ovmf` package. The profile assumes trusted host XML and a controlled backup directory. [Arch OVMF files](https://archlinux.org/packages/extra/any/edk2-ovmf/files/) · [libvirt firmware representation](https://libvirt.org/formatdomain.html#operating-system-booting)

```fish
function kvm_cold --argument-names name
    set -l names (virsh -c qemu:///system list --all --state-shutoff --persistent --no-autostart --without-managed-save --without-checkpoint --name); or return 1
    contains -- "$name" $names; or begin
        echo "Check power, persistence, autostart, managed-save and checkpoint state for $name." >&2
        return 1
    end
end

function kvm_profile --argument-names xml
    virt-xml-validate "$xml" domain >/dev/null; or return 1
    set -l uuid (xmllint --nonet --xpath 'string(/domain/uuid)' "$xml"); or return 1
    string match --quiet --regex '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' -- "$uuid"; or begin
        echo 'Expected the canonical domain UUID from an inactive libvirt definition.' >&2
        return 1
    end
    set -l d /domain/devices
    set -l os /domain/os
    set -l disk "$d"'/disk[@device="disk" and @type="file" and driver/@name="qemu" and driver/@type="qcow2"
            and target/@bus="scsi" and not(readonly or shareable)]'
    set -l cd "$d"'/disk[@device="cdrom" and @type="file" and readonly and not(source[@* or *])]'
    set -l nv "$os"'/nvram[(not(@type) or @type="file") and (not(@format) or @format="raw") and (not(@templateFormat)
            or @templateFormat="raw") and starts-with(@template,"/")]'
    set -l known 'self::emulator or self::disk or self::controller or self::input or self::channel
            or self::serial or self::console or self::graphics or self::video or self::rng or self::memballoon
            or self::audio or self::watchdog'
    set -l agent 'channel[@type="unix" and target/@type="virtio" and target/@name="org.qemu.guest_agent.0"
            and not(source[@*[name()!="mode"] or *])]'
    set -l local_display 'graphics[@type="spice" and not(@listen or @socket or @port!="-1" or @tlsPort!="-1"
            or @websocket!="-1") and count(listen)=1 and listen[@type="none" and not(@address or @network
            or @socket)] and clipboard/@copypaste="no" and filetransfer/@enable="no" and not(gl[@enable="yes"
            or @rendernode])]'
    set -l checks \
        '/domain[@type="kvm"]/os/type[@arch="x86_64" and (.="hvm") and (@machine="q35" or starts-with(@machine,"pc-q35-"))]' \
        'not(/domain/*[not(self::name or self::uuid or self::genid or self::description or self::title
            or self::memory or self::currentMemory or self::vcpu or self::resource or self::os or self::features
            or self::cpu or self::clock or self::on_poweroff or self::on_reboot or self::on_crash or self::pm
            or self::devices or self::seclabel)])' \
        'not(//*[namespace-uri()!=""] | //@*[namespace-uri()!=""] | //seclabel[* or @type="static"]
            | /domain/resource/*[not(self::partition)])' \
        "not($os/*[not(self::type or self::firmware or self::loader or self::nvram or self::boot or self::bootmenu)])" \
        "count($os/loader[@type='pflash' and @readonly='yes' and (not(@format) or @format='raw') and not(@stateless='yes')
            and starts-with(normalize-space(.),'/')])=1" \
        "count($nv)=1 and count($nv/text()[normalize-space()] | $nv/source/@file)=1 and starts-with(normalize-space(($nv/text()[normalize-space()]
            | $nv/source/@file)[1]),'/') and not($nv/*[not(self::source)] | $nv/source/* | $nv/source/@*[name()!='file'])" \
        "count($d/disk)=1+count($cd) and count($cd)<=1 and count($disk)=1 and count($disk/source/@file)=1
            and starts-with($disk/source/@file,'/')" \
        "not($d/disk/*[not(self::driver or self::source or self::target or self::readonly or self::backingStore
            or self::alias or self::address or self::boot)] | $d/disk/source/* | $d/disk/source/@*[name()!='file'
            and name()!='index'] | $d/disk/backingStore[* or @type] | $d/disk/driver/*)" \
        "not($d/*[not($known)]) and count($d/channel)=1 and count($d/$agent)=1" \
        "count($d/graphics)=1 and count($d/$local_display)=1" \
        'not(/domain/devices/*[self::serial or self::console][@type!="pty" or source[@* or *] or log])' \
        'not(/domain/devices/input[not(@type="mouse" or @type="keyboard" or @type="tablet") or source]
            | /domain/devices//log | /domain/devices//redirfilter | /domain/devices//rom[@file])' \
        'not(/domain/devices/watchdog[not(@model="itco" and @action="reset")] | /domain/devices/audio[not(@type="none"
            or @type="spice") or *])' \
        'not(/domain/devices/video/model[@type!="virtio" or acceleration[@accel3d="yes" or @rendernode]]
            | /domain/devices/rng[not(@model="virtio" and backend/@model="random" and normalize-space(backend)="/dev/urandom")
            or backend/*])' \
        'not(/domain/devices/emulator[normalize-space()!="/usr/bin/qemu-system-x86_64"] | /domain/devices//backenddomain
            | /domain/devices//source/@path | /domain//@file[not(parent::source[parent::disk[@device="disk"]
            or parent::nvram])])'
    for check in $checks
        set -l result (xmllint --nonet --xpath "boolean($check)" "$xml"); or return 1
        test "$result" = true; or begin
            echo "Unsupported offline profile. XML check failed: $check" >&2
            return 1
        end
    end
end


function kvm_vars --argument-names xml
    xmllint --nonet --xpath 'normalize-space((/domain/os/nvram/text()[normalize-space()] | /domain/os/nvram/source/@file)[1])' "$xml"
end

function kvm_firmware_sums --argument-names xml
    set -l loader (xmllint --nonet --xpath 'normalize-space(/domain/os/loader)' "$xml"); or return 1
    set -l template (xmllint --nonet --xpath 'string(/domain/os/nvram/@template)' "$xml"); or return 1
    set -l code_path (command realpath --canonicalize-existing -- "$loader"); or return 1
    set -l vars_path (command realpath --canonicalize-existing -- "$template"); or return 1
    string match -qr '/OVMF_CODE([._-][[:alnum:]-]+)*\.fd$' -- "$code_path"; or return 1
    string match -qr '/OVMF_VARS([._-][[:alnum:]-]+)*\.fd$' -- "$vars_path"; or return 1
    command test "$code_path" -ef "$vars_path"; and return 1
    for file in "$code_path" "$vars_path"
        test -f "$file"; and test -s "$file"; or return 1
        set -l owner (pacman -Qoq -- "$file"); or return 1
        test "$owner" = edk2-ovmf; or return 1
    end
    sha256sum -- "$loader" "$template"
end

function kvm_separate_files --argument-names xml disk nvram
    set -l code (xmllint --nonet --xpath 'normalize-space(/domain/os/loader)' "$xml"); or return 1
    set -l template (xmllint --nonet --xpath 'string(/domain/os/nvram/@template)' "$xml"); or return 1
    set -l inodes (sudo stat -Lc '%d:%i' -- "$code" "$template" "$disk" "$nvram"); or return 1
    set -l unique (printf '%s\n' $inodes | sort --unique); or return 1
    test (count $unique) -eq 4; or begin
        echo 'Disk, writable VARS, firmware CODE and template must be four distinct files.' >&2
        return 1
    end
end

function kvm_image_size --argument-names image
    set -l reader qemu-img
    if test "$argv[2]" = --privileged
        set reader sudo qemu-img
    end
    set -l info ($reader info -f qcow2 --output=json "$image"); or return 1
    printf '%s\n' $info | jq -er '
        select(.format=="qcow2" and (.encrypted!=true) and (.["dirty-flag"]!=true)
        and (has("backing-filename")|not) and (has("full-backing-filename")|not)
        and (.["format-specific"].data | type=="object" and (has("data-file")|not)
        and ((.corrupt // false)==false) and ((.bitmaps // [])|length==0)))
        | .["virtual-size"] | select(type=="number" and .>0)'
end

function kvm_file_matches --argument-names manifest expected file
    set -l reader sha256sum
    if test "$argv[4]" = --privileged
        set reader sudo sha256sum
    end
    set -l line ($reader -- "$file"); or return 1
    set -l hash (string split -m1 ' ' -- "$line")[1]
    set -l entry (string match -- "*  $expected" < "$manifest"); or return 1
    test "$entry" = "$hash  $expected"; or begin
        echo "Copied $expected differs from the verified manifest." >&2
        return 1
    end
end

function verify_kvm_baseline --argument-names dir manifest
    if test -z "$manifest"
        set manifest "$dir/SHA256SUMS"
    end
    test -d "$dir"; and test ! -L "$dir"; or return 1
    set -l files domain.xml disk.qcow2 uefi-vars.fd
    if test -e "$dir/firmware.sha256"; or test -L "$dir/firmware.sha256"
        set -a files firmware.sha256
    end
    for file in $files SHA256SUMS
        test -f "$dir/$file"; and test -s "$dir/$file"; and test ! -L "$dir/$file"; or return 1
    end
    set -l sums (env -C "$dir" sha256sum -- $files); or return 1
    printf '%s\n' $sums | cmp --silent -- - "$manifest"; or begin
        echo 'Manifest differs from the expected filenames and hashes.' >&2
        return 1
    end
    kvm_profile "$dir/domain.xml"; or return 1
    set -l firmware (kvm_firmware_sums "$dir/domain.xml"); or return 1
    if contains -- firmware.sha256 $files
        printf '%s\n' $firmware | cmp --silent -- - "$dir/firmware.sha256"; or begin
            echo 'OVMF CODE or template differs from the baseline.' >&2
            return 1
        end
    else
        echo '7.0 baseline has no firmware record. Verify host firmware compatibility independently before boot.' >&2
    end
    set -l template (xmllint --nonet --xpath 'string(/domain/os/nvram/@template)' "$dir/domain.xml"); or return 1
    set -l template_size (stat -Lc %s -- "$template"); or return 1
    set -l vars_size (stat -Lc %s -- "$dir/uefi-vars.fd"); or return 1
    test "$template_size" = "$vars_size"; or return 1
    kvm_image_size "$dir/disk.qcow2" >/dev/null; or return 1
    qemu-img check -f qcow2 "$dir/disk.qcow2"; or return 1
    echo 'Verified baseline files and offline definition.'
end

function save_kvm_baseline --argument-names backup_mount expected_uuid parent
    if test -z "$parent"
        set parent "$backup_mount"
    end
    set -e -g kvm_baseline
    set -l vm cachyos-guest
    test -n "$expected_uuid"; or return 1
    set -l mounted_uuid (findmnt --noheadings --raw --mountpoint "$backup_mount" --output UUID); or return 1
    test "$mounted_uuid" = "$expected_uuid"; or begin
        echo 'Backup filesystem UUID differs from the selected volume.' >&2
        return 1
    end
    set -l mount_id (findmnt --noheadings --raw --mountpoint "$backup_mount" --output ID); or return 1
    kvm_cold "$vm"; or return 1
    test -d "$parent"; and test -w "$parent"; and test -x "$parent"; or return 1
    set -l parent_id (findmnt --noheadings --raw --target "$parent" --output ID); or return 1
    test "$parent_id" = "$mount_id"; or return 1
    set -l dir (mktemp -d -- "$parent/$vm.XXXXXXXX"); or return 1
    set -l uid (id -u); or return 1
    set -l owner_mode (stat -c '%u:%a' -- "$dir"); or return 1
    test -d "$dir"; and test ! -L "$dir"; and test "$owner_mode" = "$uid:700"; or begin
        echo "Backup needs an owned private directory with mode 0700: $dir" >&2
        return 1
    end
    echo "Backup directory: $dir"
    set -l xml "$dir/domain.xml"
    virsh -c qemu:///system dumpxml "$vm" --inactive > "$xml"; or return 1
    kvm_profile "$xml"; or return 1
    kvm_firmware_sums "$xml" > "$dir/firmware.sha256"; or return 1
    set -l disk (xmllint --nonet --xpath 'string(/domain/devices/disk[@device="disk"]/source/@file)' "$xml"); or return 1
    set -l nvram (kvm_vars "$xml"); or return 1
    string match -qr '^/' -- "$nvram"; or return 1
    for file in "$disk" "$nvram"
        sudo test -f "$file"; and sudo test -s "$file"; and sudo test ! -L "$file"; or return 1
    end
    kvm_separate_files "$xml" "$disk" "$nvram"; or return 1
    set -l source_before (sudo stat -Lc '%d:%i:%s:%y:%z' -- "$disk" "$nvram"); or return 1
    set -l size (kvm_image_size "$disk" --privileged); or return 1
    sudo qemu-img check -f qcow2 "$disk"; or return 1
    set -l stage (sudo mktemp -d -- /var/tmp/cachyos-baseline.XXXXXXXX); or return 1
    echo "Private conversion directory: $stage"
    sudo qemu-img convert -f qcow2 -O qcow2 "$disk" "$stage/disk.qcow2"; or return 1
    sudo qemu-img compare -f qcow2 -F qcow2 "$disk" "$stage/disk.qcow2"; or return 1
    sudo cat -- "$stage/disk.qcow2" | dd of="$dir/disk.qcow2" bs=4M iflag=fullblock conv=sparse,fsync status=none
    for rc in $pipestatus
        test "$rc" -eq 0; or return 1
    end
    set -l stage_sum (sudo sha256sum -- "$stage/disk.qcow2"); or return 1
    set -l copy_sum (sha256sum < "$dir/disk.qcow2"); or return 1
    test (string split -m1 ' ' -- "$stage_sum")[1] = (string split -m1 ' ' -- "$copy_sum")[1]; or return 1
    sudo cat -- "$nvram" > "$dir/uefi-vars.fd"; or return 1
    sudo cat -- "$nvram" | cmp --silent -- - "$dir/uefi-vars.fd"
    for rc in $pipestatus
        test "$rc" -eq 0; or return 1
    end
    set -l copied_size (kvm_image_size "$dir/disk.qcow2"); or return 1
    test "$copied_size" = "$size"; or return 1
    qemu-img check -f qcow2 "$dir/disk.qcow2"; or return 1
    set -l template (xmllint --nonet --xpath 'string(/domain/os/nvram/@template)' "$xml"); or return 1
    set -l template_size (stat -Lc %s -- "$template"); or return 1
    set -l vars_size (stat -Lc %s -- "$dir/uefi-vars.fd"); or return 1
    test "$template_size" = "$vars_size"; or return 1
    set -l source_after (sudo stat -Lc '%d:%i:%s:%y:%z' -- "$disk" "$nvram"); or return 1
    test (string join '|' -- $source_before) = (string join '|' -- $source_after); or return 1
    kvm_cold "$vm"; or return 1
    virsh -c qemu:///system dumpxml "$vm" --inactive | cmp --silent -- - "$xml"
    for rc in $pipestatus
        test "$rc" -eq 0; or return 1
    end
    set -l end_mount (findmnt --noheadings --raw --mountpoint "$backup_mount" --output ID); or return 1
    test "$end_mount" = "$mount_id"; or return 1
    set -l firmware_after (kvm_firmware_sums "$xml"); or return 1
    printf '%s\n' $firmware_after | cmp --silent -- - "$dir/firmware.sha256"; or return 1
    chmod 600 -- "$xml" "$dir/disk.qcow2" "$dir/uefi-vars.fd" "$dir/firmware.sha256"; or return 1
    env -C "$dir" sha256sum domain.xml disk.qcow2 uefi-vars.fd firmware.sha256 > "$dir/sums.pending"; or return 1
    env -C "$dir" sha256sum --check --strict sums.pending; or return 1
    sync -f "$dir"; or return 1
    # DANGER: remove only this attempt's temporary converted file, after its copy passed checks.
    sudo rm -- "$stage/disk.qcow2"; and sudo rmdir -- "$stage"; or return 1
    mv -T -- "$dir/sums.pending" "$dir/SHA256SUMS"; or return 1
    sync -f "$dir"; or return 1
    set -g kvm_baseline "$dir"
    echo "Baseline ready: $kvm_baseline"
end

function prepare_kvm_restore --argument-names baseline pool vars_dir
    set -e -g kvm_restore_name
    string match -qr '^/' -- "$baseline"; or return 1
    test -d "$baseline"; and test ! -L "$baseline"; or return 1
    set -l input_manifest "$baseline/SHA256SUMS"
    test -f "$input_manifest"; and test ! -L "$input_manifest"; and test -s "$input_manifest"; or return 1
    set -l review (mktemp -d); or return 1
    echo "Restore XML and verification records: $review"
    set -l manifest "$review/SHA256SUMS"
    set -l source_xml "$review/source.xml"
    cat -- "$input_manifest" > "$manifest"; or return 1
    verify_kvm_baseline "$baseline" "$manifest"; or return 1
    cat -- "$baseline/domain.xml" > "$source_xml"; or return 1
    kvm_file_matches "$manifest" domain.xml "$source_xml"; or return 1
    set -l conn -c qemu:///system
    set -l orig_uuid (xmllint --nonet --xpath 'string(/domain/uuid)' "$source_xml"); or return 1
    set -l ids (virsh $conn list --all --uuid); or return 1
    if contains -- "$orig_uuid" $ids
        set -l cold_ids (virsh $conn list --all --state-shutoff --without-managed-save --uuid); or return 1
        contains -- "$orig_uuid" $cold_ids; or begin
            echo 'The source UUID is present. Shut it down cleanly and resolve any managed save.' >&2
            return 1
        end
    end
    for directory in "$pool" "$vars_dir"
        string match -qr '^/' -- "$directory"; and sudo test -d "$directory"; or return 1
    end
    set -l disk (sudo mktemp --suffix=.qcow2 "$pool/cachyos-restore.XXXXXXXX"); or return 1
    echo "Restore disk: $disk"
    set -l name (basename -- "$disk" .qcow2); or return 1
    set -l vars (sudo mktemp --suffix=_VARS.fd "$vars_dir/$name.XXXXXXXX"); or return 1
    echo "Restore VARS: $vars"
    set -l xml "$review/restore.xml"
    sudo dd of="$disk" bs=4M iflag=fullblock conv=sparse,fsync status=none < "$baseline/disk.qcow2"; or return 1
    sudo dd of="$vars" bs=1M iflag=fullblock conv=fsync status=none < "$baseline/uefi-vars.fd"; or return 1
    kvm_file_matches "$manifest" disk.qcow2 "$disk" --privileged; or return 1
    kvm_file_matches "$manifest" uefi-vars.fd "$vars" --privileged; or return 1
    set -l new_uuid (cat /proc/sys/kernel/random/uuid); or return 1
    xmlstarlet ed \
        -u /domain/name -v "$name" -u /domain/uuid -v "$new_uuid" \
        -u /domain/genid -v '' \
        -u '/domain/devices/disk[@device="disk"]/source/@file' -v "$disk" \
        -u '/domain/os/nvram[not(source)]' -v "$vars" \
        -u '/domain/os/nvram/source/@file' -v "$vars" \
        "$source_xml" > "$xml"; or return 1
    kvm_profile "$xml"; or return 1
    set -l disk_path (xmllint --nonet --xpath 'string(/domain/devices/disk[@device="disk"]/source/@file)' "$xml"); or return 1
    set -l vars_path (kvm_vars "$xml"); or return 1
    test "$disk_path" = "$disk"; and test "$vars_path" = "$vars"; or return 1
    set -l names (virsh $conn list --all --name); or return 1
    set -l uuids (virsh $conn list --all --uuid); or return 1
    if test "$new_uuid" = "$orig_uuid"; or contains -- "$name" $names; or contains -- "$new_uuid" $uuids
        echo 'Restore identity collision. Retry with fresh destinations.' >&2
        return 1
    end
    virsh $conn define "$xml" --validate; or return 1
    echo "Registered $name. Checking the actual inactive definition."
    set -l actual "$review/registered.xml"
    virsh $conn dumpxml "$name" --inactive > "$actual"; or return 1
    kvm_profile "$actual"; and kvm_cold "$name"; or return 1
    set -l actual_uuid (xmllint --nonet --xpath 'string(/domain/uuid)' "$actual"); or return 1
    set -l actual_disk (xmllint --nonet --xpath 'string(/domain/devices/disk[@device="disk"]/source/@file)' "$actual"); or return 1
    set -l actual_vars (kvm_vars "$actual"); or return 1
    test "$actual_uuid" = "$new_uuid"; and test "$actual_disk" = "$disk"; and test "$actual_vars" = "$vars"; or return 1
    kvm_separate_files "$actual" "$actual_disk" "$actual_vars"; or return 1
    set -l actual_firmware (kvm_firmware_sums "$actual"); or return 1
    printf '%s\n' $actual_firmware > "$review/firmware.sha256"; or return 1
    if string match --quiet -- '*  firmware.sha256' < "$manifest"
        kvm_file_matches "$manifest" firmware.sha256 "$review/firmware.sha256"; or return 1
    else
        set -l source_firmware (kvm_firmware_sums "$source_xml"); or return 1
        printf '%s\n' $source_firmware | cmp --silent -- - "$review/firmware.sha256"; or return 1
    end
    set -g kvm_restore_name "$name"
    echo "Prepared $kvm_restore_name"
end
```
