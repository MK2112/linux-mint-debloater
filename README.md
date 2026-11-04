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

You choose what should be done.

- **Back up** your system (Timeshift snapshot)
- **Debloat:** Removes unwanted pre-installed software (customizable)
- **Optimize:** Improves performance, boot time, and configures for portable use
- **Tune Memory & Reduce Swappiness:** Lowers `vm.swappiness` from a too high default (60) to 15
- **Secure:** Updates, disables telemetry, and configures firewall
- **Harden:** SSH and firewall hardening
- **Encrypt:** DNS traffic encryption for IPv4 and IPv6
- **Disable Online Accounts:** Disables GNOME Online Accounts and related integration
- **Disable Update Ads:** Silences Ubuntu's ESM/apt "news" banners and MOTD ads
- **Install:** Define a custom list of programs to be installed
- **Automate:** Set `auto=true` in `config.txt` for unattended, fully automatic runs

## Safety & UX

- **Dependency Checks:** The script halts if `zenity`, `timeshift`, `ufw`, `curl`, or `sudo` are missing, so you never run into missing tool errors. These are installed by default on Mint, but just to make sure.
- **Run As User, Not Root:** Run `./debloat.sh` as your normal user (do NOT use `sudo ./debloat.sh`). `sudo` is used internally only for privileged steps, so desktop dialogs (`zenity`), settings (`gsettings`), and home-directory paths keep working.
- **Double Confirmation:** SSH hardening and firewall reset prompt for confirmation in manual mode to prevent accidental lockouts. Reboot also confirms in manual mode.
- **Backups Before Destructive Changes:** GRUB, systemd, UFW, SSH, Bluetooth, and DNS configs are backed up (`*.bak*`) before modification.

## Configuration via `config.txt`

Options for automated runs can be controlled from a `config.txt` file.<br>
The lists for programs to be removed or installed are editable within the `debloat.sh` script itself.

> [!WARNING]
> Proceed with caution. This can cause issues. Do not run this blindly.<br>Ensure you fully understand the configuration.

Example:
```ini
auto=false
options/create_snapshot=false
options/update_system=false
options/debloat=false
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
options/reboot_system=false
options/remove_duplicates_path=false
options/services_to_disable=
```
**`auto`:** Set to `true` for automated runs (no prompts, executing as specified in `config.txt`)

## How to Use

1. **Edit `config.txt`** to select which actions to perform.
2. **Run the script:** `./debloat.sh` (without `sudo`)
3. **Follow the prompts** (unless in auto mode). Firewall reset, SSH hardening, and reboot ask for confirmation in manual mode; package purges apply once selected.

## Tips

- **First time?** Run with defaults and review each prompt.
- **Automate everything:** Set `auto=true` for hands-off setup (great for VM or repeatable builds).
- **SSH Hardening:** Double-confirmation prevents accidental lockout. Read the prompts carefully!

## Credits

This project started as a hard fork of [aaron-dev-git/Linux-Mint-Debloater](https://github.com/aaron-dev-git/Linux-Mint-Debloater).
