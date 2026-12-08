# arch-install

Arch Linux with the CachyOS kernel and repos, btrfs, Limine and bootable snapshots. Plus an optional Cinnamon desktop script.

## Use

Boot the Arch ISO (UEFI), then:

```
curl -fsSLO https://raw.githubusercontent.com/txnze/dotfiles/main/arch-install.sh
bash arch-install.sh
```

It asks keyboard, time zone, language, computer name, user, password and the disk. The disk you pick is erased: it shows what is on it and you type its name to confirm.

## Desktop (Cinnamon)

After the first reboot, log in and run:

```
curl -fsSLO https://raw.githubusercontent.com/txnze/dotfiles/main/cinnamon.sh
bash cinnamon.sh
```

Installs Cinnamon, a terminal, audio, bluetooth, fonts, archive support, firewall and paru. Real PC with an AMD GPU: drivers. No apps: install your own. Adds aliases: `cin` starts Cinnamon (Wayland), `cinx` the X11 fallback.

## What you get

- btrfs: `@` `@home` `@log` `@pkg`, zstd compression
- CachyOS kernel, optimized repos (znver4 on Zen 4/5), zram
- Limine boot menu with snapshot entries
- Snapshot before and after every pacman command
- NetworkManager, sudo user, root locked

Reboot, pick `linux-cachyos`, log in.
