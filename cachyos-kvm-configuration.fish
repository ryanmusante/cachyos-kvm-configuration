#!/usr/bin/env fish
# CachyOS KVM configuration for the Beelink GTR9 Pro
# Companion to the PDF guide. Run one named listing from the relevant phase.
# Use the same Fish session on each machine for steps that share state.
# SPDX-License-Identifier: MIT

# At file scope, Fish reports a block when this file is sourced.
status is-block
set -l kvm_guide_source_status $status
set -l kvm_guide_file (status filename)

if test (count $argv) -eq 0; or contains -- "$argv[1]" --help -h
    printf '%s\n' \
        'CachyOS KVM configuration | Fish companion' \
        'Run these commands from the directory containing this file.' \
        '' \
        '  fish ./cachyos-kvm-configuration.fish --list' \
        '  fish ./cachyos-kvm-configuration.fish --show STEP' \
        '  source ./cachyos-kvm-configuration.fish STEP [ARGUMENTS]' \
        '' \
        'Choose the step and machine named in the PDF. Check its result before continuing.' \
        'Source executable steps at a Fish prompt so later steps can reuse variables and functions.' \
        'Use --show to read one step. If a target lacks Fish, view the bootstrap steps as text.' \
        '' \
        'fish-014, fish-018  [cachyos-guest | cachyos-review-proxy] (default: cachyos-guest)' \
        'fish-020            [resume] (omit for a never-booted guest)' \
        'fish-044            [ABSOLUTE-MOUNT [ABSOLUTE-PARENT]] (default mount: /mnt/vm-backup)' \
        'recovery-functions  Load the host recovery helpers before P8, P9 or proxy selection.'
    return 0
end

