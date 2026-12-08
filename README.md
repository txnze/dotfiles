# arch-install

Arch Linux with the CachyOS kernel and repos, btrfs, Limine and bootable snapshots. Bare system, no desktop.

## Use

Boot the Arch ISO (UEFI), then:

```
curl -fsSLO https://raw.githubusercontent.com/txnze/dotfiles/main/arch-install.sh
bash arch-install.sh
```

It asks keyboard, time zone, language, computer name, user, password and the disk. The disk you pick is erased: it shows what is on it and you type its name to confirm.

## What you get

- btrfs: `@` `@home` `@log` `@pkg`, zstd compression
- CachyOS kernel, optimized repos (znver4 on Zen 4/5), zram
- Limine boot menu with snapshot entries
- Snapshot before and after every pacman command
- NetworkManager, sudo user, root locked

Reboot, pick `linux-cachyos`, log in.
