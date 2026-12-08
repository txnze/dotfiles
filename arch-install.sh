#!/usr/bin/env bash
# Arch + CachyOS kernel/repos + Limine + bootable btrfs snapshots.
# Automated version of Arch-plus-CachyOS-guide.md steps 1-11. Run it from the Arch ISO as root.
# Every step prints what it does and which guide step it matches, so you can follow along.
#
#   curl -fsSLO https://raw.githubusercontent.com/txnze/dotfiles/main/arch-install.sh
#   bash arch-install.sh
set -euo pipefail

step() { printf '\n\e[1;34m==> %s\e[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
die()  { printf '\n\e[1;31mERROR: %s\e[0m\n' "$*" >&2; exit 1; }
trap 'printf "\n\e[1;31mFailed at line %s: %s\e[0m\nThe disk is still mounted at /mnt, you can look around. Run the script again to start over.\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

# Retry pacman commands: mirrors sometimes 404 or time out
retry() {
    local n
    for n in 1 2 3; do
        "$@" && return 0
        info "Attempt $n failed, refreshing package lists and retrying..."
        arch-chroot /mnt pacman -Syy --noconfirm >/dev/null 2>&1 || true
        sleep 3
    done
    return 1
}
chr() { arch-chroot /mnt "$@"; }

# ---------------------------------------------------------------- checks
[ "$EUID" -eq 0 ] || die "Run as root (you are root on the Arch ISO by default)."
[ -d /sys/firmware/efi ] || die "Not booted in UEFI mode. Turn on UEFI in the VM/BIOS settings (guide step 0)."
curl -fsI --max-time 10 https://archlinux.org >/dev/null || die "No internet. Ethernet works by itself; Wi-Fi: run iwctl first."
timedatectl set-ntp true

# ---------------------------------------------------------------- questions
step "Questions (Enter = value in brackets)"

ask() { local q="$1" def="$2" ans; read -rp "    $q [$def]: " ans; echo "${ans:-$def}"; }

KEYMAP=$(ask "Keyboard layout (fi, us, de, uk...)" "fi")
loadkeys "$KEYMAP" 2>/dev/null || die "Unknown keyboard layout: $KEYMAP (list: localectl list-keymaps)"

TZ_NAME=$(ask "Time zone" "Europe/Helsinki")
[ -f "/usr/share/zoneinfo/$TZ_NAME" ] || die "Unknown time zone: $TZ_NAME (list: ls /usr/share/zoneinfo)"

LANG_MAIN=$(ask "Language" "en_US.UTF-8")
LANG_FMT=$(ask "Date/units/paper from (e.g. fi_FI.UTF-8, or 'none')" "fi_FI.UTF-8")
for l in "$LANG_MAIN" "$LANG_FMT"; do
    [ "$l" = none ] || grep -q "^#\?${l} " /etc/locale.gen || die "Unknown locale: $l"
done

HOSTNAME_NEW=$(ask "Computer name" "arch")
USERNAME=$(ask "Username" "user")
[[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Username: lowercase letters, numbers, - and _ only."

while :; do
    read -rsp "    Password for $USERNAME: " PW1; echo
    read -rsp "    Same password again: " PW2; echo
    [ -n "$PW1" ] && [ "$PW1" = "$PW2" ] && break
    info "Empty or not the same, try again."
done


# ---------------------------------------------------------------- disk
step "Pick the disk to install on (guide step 2). EVERYTHING ON IT WILL BE ERASED."
mapfile -t DISKS < <(lsblk -dpno NAME,TYPE | awk '$2=="disk"{print $1}' | grep -v -E 'loop|sr|zram')
[ "${#DISKS[@]}" -gt 0 ] || die "No disks found."
echo
for i in "${!DISKS[@]}"; do
    printf '    %d) %s\n' "$((i+1))" "$(lsblk -dno NAME,SIZE,MODEL "${DISKS[$i]}" | sed 's/  */  /g')"
done
echo
while :; do
    read -rp "    Number: " n
    [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#DISKS[@]}" ] && break
    info "Pick a number from the list."
done
DISK=${DISKS[$((n-1))]}

echo
info "This disk and what is on it now:"
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$DISK" | sed 's/^/    /'
echo
info "Everything on $DISK ($(lsblk -dno SIZE,MODEL "$DISK" | xargs)) will be deleted."
read -rp "    Type the disk name ($(basename "$DISK")) to continue: " confirm
[ "$confirm" = "$(basename "$DISK")" ] || die "Not confirmed, nothing was changed."

# nvme0n1 -> nvme0n1p1, sda -> sda1
if [[ "$DISK" =~ [0-9]$ ]]; then P1=${DISK}p1; P2=${DISK}p2; else P1=${DISK}1; P2=${DISK}2; fi

# Hardware
if grep -q GenuineIntel /proc/cpuinfo; then UCODE=intel-ucode; else UCODE=amd-ucode; fi
VIRT=$(systemd-detect-virt --vm || true)

# ---------------------------------------------------------------- partitions
step "Step 2: wipe $DISK, create 2 GB boot partition (FAT) + the rest for btrfs"
umount -R /mnt 2>/dev/null || true
swapoff -a 2>/dev/null || true
sgdisk -Z "$DISK" >/dev/null
sgdisk -n1:0:+2G -t1:ef00 -c1:EFI -n2:0:0 -t2:8300 -c2:arch "$DISK" >/dev/null
partprobe "$DISK"; udevadm settle
lsblk "$DISK" | sed 's/^/    /'

step "Step 3: format, create btrfs subvolumes @ @home @log @pkg, mount"
mkfs.fat -F32 -n EFI "$P1" >/dev/null
mkfs.btrfs -f -L arch "$P2" >/dev/null
mount "$P2" /mnt
for sv in @ @home @log @pkg; do btrfs -q subvolume create "/mnt/$sv"; done
umount /mnt
OPTS=noatime,compress=zstd:1
mount -o "$OPTS,subvol=@" "$P2" /mnt
mkdir -p /mnt/{boot,home,var/log,var/cache/pacman/pkg}
mount -o "$OPTS,subvol=@home" "$P2" /mnt/home
mount -o "$OPTS,subvol=@log" "$P2" /mnt/var/log
mount -o "$OPTS,subvol=@pkg" "$P2" /mnt/var/cache/pacman/pkg
mount "$P1" /mnt/boot
findmnt -R /mnt | sed 's/^/    /'

# ---------------------------------------------------------------- base
step "Step 4: base system ($UCODE${VIRT:+, VM: $VIRT})"
info "No kernel yet: the CachyOS kernel comes in step 10. base-devel is needed so the CachyOS"
info "repo script can detect Zen 4/5 CPUs (it asks gcc)."
PKGS=(base base-devel linux-firmware "$UCODE" btrfs-progs networkmanager sudo nano git efibootmgr)
[ "$VIRT" = vmware ] && PKGS+=(open-vm-tools openssh)
pacstrap -K /mnt "${PKGS[@]}"
genfstab -U /mnt >> /mnt/etc/fstab

# ---------------------------------------------------------------- config
step "Step 5: time zone, locale, keyboard, computer name, user"
chr ln -sf "/usr/share/zoneinfo/$TZ_NAME" /etc/localtime
chr hwclock --systohc
sed -i "s/^#${LANG_MAIN} /${LANG_MAIN} /" /mnt/etc/locale.gen
[ "$LANG_FMT" = none ] || sed -i "s/^#${LANG_FMT} /${LANG_FMT} /" /mnt/etc/locale.gen
chr locale-gen >/dev/null
{
    echo "LANG=$LANG_MAIN"
    if [ "$LANG_FMT" != none ]; then
        echo "LC_TIME=$LANG_FMT"; echo "LC_MEASUREMENT=$LANG_FMT"; echo "LC_PAPER=$LANG_FMT"
    fi
} > /mnt/etc/locale.conf
echo "KEYMAP=$KEYMAP" > /mnt/etc/vconsole.conf
echo "$HOSTNAME_NEW" > /mnt/etc/hostname

chr useradd -m -G wheel "$USERNAME"
printf '%s:%s\n' "$USERNAME" "$PW1" | chr chpasswd
unset PW1 PW2
echo '%wheel ALL=(ALL:ALL) ALL' > /mnt/etc/sudoers.d/wheel
chmod 440 /mnt/etc/sudoers.d/wheel
chr passwd -l root >/dev/null
chr systemctl enable NetworkManager
if [ "$VIRT" = vmware ]; then chr systemctl enable vmtoolsd sshd; fi

# Fixed machine ID now: Limine's boot entries are filed under it
chr systemd-machine-id-setup >/dev/null

# ---------------------------------------------------------------- cachyos
step "Step 9: CachyOS repositories + multilib (32-bit, for Steam)"
sed -i '/^#\[multilib\]/,/^#Include/ s/^#//' /mnt/etc/pacman.conf
curl -fsSL https://mirror.cachyos.org/cachyos-repo.tar.xz -o /mnt/root/cachyos-repo.tar.xz
tar xf /mnt/root/cachyos-repo.tar.xz -C /mnt/root
# The repo script asks yes/no questions; answer yes. If only its final update fails (mirror), retry that.
if ! chr bash -c 'cd /root/cachyos-repo && yes | ./cachyos-repo.sh'; then
    grep -q '^\[cachyos' /mnt/etc/pacman.conf || die "Adding the CachyOS repos failed."
    retry chr pacman -Syyu --noconfirm
fi
info "Repos now:"; grep '^\[' /mnt/etc/pacman.conf | sed 's/^/    /'
rm -rf /mnt/root/cachyos-repo /mnt/root/cachyos-repo.tar.xz

step "Step 11 (part 1): Limine tools, snapper, settings for the boot entries"
retry chr pacman -S --noconfirm --needed limine limine-mkinitcpio-hook limine-snapper-sync snapper
[ -f /mnt/etc/default/limine ] || cp /mnt/etc/limine-entry-tool.conf /mnt/etc/default/limine
UUID=$(blkid -s UUID -o value "$P2")
{
    echo "KERNEL_CMDLINE[default]=\"root=UUID=$UUID rw rootflags=subvol=@\""
    echo 'ENABLE_LIMINE_FALLBACK=yes'
} >> /mnt/etc/default/limine
tail -2 /mnt/etc/default/limine | sed 's/^/    /'

info "Overlay hook so read-only snapshots can boot (guide 11.4)"
if [ -f /mnt/usr/lib/initcpio/install/sd-btrfs-overlayfs ]; then
    sed -i '/^HOOKS=/ s/filesystems/filesystems sd-btrfs-overlayfs/' /mnt/etc/mkinitcpio.conf
    grep '^HOOKS=' /mnt/etc/mkinitcpio.conf | sed 's/^/    /'
else
    info "WARNING: sd-btrfs-overlayfs hook not found. Snapshot boot will be read-only (see guide 11.4)."
fi

step "Step 10: CachyOS kernel + cachyos-settings (zram, tuning). Builds the initramfs and boot entries"
retry chr pacman -S --noconfirm --needed linux-cachyos cachyos-settings

step "Step 11 (part 2): install Limine to the boot partition and register it with the firmware"
chr limine-install
chr limine-update
info "Boot menu entries:"; grep '^ */' /mnt/boot/limine.conf | sed 's/^/    /' || true

step "Step 11 (part 3): snapper (max 10 snapshots, 5 important, no hourly ones)"
chr snapper --no-dbus -c root create-config /
sed -i -e 's/^NUMBER_LIMIT=.*/NUMBER_LIMIT="10"/' \
       -e 's/^NUMBER_LIMIT_IMPORTANT=.*/NUMBER_LIMIT_IMPORTANT="5"/' \
       -e 's/^TIMELINE_CREATE=.*/TIMELINE_CREATE="no"/' /mnt/etc/snapper/configs/root
chr systemctl enable snapper-cleanup.timer limine-snapper-sync.service
info "snap-pac last: from now on every pacman command takes a snapshot before and after"
retry chr pacman -S --noconfirm --needed snap-pac

# ---------------------------------------------------------------- done
step "Done"
umount -R /mnt
cat <<EOF

    Installed on $DISK. Next:
    1. Remove the ISO (VM: Settings -> CD/DVD -> untick Connected), then: reboot
    2. Limine menu -> linux-cachyos -> log in as $USERNAME
    3. Check: uname -r   (ends in cachyos)   zramctl   (shows /dev/zram0)
EOF
[ "$VIRT" = vmware ] && echo "    SSH is on (VM): ssh $USERNAME@<IP>   (IP: ip -4 -br a)"
echo
