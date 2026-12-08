#!/usr/bin/env bash
# Cinnamon desktop, no apps. Run as your user after arch-install.sh and the first reboot:
#   bash cinnamon.sh
set -euo pipefail

step() { printf '\n\e[1;34m==> %s\e[0m\n' "$*"; }
[ "$EUID" -ne 0 ] || { echo "Run as your user, not root (sudo is used where needed)."; exit 1; }

VM=no; systemd-detect-virt --vm -q && VM=yes
AMD=no; grep -qs 0x1002 /sys/class/drm/card*/device/vendor && AMD=yes

PKGS=(
    # desktop (xorg-* only for the X11 fallback session: cinx)
    cinnamon gnome-terminal xorg-server xorg-xinit
    # audio, bluetooth
    pipewire pipewire-pulse pipewire-alsa wireplumber bluez bluez-utils blueman
    # fonts, file dialogs, archives
    noto-fonts noto-fonts-emoji ttf-liberation xdg-desktop-portal-gtk file-roller nemo-fileroller
    # maintenance, firewall, AUR helper
    pacman-contrib ufw paru
)
# GPU drivers (real PC with an AMD GPU)
[ "$VM" = no ] && [ "$AMD" = yes ] && PKGS+=(mesa vulkan-radeon lib32-mesa lib32-vulkan-radeon)

step "Packages (VM: $VM, AMD GPU: $AMD)"
sudo pacman -Syu --needed "${PKGS[@]}"

step "Services"
sudo systemctl enable --now systemd-timesyncd paccache.timer
sudo systemctl enable bluetooth
[ "$VM" = yes ] && sudo ufw allow ssh
sudo ufw --force enable
sudo systemctl enable ufw

step "Aliases: cin (Wayland), cinx (X11)"
grep -q "^alias cin=" ~/.bashrc 2>/dev/null || echo "alias cin='XDG_SESSION_TYPE=wayland cinnamon-session-cinnamon --wayland'" >> ~/.bashrc
grep -q "^alias cinx=" ~/.bashrc 2>/dev/null || echo "alias cinx='startx /usr/bin/cinnamon-session'" >> ~/.bashrc

step "Done"
cat <<EOF

    Log out (exit) and log in again on tty1, then:
      cin    Cinnamon (Wayland)
      cinx   Cinnamon (X11, fallback)
EOF
[ "$VM" = no ] && [ "$AMD" = no ] && echo "    No AMD GPU found: install the drivers for your GPU (Arch wiki)."
echo
