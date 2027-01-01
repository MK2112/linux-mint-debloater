# Linux Mint / Ubuntu Debloater

Optimize your Linux Mint or Ubuntu.

```bash
sudo apt install -y git

git clone https://github.com/MK2112/linux-mint-debloater.git
cd linux-mint-debloater

chmod +x debloat.sh
./debloat.sh
```

**Supported:**
- Linux Mint 21.3 or newer
- Ubuntu 24.04 or newer

## Functionality

- **Back up** your system (Timeshift snapshot)
- **Debloat:** Removes unwanted pre-installed software (package lists live in `config.txt`)
- **Remove Snaps:** Removes all snaps in dependency order, purges `snapd` and snap-transition packages, clears snap data
- **Optimize:** Improvements for performance, boot time, and configurations for portable use
- **Portable Use:** TLP, battery charge thresholds, zswap or zram, thermald, and a persistent `powertop --auto-tune` service
- **Tune Memory & Reduce Swappiness:** Lowers `vm.swappiness` from a too high default (60) to 15
- **Secure:** Updates, disables telemetry, and configures firewall
- **Harden:** SSH and firewall hardening
- **Encrypt:** DNS traffic encryption (DoT) for IPv4 and IPv6 with Quad9, Cloudflare, AdGuard, or NextDNS (builds a `revert-dns.sh` for you)
- **Reclaim Disk Space:** Caps `journald` and `coredumps`, clears crash reports, purges old auto-installed kernels, residual (`rc`) package configs, and package/thumbnail caches, cleans unused Flatpak runtimes/data/caches, and prunes disabled Snap revisions and cache if Snap is active
- **Clean Old Kernels:** Purges old installed kernel packages while keeping the running kernel and the newest `kernels/keep` kernels
- **Install:** Define a custom list of programs to be installed (`config.txt`)
- **Automate:** Set `auto=true` in `config.txt` for unattended, fully automatic runs

## Configuration via `config.txt`

Options and the program/tool/service lists are all controlled from `config.txt`.

> [!WARNING]
> Proceed with caution. Do not run this blindly.<br>Ensure you fully understand the configuration.

Example (see the shipped `config.txt` for the full lists):
```ini
auto=false
options/create_snapshot=false
options/update_system=false
options/debloat=false
options/remove_snap=false
options/portable_use=false
options/tune_memory=false
options/disable_flatpak=false
options/optimize_boot=false
options/disable_online_accounts=false
options/disable_telemetry=false
options/disable_update_ads=false
options/configure_firewall=false
options/harden_net=false
options/harden_ssh=false
options/encrypt_dns=false
options/install_programs=false
options/cleanup_kernels=false
options/reclaim_disk=false
options/reboot_system=false
options/remove_duplicates_path=false
options/services_to_disable=

debloat/packages_common=redshift libreoffice-core ...
debloat/packages_mint=mintwelcome pix xreader

install/tools=GParted=apt install -y gparted;Htop=apt install -y htop

dns/provider=quad9
dns/nextdns_id=

kernels/keep=2
```

- **`auto`:** Set to `true` for automated runs (no prompts, executing as specified in `config.txt`)
- **`dns/provider`:** `quad9`, `cloudflare`, `adguard`, or `nextdns`<br>For NextDNS, set `dns/nextdns_id` to your profile ID
- **`kernels/keep`:** Number of newest installed kernels to keep alongside the running kernel

## Credits

This project started as a hard fork of [aaron-dev-git/Linux-Mint-Debloater](https://github.com/aaron-dev-git/Linux-Mint-Debloater).