switch "$argv[1]"
    case --list
        if test (count $argv) -ne 1
            echo 'Usage: fish ./cachyos-kvm-configuration.fish --list' >&2
            return 2
        end
        command awk -F ' *[|] *' '
            /^# Each case below/ { listings = 1; next }
            !listings { next }
            /^    case (fish-[0-9]+|recovery-functions)$/ {
                step = $0
                sub(/^    case /, "", step)
                getline
                sub(/^        # /, "")
                printf "%-19s %-12s %-17s %s\n", step, $1, $2, $3
            }
        ' "$kvm_guide_file"
        return $status

    case --show
        if test (count $argv) -ne 2
            echo 'Usage: fish ./cachyos-kvm-configuration.fish --show STEP' >&2
            return 2
        end
        command awk -v step="$argv[2]" '
            /^# Each case below/ { listings = 1; next }
            !listings { next }
            /^    case / {
                if (found) exit
                if ($0 == "    case " step && step ~ /^(fish-[0-9]+|recovery-functions)$/) found = 1
                next
            }
            /^end$/ { if (found) exit }
            found { sub(/^        /, ""); print }
            END { if (!found) { print "Unknown step. Use --list for the index." > "/dev/stderr"; exit 2 } }
        ' "$kvm_guide_file"
        return $status
end

if test $kvm_guide_source_status -ne 0
    echo 'To run a step in your current Fish shell, use: source ./cachyos-kvm-configuration.fish STEP' >&2
    return 2
end

# Validate optional step arguments before any system changes or prompts.
switch "$argv[1]"
    case fish-014 fish-018
        if test (count $argv) -gt 2; or begin
            set -q argv[2]; and not contains -- "$argv[2]" cachyos-guest cachyos-review-proxy
        end
            echo 'Choose cachyos-guest or cachyos-review-proxy.' >&2
            return 2
        end
    case fish-020
        if test (count $argv) -gt 2; or begin
            set -q argv[2]; and test "$argv[2]" != resume
        end
            echo 'To resume an interrupted installer, pass resume. For a first boot, omit it.' >&2
            return 2
        end
    case fish-044
        if test (count $argv) -gt 3
            echo 'Expected an optional absolute mount point and an optional absolute backup parent.' >&2
            return 2
        end
        for kvm_guide_path in $argv[2..]
            if not string match --quiet '/*' -- "$kvm_guide_path"; or string match --quiet --regex '[\r\n]' -- "$kvm_guide_path"
                echo 'Give the backup mount and parent as absolute, single-line paths.' >&2
                return 2
            end
        end
    case '*'
        if test (count $argv) -ne 1
            echo 'This step takes only its step ID. Use --help for supported arguments.' >&2
            return 2
        end
end

# Each case below corresponds to one complete source listing from the guide.
switch "$argv[1]"
    case fish-001
        # Migration | Host | Inventory the existing guest and libvirt networks
        virsh -c qemu:///system list --all
        virsh -c qemu:///system domblklist cachyos-guest --inactive --details
        virsh -c qemu:///system domiflist cachyos-guest --inactive
        virsh -c qemu:///system dominfo cachyos-guest
        virsh -c qemu:///system dumpxml cachyos-guest --inactive
        virsh -c qemu:///system dumpxml cachyos-guest
        virsh -c qemu:///system snapshot-list cachyos-guest --tree
        virsh -c qemu:///system checkpoint-list cachyos-guest --tree
        virsh -c qemu:///system net-list --all

    case fish-002
        # Migration | Host | Inspect the previous network hook and firewall
        sudo test -f /etc/libvirt/hooks/network; and sudo cat /etc/libvirt/hooks/network
        sudo test -d /etc/libvirt/hooks/network.d; and sudo ls -la /etc/libvirt/hooks/network.d
        sudo nft --handle list ruleset
        virsh -c qemu:///system net-info default
        virsh -c qemu:///system net-dumpxml default --inactive

    case fish-003
        # P0 | Host | Check CPU virtualization, memory and storage
        uname -r
        lscpu -e=CPU,CORE,SOCKET,ONLINE
        grep -m1 -ow svm /proc/cpuinfo
        stat --format='%F %A %n' /dev/kvm
        free -h
        df -hT /var/lib

    case fish-004
        # P1 | Host | Compare configured boot mounts with mounted devices
        findmnt --fstab --evaluate -o TARGET,SOURCE,FSTYPE
        findmnt -o TARGET,SOURCE,FSTYPE,OPTIONS

    case fish-005
        # P1 | Host | Upgrade the host and install Fish
        # DANGER: this upgrades the host. Confirm its boot mounts and recovery path first.
        sudo pacman -Syu --needed pacman-contrib fish

    case fish-006
        # P1 | Host | List pending package configuration merges
        sudo pacdiff --output

    case fish-007
        # P2 | Host | Inventory virtualization packages and daemon units
        pacman -Q qemu-desktop libvirt xmlstarlet virt-viewer edk2-ovmf passt qemu-img libxml2 jq gnupg
        set libvirt_units 'libvirtd*' 'virt*d*.socket' 'virt*d.service'
        systemctl list-unit-files --type=service,socket --no-pager $libvirt_units
        systemctl list-units --all --type=service,socket --no-pager $libvirt_units

    case fish-008
        # P2 | Host | Install the host virtualization packages
        # DANGER: this transaction can upgrade the host. Check its P1 boot mounts first.
        sudo pacman -Syu --needed qemu-desktop libvirt xmlstarlet virt-viewer edk2-ovmf passt qemu-img libxml2 jq gnupg

    case fish-009
        # P2 | Host | Enable the monolithic socket on a fresh host when appropriate
        sudo systemctl enable --now libvirtd.socket

    case fish-010
        # P2 | Host | Inspect libvirt, KVM, Q35 and firmware capabilities
        virsh -c qemu:///system uri
        virsh -c qemu:///system version
        virsh -c qemu:///system domcapabilities --virttype kvm --arch x86_64 --machine q35
        sudo virt-host-validate qemu
        pacman -Ql edk2-ovmf | grep -E 'OVMF_(CODE|VARS)|/qemu/firmware/.*json$'

    case fish-011
        # P3 | Host | Verify the installer signature and SHA-256 digest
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

    case fish-012
        # P3 | Host | Inventory live and persistent domain storage
        function inventory_lab_storage
            set -l conn -c qemu:///system
            for view in live persistent
                set -l filters --uuid
                set -l xml_flags
                if test "$view" = persistent
                    set -a filters --all --persistent
                    set xml_flags --inactive
                end
                set -l guests (virsh --quiet $conn list $filters); or return 1
                for guest in $guests
                    printf '\n%s %s ' "$view" "$guest"
                    virsh $conn domname "$guest"; or return 1
                    virsh $conn dumpxml "$guest" $xml_flags; or return 1
                end
            end
        end
        inventory_lab_storage

    case fish-013
        # P3 | Host | Create a transient pool when an existing pool cannot be reused
        sudo mkdir -p /var/lib/libvirt/images
        and virsh -c qemu:///system pool-create-as cachyos-images dir --target /var/lib/libvirt/images

    case fish-014
        # P3 | Host | Select the VM and inspect its directory pool
        set lab_vm cachyos-guest
        if set -q argv[2]
            set lab_vm "$argv[2]"
        end
        read -P 'Directory pool name: ' pool
        virsh -c qemu:///system pool-dumpxml "$pool"
        sudo df -hT /var/lib/libvirt/images
        virsh -c qemu:///system list --all
        virsh -c qemu:///system pool-refresh "$pool"
        and virsh -c qemu:///system vol-list "$pool"

    case fish-015
        # P3 | Host | Stage the verified ISO and create a fresh disk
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
            set -l pool_xml (virsh $conn pool-dumpxml "$pool_name"); or return 1
            set -l root (printf '%s\n' $pool_xml | xmllint --xpath 'string(/pool[@type="dir"]/target/path)' -); or return 1
            test "$root" = "$base"; or return 1
            virsh $conn pool-refresh "$pool_name"; or return 1
            for path in "$disk" "$media"
                sudo test ! -e "$path"; and sudo test ! -L "$path"; or return 1
            end
            sudo dd of="$media" bs=4M conv=excl status=none < "$kvm_iso_path"; or return 1
            printf '%s  %s\n' "$kvm_iso_digest" "$media" | sudo sha256sum --check --strict -; or return 1
            sudo chmod 0644 "$media"; or return 1
            virsh $conn vol-create-as "$pool_name" "$vm.qcow2" 60GiB --allocation 0 --format qcow2; or return 1
            set -l created (virsh --quiet $conn vol-path --pool "$pool_name" "$vm.qcow2"); or return 1
            test "$created" = "$disk"; or return 1
            set -g kvm_prepared_vm "$vm"
            echo "Prepared disk and installation media for $vm"
        end
        prepare_lab_storage "$lab_vm" "$pool"

    case fish-017
        # P3 | Host | Validate and define the guest from the XML template
        function define_lab_guest --argument-names vm
            set -eg kvm_new_uuid
            contains -- "$vm" cachyos-guest cachyos-review-proxy; or return 1
            test "$kvm_prepared_vm" = "$vm"; or return 1
            set -l conn -c qemu:///system
            set -l template "$HOME/cachyos-guest-install.xml"
            set -l base /var/lib/libvirt/images
            set -l work (mktemp -d); or return 1
            set -l xml "$work/domain.xml"
            set -l uuid (cat /proc/sys/kernel/random/uuid); or return 1
            set -l edits -u /domain/name -v "$vm" \
                -s '/domain[not(uuid)]' -t elem -n uuid -v "$uuid" \
                -u '/domain/devices/disk[@device="disk"]/source/@file' -v "$base/$vm.qcow2" \
                -u '/domain/devices/disk[@device="cdrom"]/source/@file' -v "$base/$vm-install.iso"
            if test "$vm" = cachyos-review-proxy
                set -a edits -d '/domain/memory/@unit | /domain/currentMemory/@unit' \
                    -i '/domain/memory | /domain/currentMemory' -t attr -n unit -v GiB \
                    -u '/domain/memory | /domain/currentMemory' -v 4 -u /domain/vcpu -v 2 \
                    -u /domain/cpu/topology/@cores -v 2 -u /domain/cpu/topology/@threads -v 1 \
                    -u '/domain/cpu/topology/@sockets | /domain/cpu/topology/@dies | /domain/cpu/topology/@clusters' -v 1
            end
            xmlstarlet ed $edits "$template" > "$xml"; or return 1
            virt-xml-validate "$xml" domain; or return 1
            set -l identity (xmllint --xpath 'string(/domain[not(os/nvram/text()[normalize-space()]) and not(os/nvram/source)]/name)' "$xml"); or return 1
            test "$identity" = "$vm"; or return 1
            set -l rendered_uuid (xmllint --xpath 'string(/domain/uuid)' "$xml"); or return 1
            test "$rendered_uuid" = "$uuid"; or return 1
            set -l domains (virsh $conn list --all --name); or return 1
            if contains -- "$vm" $domains
                echo "Domain already exists: $vm" >&2
                return 1
            end
            virsh $conn define --validate "$xml"; or return 1
            echo "Registered $vm ($uuid) from $xml"
            set -l registered_uuid (virsh --quiet $conn domuuid "$vm"); or return 1
            test "$registered_uuid" = "$uuid"; or return 1
            virsh $conn dumpxml "$uuid" --inactive --xpath '/domain/os'; or return 1
            virsh $conn domblklist "$uuid" --inactive --details; or return 1
            virsh $conn domiflist "$uuid" --inactive; or return 1
            set -g kvm_new_uuid "$uuid"
            echo "Defined $vm ($uuid) from $xml"
        end
        define_lab_guest "$lab_vm"

    case fish-018
        # P3 | Host | Resume a defined guest by its recorded UUID
        set lab_vm cachyos-guest
        if set -q argv[2]
            set lab_vm "$argv[2]"
        end
        read -P 'Verified domain UUID: ' kvm_new_uuid
        virsh -c qemu:///system domname "$kvm_new_uuid"
        and virsh -c qemu:///system dominfo "$kvm_new_uuid"
        and virsh -c qemu:///system domblklist "$kvm_new_uuid" --inactive --details
        and virsh -c qemu:///system dumpxml "$kvm_new_uuid" --inactive --xpath '/domain/os'

    case fish-019
        # P3 | Host | Load the installer boot checks
        function lab_boot_xml --argument-names vm uuid stage
            contains -- "$vm" cachyos-guest cachyos-review-proxy; or return 1
            contains -- "$stage" first resume installed; or return 1
            set -l conn -c qemu:///system
            set -l eligible (virsh $conn list --all --persistent --state-shutoff --without-managed-save --uuid); or return 1
            contains -- "$uuid" $eligible; or begin
                echo 'Expected a persistent, shut-off UUID without a managed save.' >&2
                return 1
            end
            set -l xml (virsh $conn dumpxml "$uuid" --inactive); or return 1
            set -l disk "/var/lib/libvirt/images/$vm.qcow2"
            set -l cd '/domain/devices/disk[@device="cdrom" and @type="file" and readonly and target[@dev="sdb" and @bus="sata"]]'
            set -l devices /domain/devices
            set -l network "$devices"'/interface[@type="user" and model/@type="virtio" and backend/@type="passt" and not(portForward)]'
            set -l display "$devices"'/graphics[@type="spice" and not(@listen or @socket or @port!="-1" or @tlsPort!="-1")
                and count(listen)=1 and listen[@type="none" and not(@address or @network or @socket)]
                and clipboard/@copypaste="no" and filetransfer/@enable="no" and not(gl[@enable="yes" or @rendernode])]'
            set -l agent "$devices"'/channel[@type="unix" and target[@type="virtio" and @name="org.qemu.guest_agent.0"]
                and not(source[@*[name()!="mode"] or *])]'
            set -l check "/domain[name='$vm' and uuid='$uuid'] and count(/domain/devices/disk)=2 and count($cd)=1
                and /domain/devices/disk[@type='file' and @device='disk' and not(readonly or shareable)
                    and driver/@type='qcow2' and source/@file='$disk' and target[@dev='sda' and @bus='scsi']]
                and count($devices/interface)=1 and $network and count($devices/graphics)=1 and $display
                and count($devices/channel)=1 and $agent and not($devices/*[self::filesystem or self::hostdev
                    or self::redirdev or self::shmem or self::vsock])"
            set -l matches (printf '%s\n' $xml | xmllint --xpath "boolean($check)" -); or return 1
            test "$matches" = true; or begin
                echo 'Registered identity, storage, network or console devices differ from P3.' >&2
                return 1
            end
            sudo test -f "$disk"; and sudo test -s "$disk"; and sudo test ! -L "$disk"; or return 1
            set -l nv '/domain/os/nvram[(not(@type) or @type="file") and (not(@format) or @format="raw")
                and (not(@templateFormat) or @templateFormat="raw")]'
            set -l code (printf '%s\n' $xml | xmllint --xpath 'string(/domain/os/loader[@type="pflash" and @readonly="yes" and (not(@format) or @format="raw") and not(@stateless="yes")])' -); or return 1
            set -l template (printf '%s\n' $xml | xmllint --xpath "string($nv/@template)" -); or return 1
            set -l vars (printf '%s\n' $xml | xmllint --xpath "string(($nv/text()[normalize-space()] | $nv/source/@file)[1])" -); or return 1
            for firmware in "$code" "$template"
                string match -qr '^/' -- "$firmware"; and sudo test -f "$firmware"; and sudo test -s "$firmware"; or return 1
                sudo test ! "$firmware" -ef "$disk"; or return 1
            end
            sudo test ! "$code" -ef "$template"; or return 1
            string match -qr '^/' -- "$vars"; and sudo test ! -L "$vars"; or return 1
            if test "$stage" = first
                sudo test ! -e "$vars"; or return 1
            else
                sudo test -f "$vars"; and sudo test -s "$vars"; or begin
                    echo 'Expected existing writable UEFI variables. Stop and inspect the stored boot state.' >&2
                    return 1
                end
                for file in "$disk" "$code" "$template"
                    sudo test ! "$vars" -ef "$file"; or return 1
                end
                set -l sizes (sudo stat -Lc %s -- "$vars" "$template"); or return 1
                test "$sizes[1]" = "$sizes[2]"; or begin
                    echo 'The raw writable VARS size differs from its firmware template.' >&2
                    return 1
                end
            end
            printf '%s\n' $xml
        end

        function boot_new_lab_guest --argument-names vm uuid stage
            if test -z "$stage"
                set stage first
            end
            contains -- "$stage" first resume; or return 1
            set -l xml (lab_boot_xml "$vm" "$uuid" "$stage"); or return 1
            set -l media (printf '%s\n' $xml | xmllint --xpath 'string(/domain/devices/disk[@device="cdrom"]/source/@file)' -); or return 1
            test "$media" = "/var/lib/libvirt/images/$vm-install.iso"; or return 1
            sudo test -f "$media"; and sudo test ! -L "$media"; or return 1
            string match -qr '^[a-f0-9]{64}$' -- "$kvm_iso_digest"; or return 1
            printf '%s  %s\n' "$kvm_iso_digest" "$media" | sudo sha256sum --check --strict -; or return 1
            virsh -c qemu:///system start "$uuid"; and virt-viewer --connect qemu:///system --attach "$uuid"
        end

    case fish-020
        # P3 | Host | Boot the verified installer for the first time or resume it
        boot_new_lab_guest "$lab_vm" "$kvm_new_uuid" $argv[2]

    case fish-021
        # P4 | Live ISO | Check UEFI, the target disk and installer connectivity
        ls -d /sys/firmware/efi/efivars
        lsblk -o NAME,SIZE,TYPE,MODEL,FSTYPE,MOUNTPOINTS
        ip -brief address
        ip -4 route show default
        curl --disable --proto '=https' --proto-redir '=https' --location --fail --show-error --silent --output /dev/null --max-time 15 --write-out 'HTTPS %{response_code}\n' https://cachyos.org/

    case fish-022
        # P4 | Host | Eject installer media and boot the installed guest
        function boot_installed_lab_guest --argument-names vm uuid
            set -l conn -c qemu:///system
            set -l xml (lab_boot_xml "$vm" "$uuid" installed); or return 1
            set -l drive '/domain/devices/disk[@device="cdrom" and @type="file" and readonly and target[@dev="sdb" and @bus="sata"]]'
            set -l media (printf '%s\n' $xml | xmllint --xpath "string($drive/source/@file)" -); or return 1
            if test -n "$media"
                test "$media" = "/var/lib/libvirt/images/$vm-install.iso"; or return 1
                virsh $conn change-media "$uuid" sdb --eject --config; or return 1
            end
            set -l checked (lab_boot_xml "$vm" "$uuid" installed); or return 1
            set -l tray 'not(source[@*[name()!="index"] or *])'
            set -l empty (printf '%s\n' $checked | xmllint --xpath 'count('$drive'['$tray'])' -); or return 1
            test "$empty" = 1; or return 1
            virsh $conn domblklist "$uuid" --inactive --details; or return 1
            virsh $conn start "$uuid"; and virt-viewer --connect qemu:///system --attach "$uuid"
        end
        boot_installed_lab_guest "$lab_vm" "$kvm_new_uuid"

    case fish-023
        # P4 | Installed guest | Inspect the installed guest's EFI system partition
        findmnt --mountpoint /boot --types vfat --output TARGET,SOURCE,FSTYPE

    case fish-024
        # P4 | Installed guest | Update the guest and install Fish and integration tools
        # DANGER: this upgrades the installed guest after confirming its /boot mount.
        findmnt --mountpoint /boot --types vfat --output TARGET,SOURCE,FSTYPE && sudo pacman -Syu --needed fish qemu-guest-agent pciutils

    case fish-025
        # P4 | Installed guest | Start and check the guest agent
        sudo systemctl start qemu-guest-agent.service
        and systemctl is-active qemu-guest-agent.service

    case fish-026
        # P4 | Installed guest | Inspect boot entries, mounts and virtio devices
        sudo bootctl status
        sudo bootctl list
        findmnt --mountpoint /boot
        findmnt --mountpoint /
        lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
        lspci -nnk
        ls -l /dev/virtio-ports/org.qemu.guest_agent.0

    case fish-027
        # P4 | Host | Confirm the running guest uses KVM and answers the agent
        set running_uuids (virsh -c qemu:///system list --state-running --uuid)
        and contains -- "$kvm_new_uuid" $running_uuids
        and set live_xml (virsh -c qemu:///system dumpxml "$kvm_new_uuid")
        and set live_type (printf '%s\n' $live_xml | xmllint --nonet --xpath 'string(/domain/@type)' -)
        and test "$live_type" = kvm
        and printf 'Running KVM domain: %s\n' "$kvm_new_uuid"
        and virsh -c qemu:///system guestinfo "$kvm_new_uuid" --os
        and virsh -c qemu:///system domifaddr "$kvm_new_uuid" --source agent

    case fish-028
        # P4 | Host | Collect boot or console diagnostics for a recorded guest
        read -P 'Recorded UUID of the affected guest: ' diag_uuid
        and string match --quiet --regex '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' -- "$diag_uuid"
        and set diag_name (virsh --quiet -c qemu:///system domname "$diag_uuid")
        and string match --quiet --regex '^(cachyos-guest|cachyos-review-proxy|cachyos-restore[.][[:alnum:]]+)$' -- "$diag_name"
        and virsh -c qemu:///system domstate "$diag_uuid" --reason
        and virsh -c qemu:///system domblklist "$diag_uuid" --inactive --details
        and set diag_log "/var/log/libvirt/qemu/$diag_name.log"
        and if sudo test -f "$diag_log"
            sudo tail --lines=60 -- "$diag_log"
        end

    case fish-029
        # P5 | Review guest | Install review tools and create the source directory
        # DANGER: the following transaction also upgrades installed guest packages.
        findmnt --mountpoint /boot --types vfat --output TARGET,SOURCE,FSTYPE
        and sudo pacman -Syu --needed git diffutils fish ripgrep curl less
        and mkdir -p -- "$HOME/src"

    case fish-030
        # P5 | Review guest | Load the offline checkout verification function
        function verify_review_checkout --argument-names repo revision
            contains -- "$repo" ry-install ry-verify; or return 1
            string match -qr '^[0-9a-f]{40}$' -- "$revision"; or return 1
            set -l dir "$HOME/src/$repo"
            test -d "$dir/.git"; and test ! -L "$dir"; and test ! -L "$dir/.git"; or return 1
            test -f "$dir/$repo.fish"; and test ! -L "$dir/$repo.fish"; or return 1
            set -l checkout git --no-replace-objects -C "$dir"
            set -l top ($checkout rev-parse --show-toplevel); or return 1
            command test "$top" -ef "$dir"; or return 1
            set -l origins ($checkout config --local --get-all remote.origin.url); or return 1
            test (count $origins) -eq 1; and test "$origins[1]" = "https://github.com/ryanmusante/$repo.git"; or return 1
            set -l branch ($checkout symbolic-ref --quiet HEAD); or return 1
            set -l head ($checkout rev-parse --verify HEAD); or return 1
            test "$branch" = refs/heads/sandbox; and test "$head" = "$revision"; or return 1
            set -l replacements ($checkout for-each-ref --format='%(refname)' refs/replace/); or return 1
            test (count $replacements) -eq 0; or return 1
            set -l tracked ($checkout ls-files -v); or return 1
            if string match -qr '^[a-zS] ' -- $tracked
                echo "Inspect skip-worktree or assume-unchanged flags: $dir" >&2
                return 1
            end
            set -l changes ($checkout --no-optional-locks status --porcelain=v1 --untracked-files=all --ignored --ignore-submodules=none); or return 1
            if test (count $changes) -gt 0
                echo "Checkout has local files or changes: $dir" >&2
                return 1
            end
            set -l pinned_blob ($checkout rev-parse --verify "$revision:$repo.fish"); or return 1
            set -l working_blob ($checkout hash-object --no-filters -- "$dir/$repo.fish"); or return 1
            test "$working_blob" = "$pinned_blob"; or return 1
            fish --no-config --no-execute "$dir/$repo.fish"; or return 1
            printf 'Verified %s at %s\n' "$repo" "$head"
        end

    case fish-031
        # P5 | Review guest | Stage and verify both pinned source revisions
        function stage_review --argument-names repo revision
            contains -- "$repo" ry-install ry-verify; or return 1
            string match -qr '^[0-9a-f]{40}$' -- "$revision"; or return 1
            set -l dir "$HOME/src/$repo"
            if not test -e "$dir"; and not test -L "$dir"
                git clone --no-checkout --config user.name=Sandbox --config user.email=sandbox@kvm.invalid \
                    "https://github.com/ryanmusante/$repo.git" "$dir"; or return 1
                git -C "$dir" cat-file -e "$revision^{commit}"
                or git -C "$dir" fetch --no-tags origin "$revision"; or return 1
                git -C "$dir" switch --create sandbox "$revision"; or return 1
            end
            verify_review_checkout "$repo" "$revision"
        end
        stage_review ry-install 72389257f3cfd604e6fa9fac1d21f36bb1002561
        and stage_review ry-verify 39caf4042bb16fd809f4f6ac4b010eb63b87f3b4

    case fish-032
        # P5 | Review guest | Inspect branch state, commits and declared versions
        for repo in ry-install ry-verify
            git -C "$HOME/src/$repo" status --short --branch
            git -C "$HOME/src/$repo" rev-parse HEAD
            rg --max-count 1 --only-matching '^set -g VERSION "[^"]+"' "$HOME/src/$repo/$repo.fish"
        end

    case fish-033
        # P5 | Review guest | Download and inspect the optional cloud client installer
        set claude_setup_dir (mktemp -d)
        and test -d "$claude_setup_dir"
        and curl --disable --proto '=https' --proto-redir '=https' --fail --silent --show-error --location \
            --output "$claude_setup_dir/install.part" https://claude.ai/install.sh
        and test -s "$claude_setup_dir/install.part"
        and mv -- "$claude_setup_dir/install.part" "$claude_setup_dir/install.sh"
        and less -- "$claude_setup_dir/install.sh"

    case fish-034
        # P5 | Review guest | Run the inspected client installer and display its version
        test -n "$claude_setup_dir"
        and test -f "$claude_setup_dir/install.sh"
        and chmod u+x "$claude_setup_dir/install.sh"
        and "$claude_setup_dir/install.sh" stable
        and "$HOME/.local/bin/claude" --version

    case fish-035
        # P6 | Host | Select the original guest and inspect its persistent devices
        read -P 'Recorded UUID of cachyos-guest: ' offline_uuid
        and test -n "$offline_uuid"
        and set selected_source_uuid (virsh --quiet -c qemu:///system domuuid cachyos-guest)
        and test -n "$selected_source_uuid"
        and test "$selected_source_uuid" = "$offline_uuid"
        and env LC_ALL=C virsh -c qemu:///system dominfo "$offline_uuid"
        and virsh -c qemu:///system domiflist "$offline_uuid" --inactive
        and virsh -c qemu:///system dumpxml "$offline_uuid" --inactive

    case fish-036
        # P6 | Host | Load the cold-state and NIC verification functions
        function offline_guest_is_cold --argument-names uuid
            set -l cold (virsh -c qemu:///system list --all --persistent --state-shutoff --without-managed-save --uuid); or return 1
            contains -- "$uuid" $cold
        end

        function offline_guest_has_no_nic --argument-names uuid
            set -l xml (virsh -c qemu:///system dumpxml "$uuid" $argv[2..-1]); or return 1
            set -l id (printf '%s\n' $xml | xmllint --nonet --xpath 'string(/domain/uuid)' -); or return 1
            test "$id" = "$uuid"; or return 1
            set -l count_nic (printf '%s\n' $xml | xmllint --nonet --xpath 'count(/domain/devices/interface)' -); or return 1
            test "$count_nic" = 0; or begin
                echo "Guest still has $count_nic network interface(s)." >&2
                return 1
            end
        end

    case fish-037
        # P6 | Host | Open the verified cold guest definition for NIC removal
        set selected_source_uuid (virsh --quiet -c qemu:///system domuuid cachyos-guest)
        and test -n "$selected_source_uuid"
        and test "$selected_source_uuid" = "$offline_uuid"
        and offline_guest_is_cold "$offline_uuid"
        and virsh -c qemu:///system edit "$offline_uuid"

    case fish-038
        # P6 | Host | Inspect the edited inactive XML before boot
        virsh -c qemu:///system dumpxml "$offline_uuid" --inactive

    case fish-039
        # P6 | Host | Boot the offline guest and inspect its live devices
        set selected_source_uuid (virsh --quiet -c qemu:///system domuuid cachyos-guest)
        and test -n "$selected_source_uuid"
        and test "$selected_source_uuid" = "$offline_uuid"
        and offline_guest_is_cold "$offline_uuid"
        and offline_guest_has_no_nic "$offline_uuid" --inactive
        and virsh -c qemu:///system start "$offline_uuid"
        and set running (virsh -c qemu:///system list --state-running --uuid)
        and contains -- "$offline_uuid" $running
        and virsh -c qemu:///system domiflist "$offline_uuid"
        and virsh -c qemu:///system dumpxml "$offline_uuid"
        and offline_guest_has_no_nic "$offline_uuid"
        and virt-viewer --connect qemu:///system --attach "$offline_uuid"

    case fish-040
        # P6 | Guest console | Inspect links and IPv4 and IPv6 routing tables
        ip -brief link
        ip -4 route show table all
        ip -6 route show table all

    case fish-041
        # P7 | Host | Inspect the selected guest's previous autostart setting
        set selected_source_uuid (virsh --quiet -c qemu:///system domuuid cachyos-guest)
        and test -n "$selected_source_uuid"
        and test "$selected_source_uuid" = "$offline_uuid"
        and env LC_ALL=C virsh -c qemu:///system dominfo "$offline_uuid"

    case fish-042
        # P7 | Host | Disable and verify autostart for the original guest
        set selected_source_uuid (virsh --quiet -c qemu:///system domuuid cachyos-guest)
        and test -n "$selected_source_uuid"
        and test "$selected_source_uuid" = "$offline_uuid"
        and virsh -c qemu:///system autostart --disable "$offline_uuid"
        and set manual_domains (virsh -c qemu:///system list --all --persistent --no-autostart --uuid)
        and contains -- "$offline_uuid" $manual_domains
        and printf 'Manual start verified for %s\n' "$offline_uuid"

    case fish-043
        # P8 | Host | Identify the baseline source by its recorded UUID
        read -P 'Recorded source UUID of cachyos-guest: ' offline_uuid
        and string match --quiet --regex '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' -- "$offline_uuid"
        and set selected_source_uuid (virsh --quiet -c qemu:///system domuuid cachyos-guest)
        and test "$selected_source_uuid" = "$offline_uuid"
        and virsh -c qemu:///system domstate "$offline_uuid" --reason
        and virsh -c qemu:///system domblklist "$offline_uuid" --inactive --details
        and virsh -c qemu:///system dumpxml "$offline_uuid" --inactive

    case fish-044
        # P8 | Host | Select the backup mount and record its expected filesystem UUID
        set kvm_backup_mount /mnt/vm-backup
        if set -q argv[2]
            set kvm_backup_mount "$argv[2]"
        end
        set kvm_backup_parent "$kvm_backup_mount"
        if set -q argv[3]
            set kvm_backup_parent "$argv[3]"
        end
        lsblk -o NAME,MODEL,SERIAL,SIZE,FSTYPE,UUID,MOUNTPOINTS
        findmnt --mountpoint "$kvm_backup_mount" --output TARGET,SOURCE,FSTYPE,UUID,OPTIONS
        read -P 'Expected filesystem UUID of the backup volume: ' kvm_backup_uuid

    case fish-045
        # P8 | Host | Create a private backup parent if needed
        set mounted_uuid (findmnt --noheadings --raw --mountpoint "$kvm_backup_mount" --output UUID)
        and test -n "$kvm_backup_uuid"
        and test "$mounted_uuid" = "$kvm_backup_uuid"
        and set kvm_backup_parent (sudo mktemp -d -- "$kvm_backup_mount/cachyos-backups.XXXXXXXX")
        and sudo chown --no-dereference -- (id -u):(id -g) "$kvm_backup_parent"
        and echo "$kvm_backup_parent"

    case fish-046
        # P8 | Host | Confirm the recovery functions are loaded
        functions --query save_kvm_baseline verify_kvm_baseline prepare_kvm_restore
        and echo 'Recovery functions loaded'

    case fish-047
        # P8 | Host | Measure the cold disk and inspect available space
        set kvm_conn -c qemu:///system
        kvm_cold "$offline_uuid"
        and set selected_source_uuid (virsh --quiet $kvm_conn domuuid cachyos-guest)
        and test "$selected_source_uuid" = "$offline_uuid"
        and set kvm_space_uuid (findmnt --noheadings --raw --target "$kvm_backup_parent" --output UUID)
        and test -n "$kvm_backup_uuid"; and test "$kvm_space_uuid" = "$kvm_backup_uuid"
        and set kvm_source_xml (mktemp)
        and virsh $kvm_conn dumpxml "$offline_uuid" --inactive > "$kvm_source_xml"
        and kvm_profile "$kvm_source_xml"
        and set kvm_disk (xmllint --nonet --xpath 'string(/domain/devices/disk[@device="disk"]/source/@file)' "$kvm_source_xml")
        and sudo test -f "$kvm_disk"
        and sudo test ! -L "$kvm_disk"
        and kvm_image_size "$kvm_disk" --privileged >/dev/null
        and sudo qemu-img measure -f qcow2 -O qcow2 --output=json "$kvm_disk"
        and sudo stat -Lc 'Writable VARS bytes per copy: %s' -- (kvm_vars "$kvm_source_xml")
        and sudo df --block-size=1 --output=file,source,target,avail -- /var/tmp "$kvm_backup_parent" /var/lib/libvirt/images /var/lib/libvirt/qemu/nvram

    case fish-048
        # P8 | Host | Create the cold baseline and its manifest
        save_kvm_baseline "$kvm_backup_mount" "$kvm_backup_uuid" "$kvm_backup_parent" "$offline_uuid"

    case fish-049
        # P8 | Host | Capture a separate host recovery record if needed
        set kvm_conn -c qemu:///system
        test -n "$kvm_baseline"; and test -s "$kvm_baseline/SHA256SUMS"
        and set kvm_record (mktemp -d -- "$HOME/cachyos-recovery.XXXXXXXX")
        and printf 'Writing recovery record in %s\n' "$kvm_record"
        and set kvm_machine (xmllint --nonet --xpath 'string(/domain/os/type/@machine)' "$kvm_baseline/domain.xml")
        and pacman -Q edk2-ovmf > "$kvm_record/versions.txt"
        and virsh $kvm_conn version --daemon >> "$kvm_record/versions.txt"
        and virsh $kvm_conn capabilities --xpath /capabilities/host/cpu > "$kvm_record/host-cpu.xml"
        and virsh $kvm_conn domcapabilities --virttype kvm --arch x86_64 --machine "$kvm_machine" > "$kvm_record/domain-capabilities.xml"
        and cp -- "$kvm_baseline/SHA256SUMS" "$kvm_record/SHA256SUMS"
        and sync -f "$kvm_record"
        and printf 'Recovery record ready: %s\n' "$kvm_record"

    case fish-050
        # P9 | Host | Verify the baseline and prepare an independent restore
        read -P 'Absolute P8 baseline directory: ' kvm_baseline
        and read -P 'Independent SHA256SUMS path (Enter for the colocated manifest): ' kvm_trusted_manifest
        and prepare_kvm_restore "$kvm_baseline" /var/lib/libvirt/images /var/lib/libvirt/qemu/nvram "$kvm_trusted_manifest"

    case fish-051
        # P9 | Host | Inspect the prepared restore's identity and storage
        printf 'Name: %s\nUUID: %s\nDisk: %s\nWritable VARS: %s\n' "$kvm_restore_name" "$kvm_restore_uuid" "$kvm_restore_disk" "$kvm_restore_vars"
        and virsh -c qemu:///system domblklist "$kvm_restore_uuid" --inactive --details
        and virsh -c qemu:///system domiflist "$kvm_restore_uuid" --inactive
        and virsh -c qemu:///system dumpxml "$kvm_restore_uuid" --inactive
        and virsh -c qemu:///system dominfo "$kvm_restore_uuid"

    case fish-052
        # P9 | Host | Recheck the registered definition and boot the restore
        function boot_prepared_restore
            test -n "$kvm_restore_uuid"; and test -n "$kvm_restore_name"; and test -s "$kvm_restore_xml"; or return 1
            kvm_cold "$kvm_restore_uuid"; or return 1
            virsh -c qemu:///system dumpxml "$kvm_restore_uuid" --inactive | cmp --silent -- - "$kvm_restore_xml"
            set -l checked $pipestatus
            if test "$checked[1]" != 0; or test "$checked[2]" != 0
                echo 'The definition is unavailable or has changed since preparation. Recheck this domain before boot.' >&2
                return 1
            end
            virsh -c qemu:///system start "$kvm_restore_uuid"; or return 1
            virt-viewer --connect qemu:///system --attach "$kvm_restore_uuid"
        end
        boot_prepared_restore

    case fish-053
        # P9 | Host | Inspect the restore's live interfaces and XML
        virsh -c qemu:///system domiflist "$kvm_restore_uuid"
        and virsh -c qemu:///system dumpxml "$kvm_restore_uuid"

    case fish-054
        # P9 | Host | Query the restored guest's operating system and addresses
        virsh -c qemu:///system guestinfo "$kvm_restore_uuid" --os
        and virsh -c qemu:///system domifaddr "$kvm_restore_uuid" --source agent

    case fish-055
        # P9 | Restored guest | Check boot state and both independently recorded revisions
        findmnt --mountpoint / --output TARGET,SOURCE,FSTYPE,UUID
        and findmnt --mountpoint /boot --types vfat --output TARGET,SOURCE,FSTYPE,UUID
        and sudo bootctl status
        and sudo bootctl list
        and read -P 'Recorded full ry-install commit: ' expected_install
        and read -P 'Recorded full ry-verify commit: ' expected_verify
        and verify_review_checkout ry-install "$expected_install"
        and verify_review_checkout ry-verify "$expected_verify"
        and echo 'Both restored checkouts match the recorded revisions.'

    case fish-056
        # P9 | Host | Confirm the restore is cold and recheck the original baseline
        kvm_cold "$kvm_restore_uuid"
        and verify_kvm_baseline "$kvm_baseline" "$kvm_trusted_manifest"

    case fish-057
        # Connected 1 | Host | Load peer checks and select the tested P9 restore
        function review_identity --argument-names name uuid disk vars
            string match -qr '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' -- "$uuid"; or return 1
            string match -qr '^/' -- "$disk"; and string match -qr '^/' -- "$vars"; or return 1
            set -l xml (virsh -c qemu:///system dumpxml "$uuid" --inactive); or return 1
            set -l fields 'string(/domain/name)' 'string(/domain/uuid)' \
                'count(/domain/devices/disk[@device="disk"])' \
                'string(/domain/devices/disk[@device="disk"]/source/@file)' \
                'string((/domain/os/nvram/text()[normalize-space()] | /domain/os/nvram/source/@file)[1])'
            set -l expected "$name" "$uuid" 1 "$disk" "$vars"
            for i in (seq (count $fields))
                set -l value (printf '%s\n' $xml | xmllint --nonet --xpath "$fields[$i]" -); or return 1
                test "$value" = "$expected[$i]"; or return 1
            end
        end

        function review_interfaces --argument-names uuid layout
            set -l only 'count(/domain/devices/interface)'
            set -l nic '/domain/devices/interface'
            set -l udp "$nic"'[@type="udp" and model/@type="virtio" and source/@address="127.0.0.1"
                and source/local/@address="127.0.0.1"]'
            switch "$layout"
                case offline
                    set -f expect "$only=0"
                case review
                    set -f expect "$only=1 and $udp"'[mac/@address="52:54:00:58:06:02"
                        and source/@port="27940" and source/local/@port="27941"]'
                case proxy
                    set -f expect "$only=2 and $nic"'[@type="user" and backend/@type="passt"]'
                    set expect "$expect and $udp"'[mac/@address="52:54:00:58:06:01"
                        and source/@port="27941" and source/local/@port="27940"]'
                case '*'
                    return 1
            end
            if test (count $argv) -eq 2
                set -l running (virsh -c qemu:///system list --state-running --uuid); or return 1
                contains -- "$uuid" $running; or return 1
            end
            set -l xml (virsh -c qemu:///system dumpxml "$uuid" $argv[3..-1]); or return 1
            set -l ok (printf '%s\n' $xml | xmllint --nonet --xpath "boolean($expect)" -); or return 1
            test "$ok" = true; or begin
                echo "Unexpected $layout interface configuration for $uuid." >&2
                return 1
            end
        end

        function select_review_restore
            set -eg proxy_uuid
            set -eg review_name
            set -eg review_uuid
            set -eg review_disk
            set -eg review_vars
            read -l -P 'Tested P9 restore name: ' name; or return 1
            read -l -P 'Recorded libvirt UUID: ' uuid; or return 1
            read -l -P 'Recorded absolute disk path: ' disk; or return 1
            read -l -P 'Recorded absolute VARS path: ' vars; or return 1
            string match -qr '^cachyos-restore[.][[:alnum:]]+$' -- "$name"; or return 1
            review_identity "$name" "$uuid" "$disk" "$vars"; or return 1
            kvm_cold "$uuid"; or return 1
            set -g review_disk "$disk"
            set -g review_vars "$vars"
            set -g review_name "$name"
            set -g review_uuid "$uuid"
            printf 'Selected %s (%s)\n' "$review_name" "$review_uuid"
        end
        select_review_restore

    case fish-058
        # Connected 1 | Proxy console | Install the proxy and firewall packages
        findmnt --mountpoint /boot --types vfat --output TARGET,SOURCE,FSTYPE
        and sudo pacman -Syu --needed squid nftables
        and squid -v
        and nft --version

    case fish-059
        # Connected 1 | Host | Verify proxy identity and set it to manual start
        function select_review_proxy
            set -eg proxy_uuid
            read -l -P 'Recorded proxy libvirt UUID: ' uuid; or return 1
            read -l -P 'Recorded proxy disk path: ' disk; or return 1
            read -l -P 'Recorded proxy writable VARS path: ' vars; or return 1
            review_identity cachyos-review-proxy "$uuid" "$disk" "$vars"; or return 1
            review_identity "$review_name" "$review_uuid" "$review_disk" "$review_vars"; or return 1
            test "$uuid" != "$review_uuid"; or return 1
            set -l inodes
            for file in "$disk" "$vars" "$review_disk" "$review_vars"
                sudo test -f "$file"; or return 1
                set -l inode (sudo stat --dereference --format='%d:%i' -- "$file"); or return 1
                if contains -- "$inode" $inodes
                    echo "Two writable paths refer to the same file." >&2
                    return 1
                end
                set -a inodes "$inode"
            end
            kvm_cold "$review_uuid"; or return 1
            set -l eligible (virsh -c qemu:///system list --all --persistent --state-shutoff \
                --without-managed-save --without-checkpoint --uuid); or return 1
            contains -- "$uuid" $eligible; or begin
                echo 'Expected a persistent, shut-off proxy without a managed save or checkpoint.' >&2
                return 1
            end
            set -l used (ss -Huan 'sport = :27940 or sport = :27941'); or return 1
            test (count $used) -eq 0; or begin
                printf '%s\n' $used >&2
                return 1
            end
            virsh -c qemu:///system autostart --disable "$uuid"; or return 1
            kvm_cold "$uuid"; or return 1
            set -g proxy_uuid "$uuid"
            printf 'Selected proxy (%s)\n' "$proxy_uuid"
        end
        select_review_proxy

    case fish-061
        # Connected 2 | Host | Inspect the proxy's persistent interfaces
        virsh -c qemu:///system dumpxml "$proxy_uuid" --inactive --xpath '/domain/devices/interface'

    case fish-062
        # Connected 2 | Host | Check the proxy interface layout and boot it
        kvm_cold "$proxy_uuid"
        and review_interfaces "$proxy_uuid" proxy --inactive
        and virsh -c qemu:///system start "$proxy_uuid"
        and review_interfaces "$proxy_uuid" proxy
        and virt-viewer --connect qemu:///system --attach "$proxy_uuid"

    case fish-063
        # Connected 2 | Proxy console | Inspect addressing, routes and active network profiles
        ip -brief address
        ip -4 route show
        nmcli connection show --active

    case fish-065
        # Connected 3 | Proxy console | Read the IPv4 and IPv6 forwarding settings
        sysctl net.ipv4.ip_forward net.ipv6.conf.all.forwarding

    case fish-066
        # Connected 3 | Proxy console | Validate and apply the dedicated proxy's nftables policy
        # DANGER: replace the ruleset only in the dedicated proxy VM.
        sudo nft --check --file /etc/nftables.conf
        and sudo nft --file /etc/nftables.conf
        and sudo systemctl enable --now nftables.service
        and sudo nft list table inet review_proxy

    case fish-068
        # Connected 4 | Proxy console | Validate the Squid configuration and check its listener
        sudo squid -k parse
        and sudo systemctl enable squid.service
        and sudo systemctl restart squid.service
        and systemctl is-active nftables.service
        and systemctl is-active squid.service
        and sudo ss -lntp 'sport = :3128'

    case fish-069
        # Connected 4 | Proxy console | Check network and service persistence after cold boot
        nmcli connection show --active
        ip -brief address
        ip -4 route show
        sysctl net.ipv4.ip_forward net.ipv6.conf.all.forwarding
        systemctl is-active nftables.service
        and systemctl is-active squid.service
        and sudo nft list table inet review_proxy
        and sudo ss -lntp 'sport = :3128'

    case fish-070
        # Connected 5 | Host | Open the recorded offline restore for private NIC attachment
        review_identity "$review_name" "$review_uuid" "$review_disk" "$review_vars"
        and kvm_cold "$review_uuid"
        and review_interfaces "$review_uuid" offline --inactive
        and virsh -c qemu:///system edit "$review_uuid"

    case fish-072
        # Connected 5 | Host | Inspect the restore's persistent interface definition
        virsh -c qemu:///system dumpxml "$review_uuid" --inactive --xpath '/domain/devices/interface'

    case fish-073
        # Connected 5 | Host | Check both peers and start the review restore
        review_identity "$review_name" "$review_uuid" "$review_disk" "$review_vars"
        and kvm_cold "$review_uuid"
        and review_interfaces "$review_uuid" review --inactive
        and review_interfaces "$proxy_uuid" proxy --inactive
        and review_interfaces "$proxy_uuid" proxy
        and virsh -c qemu:///system start "$review_uuid"
        and review_interfaces "$review_uuid" review
        and virt-viewer --connect qemu:///system --attach "$review_uuid"

    case fish-074
        # Connected 5 | Host | Inspect both live and persistent peer interfaces
        function inspect_running_review_peers
            set -l running (virsh --quiet -c qemu:///system list --state-running --uuid); or return 1
            for uuid in "$review_uuid" "$proxy_uuid"
                contains -- "$uuid" $running; or return 1
                virsh -c qemu:///system dumpxml "$uuid" --xpath '/domain/devices/interface'; or return 1
                virsh -c qemu:///system dumpxml "$uuid" --inactive --xpath '/domain/devices/interface'; or return 1
            end
            sudo ss -Huanp 'sport = :27940 or sport = :27941'
        end
        inspect_running_review_peers

    case fish-075
        # Connected 6 | Restored guest | Test allowed origins, explicit denials and direct routes
        function verify_review_network
            set -l proxy http://192.168.248.1:3128
            set -l allowed https://api.anthropic.com/ https://platform.claude.com/
            set -l denied https://github.com/ https://example.org/ https://1.1.1.1/ \
                'https://[2606:4700:4700::1111]/' https://api.anthropic.com:8443/
            for site in $allowed $denied http://api.anthropic.com/
                set -l codes (curl --disable --silent --show-error --max-time 15 --noproxy '' \
                    --proxy "$proxy" --output /dev/null --write-out '%{http_connect} %{response_code}' "$site")
                set -l rc $status
                printf '%s CONNECT/HTTP=%s exit=%s\n' "$site" "$codes" "$rc"
                if contains -- "$site" $allowed
                    test "$rc" -eq 0; and string match -qr '^200 [2-5][0-9]{2}$' -- "$codes"; or return 1
                else if contains -- "$site" $denied
                    test "$rc" -ne 0; and test "$codes" = '403 000'; or return 1
                else
                    test "$rc" -eq 0; and test "$codes" = '000 403'; or return 1
                end
            end
            for family in 4 6
                set -l address 1.1.1.1
                set -l site https://1.1.1.1/
                if test "$family" = 6
                    set address 2606:4700:4700::1111
                    set site 'https://[2606:4700:4700::1111]/'
                end
                set -l route (env LC_ALL=C ip -$family route get "$address" 2>&1)
                set -l rc $status
                printf '%s: %s\n' "$address" "$route"
                test "$rc" -ne 0; and string match -qr 'Network is unreachable' -- $route; or return 1
                set -l http (curl --disable --silent --show-error --max-time 5 --noproxy '*' \
                    --output /dev/null --write-out '%{response_code}' "$site")
                set rc $status
                printf 'Direct %s HTTP=%s exit=%s\n' "$site" "$http" "$rc"
                test "$rc" -eq 7; and test "$http" = 000; or return 1
            end
        end
        ip -4 route show table all
        ip -6 route show table all
        verify_review_network

    case fish-076
        # Connected 6 | Restored guest | Launch the optional client after repeating network checks
        function review_with_claude
            verify_review_network; or return 1
            for project in ry-install ry-verify
                set -l checkout "$HOME/src/$project"
                test -d "$checkout"; and test ! -L "$checkout"; or return 1
            end
            test -x "$HOME/.local/bin/claude"; or return 1
            read --local --export --silent --prompt-str 'Dedicated Anthropic API key: ' ANTHROPIC_API_KEY; or return 1
            test -n "$ANTHROPIC_API_KEY"; or return 1
            set -l review_proxy http://192.168.248.1:3128
            env --chdir="$HOME/src/ry-install" https_proxy="$review_proxy" HTTPS_PROXY="$review_proxy" \
                http_proxy="$review_proxy" HTTP_PROXY="$review_proxy" no_proxy= NO_PROXY= \
                "$HOME/.local/bin/claude" --permission-mode plan --add-dir "$HOME/src/ry-verify"
        end
        review_with_claude

    case fish-077
        # Disconnect | Host | Open the cold restore for private NIC removal
        review_identity "$review_name" "$review_uuid" "$review_disk" "$review_vars"
        and kvm_cold "$review_uuid"
        and virsh -c qemu:///system edit "$review_uuid"
        and review_interfaces "$review_uuid" offline --inactive

    case fish-078
        # Disconnect | Host | Boot the restore and check the offline layout
        kvm_cold "$review_uuid"
        and review_interfaces "$review_uuid" offline --inactive
        and virsh -c qemu:///system start "$review_uuid"
        and review_interfaces "$review_uuid" offline
        and virt-viewer --connect qemu:///system --attach "$review_uuid"

    case fish-079
        # Disconnect | Host | Confirm the restore and proxy are both cold
        kvm_cold "$review_uuid"
        and kvm_cold "$proxy_uuid"

    case recovery-functions
        # Recovery | Host | Load baseline verification, backup and restore functions
        function kvm_cold --argument-names domain
            test -n "$domain"; or return 1
            set -l selector --name
            if string match -qr '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' -- "$domain"
                set selector --uuid
            end
            set -l matches (virsh -c qemu:///system list --all --state-shutoff --persistent --no-autostart --without-managed-save --without-checkpoint $selector); or return 1
            contains -- "$domain" $matches; or begin
                echo "Check power, persistence, autostart, managed-save and checkpoint state for $domain." >&2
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
            set -l cd "$d"'/disk[@device="cdrom" and @type="file" and readonly and not(source[@*[name()!="index"] or *])]'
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
            set -l lf \n
            set -l cr \r
            set -l paths "$os/loader/text() | $os/nvram/@template | $os/nvram/text()[normalize-space()] | $os/nvram/source/@file | $d/disk/source/@file"
            set -l checks \
                "not(($paths)[contains(., '$lf') or contains(., '$cr')])" \
                '/domain[@type="kvm"]/os/type[@arch="x86_64" and (.="hvm") and (@machine="q35" or starts-with(@machine,"pc-q35-"))]' \
                'not(/domain/*[not(self::name or self::uuid or self::genid or self::description or self::title
                    or self::memory or self::currentMemory or self::vcpu or self::resource or self::os or self::features
                    or self::cpu or self::clock or self::on_poweroff or self::on_reboot or self::on_crash or self::pm
                    or self::devices or self::seclabel)])' \
                'not(//*[namespace-uri()!=""] | //@*[namespace-uri()!=""] | //seclabel[* or @type="static"]
                    | /domain/resource/*[not(self::partition)])' \
                "not($os/*[not(self::type or self::firmware or self::loader or self::nvram or self::boot or self::bootmenu)])" \
                "count($os/loader[@type='pflash' and @readonly='yes' and (not(@format) or @format='raw') and not(@stateless='yes')
                    and starts-with(string(.),'/')])=1" \
                "count($nv)=1 and count($nv/text()[normalize-space()] | $nv/source/@file)=1 and starts-with(string(($nv/text()[normalize-space()]
                    | $nv/source/@file)[1]),'/') and not($nv/*[not(self::source)] | $nv/source/* | $nv/source/@*[name()!='file'])" \
                "count($d/disk)=1+count($cd) and count($cd)<=1 and count($disk)=1 and count($disk/source/@file)=1
                    and starts-with($disk/source/@file,'/')" \
                "not($d/disk/*[not(self::driver or self::source or self::target or self::readonly or self::backingStore
                    or self::alias or self::address or self::boot)] | $d/disk/source/* | $d/disk/source/@*[name()!='file'
                    and name()!='index'] | $d/disk/backingStore[* or @type] | $d/disk/driver/*)" \
                "not($d/*[not($known)]) and count($d/channel)=1 and count($d/$agent)=1" \
                "count($d/graphics)=1 and count($d/$local_display)=1 and count($d/video)=1
                    and count($d/video/model[@type='virtio'])=1 and count($d/controller[@type='scsi' and @model='virtio-scsi'])=1" \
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
            xmllint --nonet --xpath 'string((/domain/os/nvram/text()[normalize-space()] | /domain/os/nvram/source/@file)[1])' "$xml"
        end

        function kvm_firmware_sums --argument-names xml
            set -l loader (xmllint --nonet --xpath 'string(/domain/os/loader)' "$xml"); or return 1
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
            set -l code (xmllint --nonet --xpath 'string(/domain/os/loader)' "$xml"); or return 1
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
            # GNU sha256sum escapes a displayed filename containing a backslash or newline.
            set hash (string match -r '[0-9a-f]{64}$' -- "$hash"); or return 1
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
            test -f "$manifest"; and test -s "$manifest"; and test ! -L "$manifest"; or return 1
            set -l files domain.xml disk.qcow2 uefi-vars.fd
            if test -e "$dir/firmware.sha256"; or test -L "$dir/firmware.sha256"
                set -a files firmware.sha256
            end
            for file in $files SHA256SUMS
                test -f "$dir/$file"; and test -s "$dir/$file"; and test ! -L "$dir/$file"; or return 1
            end
            cmp --silent -- "$dir/SHA256SUMS" "$manifest"; or begin
                echo 'The backup manifest differs from the selected verification copy.' >&2
                return 1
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

        function save_kvm_baseline --argument-names backup_mount expected_uuid parent source_uuid
            if test -z "$parent"
                set parent "$backup_mount"
            end
            set -e -g kvm_baseline
            set -l vm cachyos-guest
            string match -qr '[\r\n]' -- "$backup_mount" "$parent"; and return 1
            test (count $argv) -eq 4; and string match -qr '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' -- "$source_uuid"; or return 1
            string match -qr '^/' -- "$backup_mount"; and string match -qr '^/' -- "$parent"; or return 1
            test -n "$expected_uuid"; or return 1
            set -l mounted_uuid (findmnt --noheadings --raw --mountpoint "$backup_mount" --output UUID); or return 1
            test "$mounted_uuid" = "$expected_uuid"; or begin
                echo 'Backup filesystem UUID differs from the selected volume.' >&2
                return 1
            end
            set -l mount_id (findmnt --noheadings --raw --mountpoint "$backup_mount" --output ID); or return 1
            kvm_cold "$source_uuid"; or return 1
            test -d "$parent"; and test -w "$parent"; and test -x "$parent"; or return 1
            set -l parent_id (findmnt --noheadings --raw --target "$parent" --output ID); or return 1
            test "$parent_id" = "$mount_id"; or return 1
            set -l dir (mktemp -d -- "$parent/$vm.XXXXXXXX"); or return 1
            set -l target_id (findmnt --noheadings --raw --target "$dir" --output ID); or return 1
            test "$target_id" = "$mount_id"; or return 1
            set -l uid (id -u); or return 1
            set -l owner_mode (stat -c '%u:%a' -- "$dir"); or return 1
            test -d "$dir"; and test ! -L "$dir"; and test "$owner_mode" = "$uid:700"; or begin
                echo "Backup needs an owned private directory with mode 0700: $dir" >&2
                return 1
            end
            echo "Backup directory: $dir"
            set -l xml "$dir/domain.xml"
            virsh -c qemu:///system dumpxml "$source_uuid" --inactive > "$xml"; or return 1
            kvm_profile "$xml"; or return 1
            set -l captured_name (xmllint --nonet --xpath 'string(/domain/name)' "$xml"); or return 1
            set -l captured_uuid (xmllint --nonet --xpath 'string(/domain/uuid)' "$xml"); or return 1
            test "$captured_name" = "$vm"; and test "$captured_uuid" = "$source_uuid"; or return 1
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
            kvm_cold "$source_uuid"; or return 1
            virsh -c qemu:///system dumpxml "$source_uuid" --inactive | cmp --silent -- - "$xml"
            for rc in $pipestatus
                test "$rc" -eq 0; or return 1
            end
            set -l end_mount (findmnt --noheadings --raw --mountpoint "$backup_mount" --output ID); or return 1
            set target_id (findmnt --noheadings --raw --target "$dir" --output ID); or return 1
            test "$end_mount" = "$mount_id"; and test "$target_id" = "$mount_id"; or return 1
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

        function prepare_kvm_restore --argument-names baseline pool vars_dir trusted_manifest
            for key in kvm_restore_name kvm_restore_uuid kvm_restore_disk kvm_restore_vars kvm_restore_xml
                set --erase --global $key
            end
            test (count $argv) -ge 3; and test (count $argv) -le 4; or return 1
            string match -qr '[\r\n]' -- "$baseline" "$pool" "$vars_dir"; and return 1
            string match -qr '^/' -- "$baseline"; or return 1
            test -d "$baseline"; and test ! -L "$baseline"; or return 1
            set -l input_manifest "$baseline/SHA256SUMS"
            if test -n "$trusted_manifest"
                set input_manifest "$trusted_manifest"
            end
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
            # Flush directory entries as well as the contents of both new files.
            sudo sync -f "$pool" "$vars_dir"; or return 1
            set -l new_uuid (cat /proc/sys/kernel/random/uuid); or return 1
            set -l new_genid (cat /proc/sys/kernel/random/uuid); or return 1
            set -l orig_genid (xmllint --nonet --xpath 'string(/domain/genid)' "$source_xml"); or return 1
            test "$new_genid" != "$orig_genid"; or return 1
            xmlstarlet ed \
                -u /domain/name -v "$name" -u /domain/uuid -v "$new_uuid" \
                -u /domain/genid -v "$new_genid" \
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
            virsh $conn dumpxml "$new_uuid" --inactive > "$actual"; or return 1
            kvm_profile "$actual"; and kvm_cold "$new_uuid"; or return 1
            set -l actual_name (xmllint --nonet --xpath 'string(/domain/name)' "$actual"); or return 1
            test "$actual_name" = "$name"; or return 1
            if test -n "$orig_genid"
                set -l actual_genid (xmllint --nonet --xpath 'string(/domain/genid)' "$actual"); or return 1
                test "$actual_genid" = "$new_genid"; or return 1
            end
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
            set -g kvm_restore_uuid "$new_uuid"
            set -g kvm_restore_disk "$actual_disk"
            set -g kvm_restore_vars "$actual_vars"
            set -g kvm_restore_xml "$actual"
            set -g kvm_restore_name "$name"
            echo "Prepared $kvm_restore_name"
        end

    case '*'
        echo 'Unknown step. Use --list for the index.' >&2
        return 2
end
