#!/bin/bash
# Version: 1.1.0

set -o pipefail

RED="\033[1;31m"
GREEN="\033[1;32m"
YELLOW="\033[1;33m"
BLUE="\033[1;34m"
CYAN="\033[1;36m"
RESET="\033[0m"

REPO_URL="https://raw.githubusercontent.com/MK2112/linux-mint-debloater/main/debloat.sh"
REPO_CONFIG_URL="https://raw.githubusercontent.com/MK2112/linux-mint-debloater/main/config.txt"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
CONFIG_FILE="${DEBLOAT_CONFIG_FILE:-$SCRIPT_DIR/config.txt}"
LOG_FILE="${DEBLOAT_LOG_FILE:-$SCRIPT_DIR/debloat.log}"

success() { echo -e "${GREEN}[+]${RESET} $1"; }
warn()    { echo -e "${YELLOW}[~]${RESET} $1"; }
error()   { echo -e "${RED}[!] $1${RESET}"; }
log() {
    local msg="$1"
    echo -e "${CYAN}[$(date '+%Y-%m-%d %H:%M:%S')]${RESET} $msg" | tee -a "$LOG_FILE"
}

get_version() {
    grep '^# Version:' "$1" | head -n1 | awk '{print $3}'
}

is_true() {
    local val
    val="$(printf '%s' "$1" | tr -d '\r' | xargs 2>/dev/null | tr '[:upper:]' '[:lower:]')"
    [ "$val" = "true" ]
}

read_config() {
    grep "^$1=" "$CONFIG_FILE" 2>/dev/null | tail -n1 | cut -d'=' -f2- | tr -d '\r' | xargs 2>/dev/null
}

DISTRO_ID=""
DISTRO_LIKE=""
DESKTOP_DE=""

detect_system() {
    if [ -f /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        DISTRO_ID="$(printf '%s' "${ID:-}" | tr '[:upper:]' '[:lower:]')"
        DISTRO_LIKE="$(printf '%s' "${ID_LIKE:-}" | tr '[:upper:]' '[:lower:]')"
    fi
    local raw_de="${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-}}"
    raw_de="${raw_de%%:*}"
    DESKTOP_DE="$(printf '%s' "$raw_de" | tr '[:upper:]' '[:lower:]')"
}

is_mint() {
    [ "$DISTRO_ID" = "linuxmint" ] || [[ "$DISTRO_LIKE" == *"linuxmint"* ]]
}

is_snap_active() {
    command -v snap >/dev/null 2>&1 && (systemctl is-active --quiet snapd.socket 2>/dev/null || systemctl is-active --quiet snapd.service 2>/dev/null)
}

if [ "$(id -u)" -eq 0 ]; then
    echo ""
    error "Do Not Run This Script With sudo."
    echo -e "Run As Normal User Instead: ${GREEN}./debloat.sh${RESET}\n"
    exit 1
fi

if ! command -v sudo >/dev/null 2>&1; then
    echo ""
    error "sudo Is Required But Not Installed"
    exit 1
fi

if ! command -v zenity >/dev/null 2>&1; then
    warn "zenity Not Installed - Needed For GUI Dialogs"
    printf "Install zenity Now? [y/N]: "
    read -r _zenity_reply
    if printf '%s' "$_zenity_reply" | grep -qiE '^y(es)?$'; then
        sudo apt-get update -qq && sudo apt-get install -y zenity
    fi
    unset _zenity_reply
    if ! command -v zenity >/dev/null 2>&1; then
        if is_true "$(read_config "auto")"; then
            warn "zenity Is Missing. Auto Mode Will Skip GUI Dialogs"
        else
            echo ""
            error "zenity Is Required For Manual Mode. Install It: sudo apt install zenity"
            exit 1
        fi
    fi
fi

detect_system
log "Detected System Distro=${DISTRO_ID:-unknown}, Desktop=${DESKTOP_DE:-unknown}"

LOCAL_VERSION=$(get_version "$0")
REMOTE_VERSION=""
if [ "${DEBLOAT_NO_SELF_UPDATE:-0}" != "1" ] && command -v curl >/dev/null 2>&1; then
    REMOTE_VERSION=$(curl -fsSL "$REPO_URL" 2>/dev/null | grep '^# Version:' | head -n1 | awk '{print $3}')
fi

if [ -n "$REMOTE_VERSION" ] && [ "$(printf '%s\n' "$LOCAL_VERSION" "$REMOTE_VERSION" | sort -V | head -n1)" != "$REMOTE_VERSION" ]; then
    log "Update To $REMOTE_VERSION Available (You Have $LOCAL_VERSION)"
    if ! command -v zenity >/dev/null 2>&1; then
        log "zenity Missing - Skipping Interactive Update Prompt"
    else
        zenity --question --title="Update Available" --text="A New Version ($REMOTE_VERSION) Is Available.\nUpdate Script And Config Now?\nYour Existing Config Will Be Backed Up First.\nAn Updated Config May Require Re-Configuration." --no-wrap
        if [ $? -eq 0 ]; then
            TMP_UPDATE="$(mktemp /tmp/debloat-mint.sh.update.XXXXXX)"
            if curl -fsSL "$REPO_URL" -o "$TMP_UPDATE"; then
                if grep -q '^#!/bin/bash' "$TMP_UPDATE" && grep -q "^# Version: $REMOTE_VERSION" "$TMP_UPDATE"; then
                    cp "$0" "$0.bak"
                    mv "$TMP_UPDATE" "$0"
                    chmod +x "$0"

                    CONFIG_UPDATE_MSG=""
                    TMP_CONFIG="$(mktemp /tmp/debloat-mint.config.update.XXXXXX)"
                    if curl -fsSL "$REPO_CONFIG_URL" -o "$TMP_CONFIG"; then
                        if [ -s "$TMP_CONFIG" ] && grep -q '^auto=' "$TMP_CONFIG"; then
                            if [ -f "$CONFIG_FILE" ]; then
                                if cmp -s "$TMP_CONFIG" "$CONFIG_FILE"; then
                                    log "Config Already Up To Date"
                                else
                                    CONFIG_BACKUP="${CONFIG_FILE}.bak.$(date +%F-%H%M%S)"
                                    if cp -p "$CONFIG_FILE" "$CONFIG_BACKUP"; then
                                        log "Config Backed Up To $CONFIG_BACKUP"
                                        if cat "$TMP_CONFIG" > "$CONFIG_FILE"; then
                                            log "Config Updated"
                                            CONFIG_UPDATE_MSG="Config Updated. Previous Config Backed Up To:\n$CONFIG_BACKUP"
                                        else
                                            warn "Could Not Write Updated Config"
                                            cp -p "$CONFIG_BACKUP" "$CONFIG_FILE" 2>/dev/null || true
                                            CONFIG_UPDATE_MSG="Config Update Failed. Previous Config Backed Up To:\n$CONFIG_BACKUP"
                                        fi
                                    else
                                        warn "Could Not Back Up Config - Skipping Config Update"
                                        CONFIG_UPDATE_MSG="Config Could Not Be Updated (Backup Failed)"
                                    fi
                                fi
                            else
                                mkdir -p "$(dirname "$CONFIG_FILE")" 2>/dev/null || true
                                if cat "$TMP_CONFIG" > "$CONFIG_FILE"; then
                                    log "Config Created At $CONFIG_FILE"
                                    CONFIG_UPDATE_MSG="Config Created At:\n$CONFIG_FILE"
                                else
                                    warn "Could Not Create Config At $CONFIG_FILE"
                                    CONFIG_UPDATE_MSG="Config Could Not Be Created"
                                fi
                            fi
                        else
                            log "Config Update Failed: Downloaded File Is Not A Valid Config"
                            CONFIG_UPDATE_MSG="Config Update Failed (Invalid Download)"
                        fi
                    else
                        log "Config Update Failed: Could Not Download New Config"
                        CONFIG_UPDATE_MSG="Config Update Failed (Could Not Download)"
                    fi
                    rm -f "$TMP_CONFIG"

                    UPDATE_TEXT="Script Updated To $REMOTE_VERSION. Please Re-Run The Script"
                    if [ -n "$CONFIG_UPDATE_MSG" ]; then
                        UPDATE_TEXT="$UPDATE_TEXT\n\n$CONFIG_UPDATE_MSG"
                    fi
                    log "Script Updated To Version $REMOTE_VERSION. Please Re-Run"
                    zenity --info --title="Updated" --text="$UPDATE_TEXT" --no-wrap
                    exit 0
                else
                    log "Update Failed: Downloaded File Is Not A Valid Script"
                    zenity --error --title="Update Failed" --text="Downloaded File Is Not A Valid Script" --no-wrap
                    rm -f "$TMP_UPDATE"
                fi
            else
                log "Update Failed: Could Not Download New Version"
                zenity --error --title="Update Failed" --text="Could Not Download New Version" --no-wrap
            fi
        else
            log "User Chose Not To Update"
        fi
    fi
fi



auto_mode=$(read_config "auto")

if is_true "$auto_mode"; then
	auto_mode="true"
	log "Running In Auto Mode"
	log "Using Settings From $CONFIG_FILE"
	echo
	create_snapshot=$(read_config "options/create_snapshot")
	update_system=$(read_config "options/update_system")
	debloat=$(read_config "options/debloat")
	remove_snap=$(read_config "options/remove_snap")
	portable_use=$(read_config "options/portable_use")
	tune_memory=$(read_config "options/tune_memory")
	disable_flatpak=$(read_config "options/disable_flatpak")
	optimize_boot=$(read_config "options/optimize_boot")
	disable_online_accounts=$(read_config "options/disable_online_accounts")
	disable_telemetry=$(read_config "options/disable_telemetry")
	disable_update_ads=$(read_config "options/disable_update_ads")
	configure_firewall=$(read_config "options/configure_firewall")
	harden_net=$(read_config "options/harden_net")
	harden_ssh=$(read_config "options/harden_ssh")
	encrypt_dns=$(read_config "options/encrypt_dns")
	install_programs=$(read_config "options/install_programs")
	cleanup_kernels=$(read_config "options/cleanup_kernels")
	reclaim_disk=$(read_config "options/reclaim_disk")
	reboot_system=$(read_config "options/reboot_system")
	remove_duplicates_path=$(read_config "options/remove_duplicates_path")
	services_to_disable=$(read_config "options/services_to_disable")

    for flg in create_snapshot debloat remove_snap portable_use tune_memory disable_flatpak optimize_boot disable_online_accounts disable_telemetry disable_update_ads configure_firewall harden_net harden_ssh encrypt_dns update_system install_programs cleanup_kernels reclaim_disk reboot_system remove_duplicates_path; do
        if is_true "${!flg}"; then
            printf -v "$flg" '%s' "true"
        else
            printf -v "$flg" '%s' "false"
        fi
    done
    unset flg
else
	log "Running In Manual Mode"
	log "Select Operations In The Dialog"
	echo

    services_default=$(read_config "options/services_to_disable")
    reclaim_details="Journals/dumps, autoremove/rc, caches, Flatpak"
    is_snap_active && reclaim_details="$reclaim_details, Snap"
    choices=$(zenity --list --checklist \
        --title="Linux Mint Debloater v$LOCAL_VERSION" \
        --column="Run" --column="Operation" --column="Details" \
        TRUE "Create Snapshot" "Timeshift backup (rollback point)" \
        TRUE "Update System" "apt update + full upgrade" \
        TRUE "Debloat System" "Purge listed apps + orphaned deps" \
        FALSE "Remove Snap Packages" "Ubuntu: purge snapd + all snaps" \
        FALSE "Portable Use Optimization" "TLP/powertop laptop power saving" \
        FALSE "Tune Memory & Reduce Swappiness" "Keep apps in RAM (swappiness 15)" \
        FALSE "Disable Flatpak" "Remove & wipe Flatpak (reversible)" \
        TRUE "Optimize Boot Time" "1s GRUB menu, no splash" \
        TRUE "Disable Online Accounts" "Remove GNOME account integration" \
        TRUE "Disable Telemetry" "Firefox/Chromium/system reporters off" \
        TRUE "Disable Update Ads" "Ubuntu ESM/apt/MOTD banners off" \
        TRUE "Configure Firewall" "UFW deny incoming, allow outgoing" \
        FALSE "Kernel-Level Network Hardening" "sysctl anti-spoof, SYN, redirects" \
        FALSE "Harden SSH" "Keys only, port 22 to 2222" \
        TRUE "Encrypt DNS" "DoT via systemd-resolved" \
        FALSE "Install Programs" "Install custom tool list from config.txt" \
        FALSE "Clean Old Kernels" "Purge old kernels (keep running + newest)" \
        FALSE "Reclaim Disk Space" "$reclaim_details" \
        FALSE "Clean PATH Duplicates" "Deduplicate the contents of PATH via .bashrc" \
        FALSE "Disable Services" "Disable services you named in config.txt" \
        FALSE "Reboot" "Restart after operations conclude" \
        --separator="|" \
        --height=600 --width=620)

    if [ $? -ne 0 ]; then
        warn "User Cancelled - Exiting..."
        exit 0
    fi

    create_snapshot="false"
    debloat="false"
    remove_snap="false"
    portable_use="false"
    tune_memory="false"
    disable_flatpak="false"
    optimize_boot="false"
    disable_online_accounts="false"
    disable_telemetry="false"
    disable_update_ads="false"
    configure_firewall="false"
    harden_net="false"
    harden_ssh="false"
    encrypt_dns="false"
    update_system="false"
    install_programs="false"
    cleanup_kernels="false"
    reclaim_disk="false"
    remove_duplicates_path="false"
    reboot_system="false"
    services_to_disable=""

    [[ "$choices" == *"Create Snapshot"* ]]                 && create_snapshot="true"
    [[ "$choices" == *"Update System"* ]]                   && update_system="true"
    [[ "$choices" == *"Debloat System"* ]]                  && debloat="true"
    [[ "$choices" == *"Remove Snap Packages"* ]]            && remove_snap="true"
    [[ "$choices" == *"Portable Use Optimization"* ]]       && portable_use="true"
    [[ "$choices" == *"Tune Memory & Reduce Swappiness"* ]] && tune_memory="true"
    [[ "$choices" == *"Disable Flatpak"* ]]                 && disable_flatpak="true"
    [[ "$choices" == *"Optimize Boot Time"* ]]              && optimize_boot="true"
    [[ "$choices" == *"Disable Online Accounts"* ]]         && disable_online_accounts="true"
    [[ "$choices" == *"Disable Telemetry"* ]]               && disable_telemetry="true"
    [[ "$choices" == *"Disable Update Ads"* ]]              && disable_update_ads="true"
    [[ "$choices" == *"Configure Firewall"* ]]              && configure_firewall="true"
    [[ "$choices" == *"Kernel-Level Network Hardening"* ]]  && harden_net="true"
    [[ "$choices" == *"Harden SSH"* ]]                      && harden_ssh="true"
    [[ "$choices" == *"Encrypt DNS"* ]]                     && encrypt_dns="true"
    [[ "$choices" == *"Install Programs"* ]]                && install_programs="true"
    [[ "$choices" == *"Clean Old Kernels"* ]]               && cleanup_kernels="true"
    [[ "$choices" == *"Reclaim Disk Space"* ]]              && reclaim_disk="true"
    [[ "$choices" == *"Clean PATH Duplicates"* ]]           && remove_duplicates_path="true"
    [[ "$choices" == *"Disable Services"* ]]                && services_to_disable="$(zenity --entry --title="Disable Services" --text="Comma-separated service names (e.g. bluetooth,cups):" --entry-text="$services_default" 2>/dev/null)"
    [[ "$choices" == *"Reboot"* ]]                          && reboot_system="true"

    unset services_default reclaim_details
fi

if [ "$create_snapshot" = "true" ]; then
	if ! command -v timeshift >/dev/null 2>&1; then
		warn "timeshift Not Installed - Skipping Snapshot (Install: sudo apt install timeshift)"
	else
		timestamp=$(date +"%Y-%m-%d %H:%M:%S")
		sudo timeshift --create --comments "LM Primer ::System Snapshot:: $timestamp" --tags O

		if [ $? -eq 0 ]; then
		  	success "Timeshift Snapshot Created Successfully"
		else
		  	error "Failed To Create Timeshift Snapshot"
			exit 1
		fi
	fi
else
	warn "Skipped Snapshot Creation"
fi

if [ "$update_system" = "true" ]; then
    # Update and Upgrade
    sudo apt update && sudo apt upgrade -y
else
    warn "Skipped System Update"
fi

if [ "$debloat" = "true" ]; then
    log "Starting Debloat Process"
    read -ra programs_common <<< "$(read_config "debloat/packages_common")"
    read -ra programs_mint <<< "$(read_config "debloat/packages_mint")"

    programs=("${programs_common[@]}")
    if is_mint; then
        programs+=("${programs_mint[@]}")
    else
        log "Non-Mint System (${DISTRO_ID:-unknown}) - Skipping Mint-Only Packages: ${programs_mint[*]}"
    fi
    if [ ${#programs[@]} -eq 0 ]; then
        warn "No Packages Listed In config.txt (debloat/packages_common) - Skipping Package Purge"
    fi

    for program in "${programs[@]}"; do
        if ! apt-cache show "$program" >/dev/null 2>&1; then
            log "Package $program Not Found In Apt Cache - Skipping"
            continue
        fi
        log "Purging Package: $program"
        sudo apt purge "$program" -y 2>&1 | tee -a "$LOG_FILE"
        if [ "${PIPESTATUS[0]}" -eq 0 ]; then
            log "Successfully Purged $program"
        else
            log "Failed To Purge $program"
        fi
    done

	orphans=$(LC_ALL=C sudo apt-get -s autoremove 2>/dev/null | awk '/^Remv / {print $2}' | paste -sd' ' -)
    if [ -n "$orphans" ]; then
        log "Orphaned Packages Found: $orphans"
        rm_orphans="false"
        if [ "$auto_mode" = "true" ]; then
            rm_orphans="true"
            log "Auto Mode: Removing Orphaned Packages Without Prompt"
        else
            zenity --question --title="Orphaned Packages" --text="Orphaned Packages Detected:\n$orphans\n\nRemove Them Now?" --width=480
            if [ $? -eq 0 ]; then
                rm_orphans="true"
            fi
        fi
        if [ "$rm_orphans" = "true" ]; then
            log "Removing Orphaned Packages: $orphans"
            sudo apt autoremove --purge -y 2>&1 | tee -a "$LOG_FILE"
            sudo apt clean 2>&1 | tee -a "$LOG_FILE"
            success "Orphaned Packages Removed"
        else
            warn "User Chose Not To Remove Orphaned Packages"
        fi
        unset rm_orphans
    else
        log "No Orphaned Packages Found After Debloat"
        sudo apt clean 2>&1 | tee -a "$LOG_FILE"
    fi
    success "System Debloated Successfully"
else
    warn "Skipped System Debloat"
fi

# Remove Snap Packages And snapd (Ubuntu-only)
if [ "$remove_snap" = "true" ]; then
    snap_skip="false"
    if ! command -v snap >/dev/null 2>&1 && ! dpkg -s snapd >/dev/null 2>&1; then
        if is_mint; then
            warn "Mint Blocks snapd Via /etc/apt/preferences.d/nosnap.pref - Nothing To Remove"
        else
            log "snapd Not Installed - Skipping Snap Removal"
        fi
        snap_skip="true"
    elif is_mint; then
        log "Mint: snapd Was Installed Manually - Removing It And Pinning It Out"
    fi

    if [ "$snap_skip" = "false" ]; then
        log "Starting Snap Removal (All Snaps, Then snapd)"
        warn "This May Also Remove Meta-Packages (e.g. ubuntu-desktop) That Depend On snapd"

        for snap_unit in snapd.refresh.timer snapd.snap-repair.timer; do
            if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^$snap_unit"; then
                sudo systemctl disable --now "$snap_unit" 2>/dev/null || warn "Failed To Disable $snap_unit"
                log "Disabled $snap_unit"
            fi
        done
        unset snap_unit
        if sudo snap set system refresh.retain=2 2>/dev/null; then
            log "snapd refresh.retain Set To 2"
        else
            warn "Could Not Set snapd refresh.retain"
        fi

        mapfile -t installed_snaps < <(snap list 2>/dev/null | awk 'NR>1 {print $1}')
        for snap_name in "${installed_snaps[@]}"; do
            case "$snap_name" in
                core|core[0-9]*|bare|snapd) continue ;;
            esac
            log "Removing Snap: $snap_name"
            sudo snap remove --purge "$snap_name" 2>&1 | tee -a "$LOG_FILE" || warn "Failed To Remove Snap $snap_name"
        done
        for snap_name in "${installed_snaps[@]}"; do
            case "$snap_name" in
                core|core[0-9]*|bare)
                    log "Removing Base Snap: $snap_name"
                    sudo snap remove --purge "$snap_name" 2>&1 | tee -a "$LOG_FILE" || warn "Failed To Remove Base Snap $snap_name"
                    ;;
            esac
        done
        unset installed_snaps snap_name
        for shim in firefox thunderbird; do
            shim_version=$(dpkg-query -W -f='${Version}' "$shim" 2>/dev/null || true)
            if [ -n "$shim_version" ]; then
                case "$shim_version" in
                    *snap*)
                        log "Purging Snap Transition Package: $shim ($shim_version)"
                        sudo apt purge -y "$shim" 2>&1 | tee -a "$LOG_FILE" || warn "Failed To Purge $shim"
                        ;;
                    *)
                        log "Keeping $shim ($shim_version) - Not A Snap Transition Package"
                        ;;
                esac
            fi
        done
        unset shim shim_version
        for snap_deb in snapd snapd-desktop-integration gnome-software-plugin-snap snap-store; do
            if dpkg -s "$snap_deb" >/dev/null 2>&1; then
                log "Purging Package: $snap_deb"
                sudo apt purge -y "$snap_deb" 2>&1 | tee -a "$LOG_FILE" || warn "Failed To Purge $snap_deb"
            fi
        done
        unset snap_deb

        sudo apt-mark hold snapd 2>&1 | tee -a "$LOG_FILE" || warn "Failed To Hold snapd"
        sudo tee /etc/apt/preferences.d/99-no-snapd.pref > /dev/null <<'EOF'
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF
        log "Pinned snapd Out Of Apt (/etc/apt/preferences.d/99-no-snapd.pref)"

        sudo rm -rf /var/cache/snapd 2>/dev/null || true
        rm -rf "$HOME/snap" 2>/dev/null || true
        sudo rm -rf /root/snap 2>/dev/null || true
        if [ ! -e /usr/bin/snap ]; then
            sudo rm -rf /var/lib/snapd /var/snap /snap 2>/dev/null || true
        else
            warn "snapd Still Present - Leaving /var/lib/snapd And /var/snap In Place"
        fi
        sudo systemctl daemon-reload
        success "Snap Packages And snapd Removed"
        log "To Re-Enable Snap: sudo apt-mark unhold snapd && sudo rm /etc/apt/preferences.d/99-no-snapd.pref && sudo apt install snapd"
    else
        warn "Skipped Snap Removal"
    fi
    unset snap_skip
else
    warn "Skipped Snap Removal"
fi

# Portable Optimization
if [ "$portable_use" = "true" ]; then
	if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^power-profiles-daemon\.service"; then
		sudo systemctl disable --now power-profiles-daemon.service 2>/dev/null || true
		sudo systemctl mask power-profiles-daemon.service 2>/dev/null || warn "Failed To Mask power-profiles-daemon.service"
		log "Masked power-profiles-daemon (Conflicts With TLP)"
	fi
  	sudo apt update && sudo apt upgrade -y
	if ! sudo apt install -y tlp powertop thermald; then
		warn "Some Power Packages Failed To Install - Continuing"
		if ! dpkg -s tlp >/dev/null 2>&1; then
			sudo systemctl unmask power-profiles-daemon.service 2>/dev/null || true
			sudo systemctl start power-profiles-daemon.service 2>/dev/null || true
		fi
	fi
	if apt-cache show tlp-pd >/dev/null 2>&1; then
		sudo apt install -y tlp-pd || warn "tlp-pd Not Installed - PPD Stays Masked"
	fi
	
    if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^thermald\.service"; then
 		sudo systemctl enable thermald 2>/dev/null || true
 		sudo systemctl start thermald 2>/dev/null || warn "thermald Not Started (Likely Non-Intel CPU)"
	fi
	
    if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^tlp\.service"; then
 		sudo systemctl enable tlp 2>/dev/null || true
 		sudo systemctl start tlp 2>/dev/null || true
	fi
	
    if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^tlp-pd\.service"; then
        sudo systemctl enable --now tlp-pd 2>/dev/null || warn "tlp-pd Failed To Start"
    fi

    running_battery="false"
	
    for pwrsply in /sys/class/power_supply/*/online; do
		if [ -f "$pwrsply" ] && [ "$(cat "$pwrsply" 2>/dev/null)" = "0" ]; then
			running_battery="true"
			break
		fi
	done
	
    if [ "$running_battery" = "true" ]; then
		sudo powertop --auto-tune || warn "powertop --auto-tune Failed"
	fi
	unset running_battery pwrsply
	POWERTOP_BIN="$(command -v powertop 2>/dev/null)"
	if [ -n "$POWERTOP_BIN" ]; then
		POWERTOP_UNIT="/etc/systemd/system/powertop-autotune.service"
		sudo cp -n "$POWERTOP_UNIT" "$POWERTOP_UNIT.bak" 2>/dev/null || true
		sudo tee "$POWERTOP_UNIT" > /dev/null <<EOF
[Unit]
Description=PowerTOP Auto Tune
After=multi-user.target

[Service]
Type=oneshot
ExecStart=$POWERTOP_BIN --auto-tune
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
		sudo systemctl daemon-reload
		sudo systemctl enable powertop-autotune.service 2>/dev/null || warn "Failed To Enable powertop-autotune.service"
		sudo systemctl start powertop-autotune.service 2>/dev/null || warn "powertop-autotune.service Failed To Start"
		log "powertop --auto-tune Persisted Via powertop-autotune.service"
		unset POWERTOP_UNIT
	fi
	unset POWERTOP_BIN

	# TLP Configuration (plz adapt to your needs)
	if [ -f /etc/tlp.conf ]; then
		sudo cp -n /etc/tlp.conf /etc/tlp.conf.bak 2>/dev/null || true
     	sudo sed -i \
     	-e 's/#TLP_ENABLE=0/TLP_ENABLE=1/' \
     	-e 's/#TLP_DEFAULT_MODE=AC/TLP_DEFAULT_MODE=AC/' \
     	-e 's/#TLP_PERSISTENT_DEFAULT=0/TLP_PERSISTENT_DEFAULT=0/' \
     	-e 's/#CPU_SCALING_GOVERNOR_ON_AC=performance/CPU_SCALING_GOVERNOR_ON_AC=performance/' \
     	-e 's/#CPU_SCALING_GOVERNOR_ON_BAT=powersave/CPU_SCALING_GOVERNOR_ON_BAT=powersave/' \
     	-e 's/#CPU_ENERGY_PERF_POLICY_ON_AC=performance/CPU_ENERGY_PERF_POLICY_ON_AC=balance_performance/' \
     	-e 's/#CPU_ENERGY_PERF_POLICY_ON_BAT=powersave/CPU_ENERGY_PERF_POLICY_ON_BAT=balance_power/' \
     	-e 's/#CPU_MIN_PERF_ON_AC=0/CPU_MIN_PERF_ON_AC=0/' \
     	-e 's/#CPU_MAX_PERF_ON_AC=100/CPU_MAX_PERF_ON_AC=100/' \
     	-e 's/#CPU_MIN_PERF_ON_BAT=0/CPU_MIN_PERF_ON_BAT=0/' \
     	-e 's/#CPU_MAX_PERF_ON_BAT=30/CPU_MAX_PERF_ON_BAT=75/' \
     	-e 's/#DISK_DEVICES="sda"/DISK_DEVICES="sda"/' \
     	-e 's/#DISK_APM_LEVEL_ON_AC="254 254"/DISK_APM_LEVEL_ON_AC="254 254"/' \
     	-e 's/#DISK_APM_LEVEL_ON_BAT="128 128"/DISK_APM_LEVEL_ON_BAT="128 128"/' \
     	-e 's/#WIFI_PWR_ON_AC=off/WIFI_PWR_ON_AC=off/' \
     	-e 's/#WIFI_PWR_ON_BAT=on/WIFI_PWR_ON_BAT=on/' \
     	-e 's/#WOL_DISABLE=Y/WOL_DISABLE=Y/' \
     	-e 's/#SOUND_POWER_SAVE_ON_AC=0/SOUND_POWER_SAVE_ON_AC=0/' \
     	-e 's/#SOUND_POWER_SAVE_ON_BAT=1/SOUND_POWER_SAVE_ON_BAT=1/' \
     	-e 's/#RUNTIME_PM_ON_AC=on/RUNTIME_PM_ON_AC=on/' \
     	-e 's/#RUNTIME_PM_ON_BAT=auto/RUNTIME_PM_ON_BAT=auto/' \
     	/etc/tlp.conf
	else
		warn "TLP Config /etc/tlp.conf Not Found (Newer TLP Uses /etc/tlp.d/) - Skipping TLP Tuning"
	fi

	# Battery charge thresholds
	if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
		sudo mkdir -p /etc/tlp.d
		TLP_BAT_CONF="/etc/tlp.d/99-debloat-battery.conf"
		sudo cp -n "$TLP_BAT_CONF" "$TLP_BAT_CONF.bak" 2>/dev/null || true
		sudo tee "$TLP_BAT_CONF" > /dev/null <<'EOF'
# Keep the battery in a healthy range; ignored on hardware without thresholds.
START_CHARGE_THRESH_BAT0=85
STOP_CHARGE_THRESH_BAT0=90
EOF
		log "Battery Charge Thresholds Set To 85%/90% ($TLP_BAT_CONF)"
		unset TLP_BAT_CONF
	fi

	# Memory compression
	if [ -r /sys/module/zswap/parameters/enabled ] && [ "$(cat /sys/module/zswap/parameters/enabled 2>/dev/null)" = "Y" ]; then
		log "zswap Already Enabled - Skipping Memory Compression Setup"
	elif [ -n "$(swapon --show --noheadings 2>/dev/null | awk '$1 !~ /^\/dev\/zram/ {print $1; exit}')" ]; then
		GRUB_ZSWAP="/etc/default/grub"
		if [ -f "$GRUB_ZSWAP" ] && ! grep -q "zswap.enabled=1" "$GRUB_ZSWAP"; then
			sudo cp -n "$GRUB_ZSWAP" "$GRUB_ZSWAP.bak.zswap" 2>/dev/null || true
			if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' "$GRUB_ZSWAP"; then
				sudo sed -i -E 's/^(GRUB_CMDLINE_LINUX_DEFAULT="[^"]*)"/\1 zswap.enabled=1 zswap.compressor=lz4 zswap.max_pool_percent=40"/' "$GRUB_ZSWAP"
			else
				echo 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash zswap.enabled=1 zswap.compressor=lz4 zswap.max_pool_percent=40"' | sudo tee -a "$GRUB_ZSWAP" > /dev/null
			fi
			if ! grep -q "zswap.enabled=1" "$GRUB_ZSWAP"; then
				warn "Could Not Add zswap To $GRUB_ZSWAP - Add zswap.enabled=1 Manually"
			elif sudo update-grub 2>&1 | tee -a "$LOG_FILE"; then
				success "zswap Enabled In GRUB (Reboot Required)"
			else
				warn "zswap GRUB Entry Written But update-grub Failed"
			fi
		else
			log "zswap GRUB Entry Already Present Or $GRUB_ZSWAP Missing"
		fi
		unset GRUB_ZSWAP
	elif apt-cache show zram-tools >/dev/null 2>&1; then
		sudo apt install -y zram-tools || warn "zram-tools Install Failed"
		ZRAM_CONF="/etc/default/zramswap"
		if [ -f "$ZRAM_CONF" ]; then
			sudo cp -n "$ZRAM_CONF" "$ZRAM_CONF.bak" 2>/dev/null || true
			sudo sed -i -E 's/^#?ALGO=.*/ALGO=lz4/; s/^#?PERCENT=.*/PERCENT=50/; s/^#?PRIORITY=.*/PRIORITY=100/' "$ZRAM_CONF"
			for zram_setting in ALGO=lz4 PERCENT=50 PRIORITY=100; do
				zram_key="${zram_setting%%=*}"
				grep -q "^${zram_key}=" "$ZRAM_CONF" || echo "$zram_setting" | sudo tee -a "$ZRAM_CONF" > /dev/null
			done
			unset zram_setting zram_key
		fi
		sudo systemctl enable --now zramswap 2>/dev/null || warn "zramswap Not Started"
		success "zram Compressed Swap Configured"
		unset ZRAM_CONF
	else
		warn "zswap/zram: No Suitable Setup Found - Skipping Memory Compression"
	fi

	BT_CONF_FILE="/etc/bluetooth/main.conf"
	if [ ! -f "$BT_CONF_FILE" ]; then
		warn "Bluetooth Config $BT_CONF_FILE Does Not Exist - Skipping Bluetooth Tuning"
	else
		sudo cp -n "$BT_CONF_FILE" "$BT_CONF_FILE.bak" 2>/dev/null || true
		sudo sed -i -E 's/^#?AutoEnable=.*/AutoEnable=false/' "$BT_CONF_FILE"
		if ! grep -q "^AutoEnable=" "$BT_CONF_FILE"; then
			echo "AutoEnable=false" | sudo tee -a "$BT_CONF_FILE" > /dev/null
		fi
		if grep -q "^AutoEnable=false" "$BT_CONF_FILE"; then
    		success "Successfully Updated $BT_CONF_FILE - AutoEnable Is Now Turned Off"
		else
    		error "Updating $BT_CONF_FILE Failed - Check Manually"
		fi
	fi

	sudo systemctl restart tlp 2>/dev/null || true
	sudo apt autoremove -y && sudo apt clean
	success "Successfully Optimized For Portability"
else
	warn "Skipped Optimization For Portability"
fi

# Tune Memory & Reduce Swappiness (Kernel default vm.swappiness=60, this reduces to 15)
if [ "$tune_memory" = "true" ]; then
    MEM_CONF="/etc/sysctl.d/99-memory-tuning.conf"
    OLD_SWAPPINESS=$(cat /proc/sys/vm/swappiness 2>/dev/null)
    sudo cp -n "$MEM_CONF" "$MEM_CONF.bak.$(date +%F-%H%M%S)" 2>/dev/null || true
    cat <<EOF | sudo tee "$MEM_CONF" > /dev/null
vm.swappiness=15
EOF
    sudo sysctl -p "$MEM_CONF" 2>&1 | tee -a "$LOG_FILE"
    if [ "$(cat /proc/sys/vm/swappiness 2>/dev/null)" = "15" ]; then
        success "Swappiness Set To 15 (Was: $OLD_SWAPPINESS, Applied Live And Persistent In $MEM_CONF)"
    else
        error "Failed To Apply vm.swappiness=15 - Review $MEM_CONF Manually"
    fi
    unset OLD_SWAPPINESS
    success "Swappiness Tuning Done"
else
    warn "Skipped Memory & Swap Tuning"
fi

# Disable Flatpak
if [ "$disable_flatpak" = "true" ]; then
	# Re-Enable Later via 'sudo apt-mark unhold flatpak && sudo apt install -y flatpak'
	sudo apt purge -y flatpak
	sudo apt-mark hold flatpak
	sudo rm -rf /var/lib/flatpak 2>/dev/null || true
	rm -rf "$HOME/.local/share/flatpak" "$HOME/.var/app" 2>/dev/null || true
	sudo find /var/tmp -maxdepth 1 -type d -name 'flatpak-cache-*' -exec rm -rf {} + 2>/dev/null || true
 	success "Disabled Flatpak"
else
	warn "Skipped Disabling Flatpak"
fi

# Boot Optimization
if [ "$optimize_boot" = "true" ]; then
	sudo cp -n /etc/default/grub /etc/default/grub.bak 2>/dev/null || true
	sudo cp -n /etc/systemd/logind.conf /etc/systemd/logind.conf.bak 2>/dev/null || true
	sudo cp -n /etc/systemd/system.conf /etc/systemd/system.conf.bak 2>/dev/null || true
    if grep -q "^GRUB_TIMEOUT=" /etc/default/grub; then
		sudo sed -i -E 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=1/' /etc/default/grub
	else
		echo "GRUB_TIMEOUT=1" | sudo tee -a /etc/default/grub > /dev/null
	fi
	if grep -q "^#\?GRUB_DISABLE_SUBMENU=" /etc/default/grub; then
		sudo sed -i -E 's/^#?GRUB_DISABLE_SUBMENU=.*/GRUB_DISABLE_SUBMENU=y/' /etc/default/grub
	else
		echo "GRUB_DISABLE_SUBMENU=y" | sudo tee -a /etc/default/grub > /dev/null
	fi
	if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub; then
		sudo sed -i -E 's/splash/nosplash/g' /etc/default/grub
		if ! grep -q 'nosplash' /etc/default/grub; then
			sudo sed -i -E 's/^(GRUB_CMDLINE_LINUX_DEFAULT="[^"]*)"/\1 nosplash"/' /etc/default/grub
		fi
	fi
    if ! sudo update-grub; then
		error "update-grub Failed - Check /etc/default/grub Manually"
	fi
	if grep -q "^#\?NAutoVTs=" /etc/systemd/logind.conf; then
		sudo sed -i -E 's/^#?NAutoVTs=.*/NAutoVTs=2/' /etc/systemd/logind.conf
	else
		echo "NAutoVTs=2" | sudo tee -a /etc/systemd/logind.conf > /dev/null
	fi
	if grep -q "^#\?DefaultTimeoutStartSec=" /etc/systemd/system.conf; then
		sudo sed -i -E 's/^#?DefaultTimeoutStartSec=.*/DefaultTimeoutStartSec=40s/' /etc/systemd/system.conf
	else
		echo "DefaultTimeoutStartSec=40s" | sudo tee -a /etc/systemd/system.conf > /dev/null
	fi
    if grep -q "^#\?DefaultTimeoutStopSec=" /etc/systemd/system.conf; then
		sudo sed -i -E 's/^#?DefaultTimeoutStopSec=.*/DefaultTimeoutStopSec=40s/' /etc/systemd/system.conf
	else
		echo "DefaultTimeoutStopSec=40s" | sudo tee -a /etc/systemd/system.conf > /dev/null
	fi
	
    sudo systemctl daemon-reload
 	success "Boot Optimization Successful (Backups: *.bak)"
else
	warn "Skipped Boot Optimization"
fi

# Disable Online Accounts Integration
if [ "$disable_online_accounts" = "true" ]; then
    log "Disabling GNOME Online Accounts And Related Integration"
    if is_mint && [[ "$DESKTOP_DE" == *"cinnamon"* ]]; then
        sudo apt purge -y gnome-online-accounts gnome-control-center-data
    else
        sudo apt purge -y gnome-online-accounts
    fi
    autostart_dir="/etc/xdg/autostart"
    if [ -f "$autostart_dir/gnome-online-accounts-panel.desktop" ]; then
        sudo rm "$autostart_dir/gnome-online-accounts-panel.desktop"
    fi
    pkill -f goa-daemon 2>/dev/null || true
    success "Online Accounts Integration Disabled"
else
    warn "Skipped Disabling Online Accounts Integration"
fi

# Disable Reporting and Telemetry
if [ "$disable_telemetry" = "true" ]; then
	set_tel_pref() {
		local tel_file="$1" tel_pref="$2" tel_line="$3"
		[ -f "$tel_file" ] || return 0
		if grep -Fq "$tel_pref" "$tel_file"; then
			sed -i -E "s|.*${tel_pref}.*|${tel_line}|" "$tel_file"
		else
			printf '%s\n' "$tel_line" >> "$tel_file"
		fi
	}

	ff_home="/home/${SUDO_USER:-$USER}"
	ff_found="false"
	while IFS= read -r ff_profile; do
		[ -z "$ff_profile" ] && continue
		ff_found="true"
		ff_user_js="$ff_profile/user.js"
		touch "$ff_user_js"
		set_tel_pref "$ff_user_js" 'toolkit.telemetry.enabled' 'user_pref("toolkit.telemetry.enabled", false);'
		set_tel_pref "$ff_user_js" 'toolkit.telemetry.unified' 'user_pref("toolkit.telemetry.unified", false);'
		set_tel_pref "$ff_user_js" 'browser.region.update.enabled' 'user_pref("browser.region.update.enabled", false);'
		set_tel_pref "$ff_user_js" 'extensions.getAddons.cache.enabled' 'user_pref("extensions.getAddons.cache.enabled", false);'
		set_tel_pref "$ff_user_js" 'datareporting.healthreport.uploadEnabled' 'user_pref("datareporting.healthreport.uploadEnabled", false);'
		set_tel_pref "$ff_user_js" 'datareporting.policy.dataSubmissionEnabled' 'user_pref("datareporting.policy.dataSubmissionEnabled", false);'
		set_tel_pref "$ff_user_js" 'browser.newtabpage.activity-stream.telemetry' 'user_pref("browser.newtabpage.activity-stream.telemetry", false);'
		set_tel_pref "$ff_user_js" 'browser.newtabpage.activity-stream.feeds.telemetry' 'user_pref("browser.newtabpage.activity-stream.feeds.telemetry", false);'
		set_tel_pref "$ff_user_js" 'extensions.htmlaboutaddons.recommendations.enabled' 'user_pref("extensions.htmlaboutaddons.recommendations.enabled", false);'
		log "Firefox Telemetry Disabled In $ff_user_js"
	done < <(find "$ff_home/.mozilla/firefox/" "$ff_home/snap/firefox/common/.mozilla/firefox/" -maxdepth 1 -type d -name "*.default*" 2>/dev/null)
	if [ "$ff_found" = "false" ]; then
    	warn "Firefox: No Profile Found - Not Installed Or Not Used"
	fi
	unset ff_profile ff_user_js ff_found ff_home

	tb_found="false"
	while IFS= read -r tb_profile; do
		[ -z "$tb_profile" ] && continue
		tb_found="true"
		tb_user_js="$tb_profile/user.js"
		touch "$tb_user_js"
		set_tel_pref "$tb_user_js" 'datareporting.healthreport.uploadEnabled' 'user_pref("datareporting.healthreport.uploadEnabled", false);'
		set_tel_pref "$tb_user_js" 'datareporting.policy.dataSubmissionEnabled' 'user_pref("datareporting.policy.dataSubmissionEnabled", false);'
		set_tel_pref "$tb_user_js" 'mail.shell.checkDefaultClient' 'user_pref("mail.shell.checkDefaultClient", false);'
		set_tel_pref "$tb_user_js" 'mailnews.start_page.enabled' 'user_pref("mailnews.start_page.enabled", false);'
		log "Thunderbird Telemetry Disabled In $tb_user_js"
	done < <(find "/home/${SUDO_USER:-$USER}/.thunderbird/" "/home/${SUDO_USER:-$USER}/snap/thunderbird/common/.thunderbird/" -maxdepth 1 -type d -name "*.default*" 2>/dev/null)
	if [ "$tb_found" = "false" ]; then
    	warn "Thunderbird: No Profile Found - Not Installed Or Unused"
	fi
	unset tb_profile tb_user_js tb_found

	if command -v chromium >/dev/null 2>&1 || command -v chromium-browser >/dev/null 2>&1 || [ -d "/home/${SUDO_USER:-$USER}/.config/chromium" ]; then
		sudo mkdir -p /etc/chromium/policies/managed
		echo '{"MetricsReportingEnabled": false, "UserFeedbackAllowed": false}' | sudo tee /etc/chromium/policies/managed/disable-metrics.json > /dev/null
		log "Chromium Metrics Disabled Via Managed Policy"
	else
		warn "Chromium: Not Installed - Skipping"
	fi

	if gsettings list-schemas 2>/dev/null | grep -q "^org.gnome.desktop.privacy$"; then
		gsettings set org.gnome.desktop.privacy send-software-usage-stats false || warn "Failed To Set GNOME send-software-usage-stats"
		gsettings set org.gnome.desktop.privacy report-technical-problems false || warn "Failed To Set GNOME report-technical-problems"
	fi
	if gsettings list-schemas 2>/dev/null | grep -q "^org.cinnamon.desktop.privacy$"; then
    	gsettings set org.cinnamon.desktop.privacy remember-recent-files false || warn "Failed To Set Cinnamon remember-recent-files"
	fi

	# Apport crash reporting
	if dpkg -s apport >/dev/null 2>&1; then
		APPORT_DEFAULT="/etc/default/apport"
		if [ -f "$APPORT_DEFAULT" ]; then
			sudo cp -n "$APPORT_DEFAULT" "$APPORT_DEFAULT.bak" 2>/dev/null || true
			sudo sed -i -E 's/^enabled=.*/enabled=0/' "$APPORT_DEFAULT"
			grep -q '^enabled=' "$APPORT_DEFAULT" || echo 'enabled=0' | sudo tee -a "$APPORT_DEFAULT" > /dev/null
		fi
		sudo systemctl disable --now apport.service 2>/dev/null || true
		sudo systemctl mask apport.service 2>/dev/null || true
		sudo rm -rf /var/crash/* 2>/dev/null || true
		success "Apport Crash Reporting Disabled"
		unset APPORT_DEFAULT
	fi

	# Whoopsie crash uploads
	if dpkg -s whoopsie >/dev/null 2>&1; then
		if [ -f /etc/default/whoopsie ]; then
			sudo cp -n /etc/default/whoopsie /etc/default/whoopsie.bak 2>/dev/null || true
			sudo sed -i -E 's/^report_crashes=.*/report_crashes=false/' /etc/default/whoopsie
			grep -q '^report_crashes=' /etc/default/whoopsie || echo 'report_crashes=false' | sudo tee -a /etc/default/whoopsie > /dev/null
		fi
		sudo systemctl disable --now whoopsie.service 2>/dev/null || true
		sudo systemctl mask whoopsie.service 2>/dev/null || true
		success "whoopsie Crash Uploads Disabled"
	fi

	# Ubuntu Report / popularity-contest
	for report_pkg in ubuntu-report popularity-contest; do
		if dpkg -s "$report_pkg" >/dev/null 2>&1; then
			log "Purging Telemetry Package: $report_pkg"
			sudo apt purge -y "$report_pkg" 2>&1 | tee -a "$LOG_FILE" || warn "Failed To Purge $report_pkg"
		fi
	done
	unset report_pkg

	# Ubuntu Insights (25.10+) opt out and stop the per-user timers
	if command -v ubuntu-insights >/dev/null 2>&1; then
		sudo ubuntu-insights system-opt-out -s true 2>/dev/null || true
		for insights_source in linux ubuntu_desktop_provision ubuntu_release_upgrader wsl_setup; do
			ubuntu-insights consent "$insights_source" -s=false 2>/dev/null || true
		done
		unset insights_source
		for insights_timer in ubuntu-insights-collect.timer ubuntu-insights-upload.timer; do
			systemctl --user disable --now "$insights_timer" 2>/dev/null || true
		done
		unset insights_timer
		rm -rf "$HOME/.cache/ubuntu-insights" 2>/dev/null || true
		success "Ubuntu Insights Opted Out And Timers Disabled"
	fi

	# Zeitgeist activity logging and GeoClue location lookups
	for zeitgeist_pkg in zeitgeist-core zeitgeist-datahub; do
		if dpkg -s "$zeitgeist_pkg" >/dev/null 2>&1; then
			log "Purging Activity Logger: $zeitgeist_pkg"
			sudo apt purge -y "$zeitgeist_pkg" 2>&1 | tee -a "$LOG_FILE" || warn "Failed To Purge $zeitgeist_pkg"
		fi
	done
	unset zeitgeist_pkg
	if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^geoclue\.service"; then
		sudo systemctl disable --now geoclue.service 2>/dev/null || true
		sudo systemctl mask geoclue.service 2>/dev/null || true
		log "GeoClue Location Service Disabled"
	fi

	# Mint System Reports tray/autostart
	if is_mint && [ -f /etc/xdg/autostart/mintreport.desktop ]; then
		mkdir -p "$HOME/.config/autostart"
		printf '[Desktop Entry]\nType=Application\nName=System Reports\nHidden=true\n' > "$HOME/.config/autostart/mintreport.desktop"
		log "Mint System Reports Autostart Disabled For $USER"
	fi

	if command -v pro >/dev/null 2>&1; then
		sudo pro config set apt_news=false 2>&1 | tee -a "$LOG_FILE" || warn "pro config set apt_news=false Failed"
		for pro_unit in ubuntu-advantage.service ua-timer.timer ua-timer.service; do
			if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^$pro_unit"; then
				sudo systemctl disable --now "$pro_unit" 2>/dev/null || true
				sudo systemctl mask "$pro_unit" 2>/dev/null || true
			fi
		done
		unset pro_unit
		PRO_ESM_HOOK="/etc/apt/apt.conf.d/20apt-esm-hook.conf"
		if [ -f "$PRO_ESM_HOOK" ] && [ ! -L "$PRO_ESM_HOOK" ]; then
			sudo cp -n "$PRO_ESM_HOOK" "$PRO_ESM_HOOK.bak" 2>/dev/null || true
			sudo ln -sf /dev/null "$PRO_ESM_HOOK"
		fi
		unset PRO_ESM_HOOK
		success "Ubuntu Pro Apt Hook Neutralized; Daemon And Metering Timer Masked"
	fi
else
	warn "Skipped Reporting And Telemetry"
fi

# Disable Update Ads
if [ "$disable_update_ads" = "true" ]; then
    ESM_HOOK_CONF="/etc/apt/apt.conf.d/20apt-esm-hook.conf"
    MOTD_CONF="/etc/default/motd-news"

    if command -v pro >/dev/null 2>&1; then
        sudo pro config set apt_news=false 2>&1 | tee -a "$LOG_FILE" || warn "pro config set apt_news=false Failed"
        success "APT CLI News Disabled Via 'pro config'"
    else
        log "'pro' (ubuntu-advantage-tools) Not Installed - Skipping Its APT News Toggle"
    fi

    if [ -f "$ESM_HOOK_CONF" ] && [ ! -L "$ESM_HOOK_CONF" ]; then
        sudo cp -n "$ESM_HOOK_CONF" "$ESM_HOOK_CONF.bak" 2>/dev/null || true
        sudo ln -sf /dev/null "$ESM_HOOK_CONF"
        success "ESM Hook Config Neutralized ($ESM_HOOK_CONF -> /dev/null, Backup: $ESM_HOOK_CONF.bak)"
    elif [ -L "$ESM_HOOK_CONF" ]; then
        log "ESM Hook Config Already Neutralized"
    else
        log "ESM Hook Config Not Present - Skipping"
    fi

    if [ -f "$MOTD_CONF" ]; then
        sudo cp -n "$MOTD_CONF" "$MOTD_CONF.bak" 2>/dev/null || true
        sudo sed -i 's/^ENABLED=.*/ENABLED=0/' "$MOTD_CONF"
        if grep -q '^ENABLED=0' "$MOTD_CONF"; then
            success "MOTD News Updates Disabled (Backup: $MOTD_CONF.bak)"
        else
            error "Failed To Set ENABLED=0 In $MOTD_CONF - Check Manually"
        fi
    else
        log "$MOTD_CONF Not Found - MOTD News Not Active (Likely Mint) - Skipping"
    fi

    for ad_svc in apt-news.service esm-cache.service motd-news.timer; do
        if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "$ad_svc"; then
            sudo systemctl mask "$ad_svc" 2>&1 | tee -a "$LOG_FILE" || warn "Failed To Mask $ad_svc"
            success "Masked $ad_svc"
        else
            log "$ad_svc Not Present - Skipping"
        fi
    done
    unset ad_svc
    success "Update Ads Disabled"
else
    warn "Skipped Disabling Update Ads"
fi

# Configure Firewall
if [ "$configure_firewall" = "true" ]; then
	if ! command -v ufw &> /dev/null; then
        sudo apt install -y ufw || {
            error "Failed To Install UFW"
            exit 1
        }
    fi

    sudo ufw status numbered 2>/dev/null | tee -a "$LOG_FILE" || true
    sudo cp -n /etc/ufw/user.rules "/etc/ufw/user.rules.bak.$(date +%F-%H%M%S)" 2>/dev/null || true

    if [ "$auto_mode" != "true" ]; then
        zenity --question --title="Reset Firewall?" --text="This Will Reset All UFW Rules And Apply A Deny-Incoming Default.\nA Backup Is Saved To /etc/ufw/user.rules.bak.*\nContinue?" --width=480
        if [ $? -ne 0 ]; then
            warn "Firewall Configuration Cancelled By User"
            configure_firewall="false"
        fi
    fi
fi

if [ "$configure_firewall" = "true" ]; then
    sudo ufw --force reset
    sudo sed -i 's/^IPV6=.*/IPV6=yes/' /etc/default/ufw

    # Default: Deny incoming, allow outgoing, deny routed (forwarded) traffic, standard logging
    sudo ufw default deny incoming
    sudo ufw default allow outgoing
    sudo ufw default deny routed
    sudo ufw logging low

    # Enabling firewall should not strand a remote session
    ssh_needed="false"
    if [ -f /etc/ssh/sshd_config ] || command -v sshd >/dev/null 2>&1; then
        if systemctl is-enabled ssh >/dev/null 2>&1 || systemctl is-enabled sshd >/dev/null 2>&1 \
            || systemctl is-active ssh >/dev/null 2>&1 || systemctl is-active sshd >/dev/null 2>&1 \
            || ss -tln 2>/dev/null | grep -q ":22 "; then
            ssh_needed="true"
        fi
    fi
    if [ "$ssh_needed" = "true" ]; then
        sudo ufw allow 22/tcp || warn "Failed To Allow SSH (22/tcp)"
        if [ "$harden_ssh" = "true" ]; then
            log "SSH Hardening Selected: Firewall Keeps 22 Open For Now; SSH Section Will Migrate It To 2222"
        fi
    else
        log "No SSH Server Detected - Leaving All Incoming Ports Denied"
    fi
    unset ssh_needed

    sudo ufw --force enable
    sudo ufw status verbose 2>&1 | tee -a "$LOG_FILE"
    success "Firewall Configured And Enabled Successfully"
else
    warn "Skipped Firewall Configuration"
fi

# Kernel-level Anti-Spoofing
# Prevents IP address spoofing attacks, adds kernel-level network hardening measures.
# This does in no way replace a proper firewall.
if [ "$harden_net" = "true" ]; then
    sudo cp -n /etc/sysctl.d/99-network-hardening.conf "/etc/sysctl.d/99-network-hardening.conf.bak.$(date +%F-%H%M%S)" 2>/dev/null || true
    cat <<EOF | sudo tee /etc/sysctl.d/99-network-hardening.conf > /dev/null
# Anti-spoofing
net.ipv4.conf.all.rp_filter=1
net.ipv4.conf.default.rp_filter=1

# Disable ICMP redirects
net.ipv4.conf.all.accept_redirects=0
net.ipv4.conf.default.accept_redirects=0
net.ipv6.conf.all.accept_redirects=0
net.ipv6.conf.default.accept_redirects=0

# Disable source-routed packets
net.ipv4.conf.all.accept_source_route=0
net.ipv4.conf.default.accept_source_route=0
net.ipv6.conf.all.accept_source_route=0
net.ipv6.conf.default.accept_source_route=0

# Disable packet redirects sent by this host
net.ipv4.conf.all.send_redirects=0
net.ipv4.conf.default.send_redirects=0

# SYN flood protection
net.ipv4.tcp_syncookies=1

# Ignore broadcast ICMP requests
net.ipv4.icmp_echo_ignore_broadcasts=1

# IPv6 router advertisements
net.ipv6.conf.all.accept_ra=0
net.ipv6.conf.default.accept_ra=0

# Do not forward IP traffic
net.ipv4.ip_forward=0
net.ipv6.conf.all.forwarding=0

# Disable SUID core dumps
fs.suid_dumpable=0
EOF

    if sudo sysctl --system 2>&1 | tee -a "$LOG_FILE"; then
        success "Kernel-Level Network Hardening Enabled"
    else
        error "sysctl --system Reported Errors - Check Config"
    fi
else
    warn "Skipped Kernel-Level Network Hardening"
fi

# Harden SSH
if [ "$harden_ssh" = "true" ] && [ "$auto_mode" = "true" ]; then
    log "Auto Mode: SSH Hardening Selected - Proceeding Without Interactive Confirm"
fi

if [ "$harden_ssh" = "true" ] && [ "$auto_mode" != "true" ]; then
    zenity --question --title="Confirm SSH Hardening" --text="Are You Sure? This Will Change Your SSH Configuration And Port." --no-wrap
    if [ $? != 0 ]; then
        warn "SSH Hardening Cancelled By User"
        harden_ssh="false"
    fi
fi

if [ "$harden_ssh" = "true" ]; then
    SSHD_CONFIG="/etc/ssh/sshd_config"
    BACKUP="/etc/ssh/sshd_config.bak.$(date +%F-%H%M%S)"
    HARDENING_DROPIN="/etc/ssh/sshd_config.d/99-endpoint-hardening.conf"

    if [ ! -f "$SSHD_CONFIG" ]; then
        error "SSH Config $SSHD_CONFIG Not Found - Is openssh-server Installed? Skipping"
        harden_ssh="false"
    elif ss -tln 2>/dev/null | grep -q ":2222 "; then
        error "Port 2222 Already In Use - Skipping SSH Hardening To Avoid Conflict"
        harden_ssh="false"
    fi
fi

if [ "$harden_ssh" = "true" ]; then
    sudo cp "$SSHD_CONFIG" "$BACKUP"
    sudo mkdir -p /etc/ssh/sshd_config.d
    sudo tee "$HARDENING_DROPIN" > /dev/null <<EOF
PermitRootLogin no
PermitEmptyPasswords no
MaxAuthTries 3
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
Port 2222
EOF

    if ls "$HOME/.ssh/"*.pub >/dev/null 2>&1; then
        if ! grep -q "^PasswordAuthentication no" "$HARDENING_DROPIN" 2>/dev/null; then
            echo "PasswordAuthentication no" | sudo tee -a "$HARDENING_DROPIN" > /dev/null
        fi
    else
        warn "SSH Keys Not Detected In $HOME/.ssh - Leaving Password Auth Enabled"
    fi

    # Migrate the firewall rule
    if command -v ufw &> /dev/null; then
        sudo ufw allow 2222/tcp
        sudo ufw delete allow 22/tcp 2>/dev/null || true
        sudo ufw reload
    fi

    if ! sudo sshd -t; then
        warn "New SSH Config Invalid - Rolling Back..."
        sudo cp "$BACKUP" "$SSHD_CONFIG"
        sudo rm -f "$HARDENING_DROPIN"
        if command -v ufw &> /dev/null; then
            sudo ufw delete allow 2222/tcp 2>/dev/null || true
            sudo ufw allow 22/tcp 2>/dev/null || true
            sudo ufw reload 2>/dev/null || true
        fi
        if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^ssh\.service"; then
            sudo systemctl restart ssh || true
        else
            sudo systemctl restart sshd || true
        fi
        warn "SSH Config Restored"
    else
        if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^ssh\.service"; then
            sudo systemctl restart ssh
        else
            sudo systemctl restart sshd
        fi
        success "SSH Configuration Hardened. Port: 2222 (Backup: $BACKUP)"
    fi
else
    warn "Skipped SSH Hardening"
fi

# Remove $PATH Duplicates
if [ "$remove_duplicates_path" = "true" ]; then
    OLD_IFS=$IFS
    IFS=:
    NEWPATH=
    declare -A EXISTS=()
    for p in $PATH; do
        if [ -z "${EXISTS[$p]:-}" ]; then
            NEWPATH=${NEWPATH:+$NEWPATH:}$p
            EXISTS[$p]=yes
        fi
    done
    IFS=$OLD_IFS
    export PATH=$NEWPATH
    unset EXISTS
    if ! grep -q "debloat.sh: dedupe PATH" "$HOME/.bashrc" 2>/dev/null; then
        {
            echo ''
            echo '# debloat.sh: dedupe PATH (added automatically)'
            echo 'export PATH="$(printf "%s" "$PATH" | awk -v RS=: -v ORS=: "!seen[$0]++" | sed "s/:$//")"'
        } >> "$HOME/.bashrc"
        log "Persisted PATH Dedupe To $HOME/.bashrc (Takes Effect On Next Login)"
    fi
    success "Removed Duplicate Entries From \$PATH"
else
    warn "Skipped Removing Duplicates From \$PATH"
fi

# Disable Selected Services
if [ -n "${services_to_disable:-}" ]; then
    IFS=',' read -ra SERVICES <<< "$services_to_disable"
    for svc in "${SERVICES[@]}"; do
        svc_trimmed=$(echo "$svc" | xargs)  # Trim whitespace
        [ -z "$svc_trimmed" ] && continue
        case "$svc_trimmed" in
            NetworkManager|network-manager|systemd-resolved|systemd-networkd|dbus|sudo|ssh|ufw)
                warn "Refusing To Disable Critical Service: $svc_trimmed"
                continue
                ;;
        esac
        if systemctl list-unit-files --no-legend 2>/dev/null | grep -q "^$svc_trimmed\.service"; then
            sudo systemctl disable --now "$svc_trimmed" || warn "Failed To Disable $svc_trimmed.service"
            success "Disabled $svc_trimmed.service"
        else
            warn "Service $svc_trimmed.service Not Found"
        fi
    done
    unset SERVICES svc svc_trimmed
else
    warn "No Services To Disable"
fi

# Encrypt DNS Traffic
if [ "$encrypt_dns" = "true" ]; then
    if command -v ufw &> /dev/null; then
        sudo ufw allow in on lo to 127.0.0.1 port 53 proto udp
        sudo ufw allow in on lo to 127.0.0.1 port 53 proto tcp
        sudo ufw allow in on lo to ::1 port 53 proto udp
        sudo ufw allow in on lo to ::1 port 53 proto tcp
    fi

    dns_provider="$(printf '%s' "$(read_config "dns/provider")" | tr '[:upper:]' '[:lower:]')"
    [ -z "$dns_provider" ] && dns_provider="quad9"
    nextdns_id="$(read_config "dns/nextdns_id")"
    nextdns_id="${nextdns_id#https://}"
    nextdns_id="${nextdns_id#http://}"
    nextdns_id="${nextdns_id#dns.nextdns.io/}"
    nextdns_id="${nextdns_id%%/*}"
    nextdns_id="${nextdns_id%.dns.nextdns.io}"

    case "$dns_provider" in
        quad9)
            DNS_SERVERS="9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net 2620:fe::9#dns.quad9.net"
            FALLBACK_SERVERS="1.1.1.1#cloudflare-dns.com 1.0.0.1#cloudflare-dns.com 2606:4700:4700::1111#cloudflare-dns.com 2606:4700:4700::1001#cloudflare-dns.com"
            ;;
        cloudflare)
            DNS_SERVERS="1.1.1.1#cloudflare-dns.com 1.0.0.1#cloudflare-dns.com 2606:4700:4700::1111#cloudflare-dns.com 2606:4700:4700::1001#cloudflare-dns.com"
            FALLBACK_SERVERS="9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net 2620:fe::9#dns.quad9.net"
            ;;
        adguard)
            DNS_SERVERS="94.140.14.14#dns.adguard-dns.com 94.140.15.15#dns.adguard-dns.com 2a10:50c0::ad1:ff#dns.adguard-dns.com 2a10:50c0::ad2:ff#dns.adguard-dns.com"
            FALLBACK_SERVERS="9.9.9.9#dns.quad9.net 2620:fe::fe#dns.quad9.net"
            ;;
        nextdns)
            if [[ "$nextdns_id" =~ ^[A-Za-z0-9]{1,32}$ ]]; then
                DNS_SERVERS="45.90.28.0#${nextdns_id}.dns.nextdns.io 2a07:a8c0::#${nextdns_id}.dns.nextdns.io 45.90.30.0#${nextdns_id}.dns.nextdns.io 2a07:a8c1::#${nextdns_id}.dns.nextdns.io"
                FALLBACK_SERVERS="1.1.1.1#cloudflare-dns.com 2606:4700:4700::1111#cloudflare-dns.com"
            else
                warn "NextDNS Selected But dns/nextdns_id Is Missing/Invalid - Falling Back To Quad9"
                dns_provider="quad9"
                DNS_SERVERS="9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net 2620:fe::9#dns.quad9.net"
                FALLBACK_SERVERS="1.1.1.1#cloudflare-dns.com 2606:4700:4700::1111#cloudflare-dns.com"
            fi
            ;;
        *)
            warn "Unknown dns/provider '$dns_provider' - Falling Back To Quad9"
            dns_provider="quad9"
            DNS_SERVERS="9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net 2620:fe::9#dns.quad9.net"
            FALLBACK_SERVERS="1.1.1.1#cloudflare-dns.com 2606:4700:4700::1111#cloudflare-dns.com"
            ;;
    esac

    log "Configuring DNS Over TLS With Provider: $dns_provider"
    primary_ip=""
    for dot_server in $DNS_SERVERS; do
        dot_ip="${dot_server%%#*}"
        if [[ "$dot_ip" != *:* ]]; then
            primary_ip="$dot_ip"
            break
        fi
    done
    unset dot_server dot_ip
    if [ -n "$primary_ip" ] && ! timeout 5 bash -c "</dev/tcp/$primary_ip/853" 2>/dev/null; then
        warn "Port 853 To $primary_ip Unreachable - Network May Block DNS-over-TLS. Continuing Anyway; Revert If DNS Breaks"
        log "DoT Pre-Check Failed: TCP/853 To $primary_ip Unreachable"
    fi
    unset primary_ip

    sudo mkdir -p /etc/systemd/resolved.conf.d
    sudo cp -n /etc/systemd/resolved.conf /etc/systemd/resolved.conf.bak 2>/dev/null || true
    sudo cp -n /etc/systemd/resolved.conf.d/99-encrypted-dns.conf /etc/systemd/resolved.conf.d/99-encrypted-dns.conf.bak 2>/dev/null || true
    sudo tee /etc/systemd/resolved.conf.d/99-encrypted-dns.conf > /dev/null <<EOF
[Resolve]
DNS=$DNS_SERVERS
FallbackDNS=$FALLBACK_SERVERS
Domains=~.
DNSOverTLS=yes
DNSSEC=allow-downgrade
EOF

    REVERT_DNS="${DEBLOAT_REVERT_DNS:-$SCRIPT_DIR/revert-dns.sh}"
    if cat 2>/dev/null > "$REVERT_DNS" <<'EOF'
#!/bin/bash
# Generated by debloat.sh: revert encrypted DNS (systemd-resolved)
set -e
if [ "$(id -u)" -ne 0 ]; then
    SCRIPT_PATH="$(readlink -f "$0")"
    exec sudo -- "$SCRIPT_PATH" "$@"
fi
rm -f /etc/systemd/resolved.conf.d/99-encrypted-dns.conf
systemctl restart systemd-resolved
if command -v ufw >/dev/null 2>&1; then
    ufw delete allow in on lo to 127.0.0.1 port 53 proto udp >/dev/null 2>&1 || true
    ufw delete allow in on lo to 127.0.0.1 port 53 proto tcp >/dev/null 2>&1 || true
    ufw delete allow in on lo to ::1 port 53 proto udp >/dev/null 2>&1 || true
    ufw delete allow in on lo to ::1 port 53 proto tcp >/dev/null 2>&1 || true
fi
echo "Encrypted DNS disabled; systemd-resolved restarted."
EOF
    then
        chmod +x "$REVERT_DNS" 2>/dev/null || true
        log "Revert Script Generated: $REVERT_DNS"
    else
        warn "Could Not Generate Revert Script At $REVERT_DNS"
    fi

    sudo systemctl restart systemd-resolved || warn "Failed To Restart systemd-resolved"

    if [ -L /etc/resolv.conf ] || ! grep -q "NetworkManager" /etc/resolv.conf 2>/dev/null; then
        sudo ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
    else
        warn "/etc/resolv.conf Looks Managed By NetworkManager - Leaving It In Place"
    fi

    systemd_status=$(systemctl is-active systemd-resolved)
    if [ "$systemd_status" != "active" ]; then
        error "systemd-resolved Is Not Running - DNS Change May Be Incomplete. Run: $REVERT_DNS"
    else
        success "Successfully Configured DNS-Over-TLS ($dns_provider, Drop-In: /etc/systemd/resolved.conf.d/99-encrypted-dns.conf)"
        log "Verify Your DNS Provider By Visiting https://ipleak.net/"
        if [ "$dns_provider" = "nextdns" ]; then
            log "NextDNS Profile: $nextdns_id (DoH Path: https://dns.nextdns.io/$nextdns_id; Resolver Uses DoT)"
        fi
        log "To Revert: $REVERT_DNS"
    fi
    unset dns_provider nextdns_id DNS_SERVERS FALLBACK_SERVERS REVERT_DNS systemd_status
else
    warn "Skipped DNS Encryption"
fi

# Install Programs
if [ "$install_programs" = "true" ]; then
	declare -A tools=()
	while IFS= read -r tool_entry; do
		[ -z "$tool_entry" ] && continue
		tool_name="${tool_entry%%=*}"
		tool_cmd="${tool_entry#*=}"
		if [ "$tool_name" = "$tool_entry" ] || [ -z "$tool_cmd" ]; then
			warn "Ignoring Invalid install/tools Entry: $tool_entry"
			continue
		fi
		tools["$tool_name"]="$tool_cmd"
	done < <(printf '%s\n' "$(read_config "install/tools")" | tr ';' '\n')
	unset tool_entry tool_name tool_cmd

	if [ ${#tools[@]} -eq 0 ]; then
		warn "No Programs Configured In install/tools - Skipping Program Installations"
	else
		if [ "$update_system" != "true" ]; then
			sudo apt update || warn "apt update Failed - Installs May Fail On Stale Cache"
		fi
		for tool in $(printf '%s\n' "${!tools[@]}" | sort); do
			echo "Installing $tool..."
			if sudo bash -c "${tools[$tool]}"; then
				success "Installed $tool"
				echo
			else
				error "Failed Installing $tool"
				echo
			fi
		done
	fi
else
	warn "Skipped Program Installations"
fi

# Clean Old Kernels
if [ "$cleanup_kernels" = "true" ]; then
    log "Checking For Old Kernels"
    keep_kernels="$(read_config "kernels/keep")"
    if ! [[ "$keep_kernels" =~ ^[0-9]+$ ]] || [ "$keep_kernels" -lt 1 ]; then
        keep_kernels=2
    fi

    mapfile -t kernel_abis < <(
        dpkg-query -W -f='${db:Status-Abbrev}\t${binary:Package}\n' 2>/dev/null \
            | awk -F '\t' '$1 ~ /^ii/ && $2 ~ /^linux-image-(unsigned-)?[0-9]+\.[0-9]+\.[0-9]+-[0-9]+-/ {print $2}' \
            | sed -E 's/^linux-image-(unsigned-)?([0-9]+\.[0-9]+\.[0-9]+-[0-9]+)-.*/\2/' \
            | sort -Vu
    )

    declare -A keep_kernel_abi=()
    abi_count=${#kernel_abis[@]}
    if [ "$abi_count" -gt 0 ]; then
        start=$((abi_count - keep_kernels))
        [ "$start" -lt 0 ] && start=0
        for ((i = start; i < abi_count; i++)); do
            keep_kernel_abi["${kernel_abis[$i]}"]=yes
        done
    fi

    running_kernel="$(uname -r)"
    if [[ "$running_kernel" =~ ^([0-9]+\.[0-9]+\.[0-9]+-[0-9]+) ]]; then
        keep_kernel_abi["${BASH_REMATCH[1]}"]=yes
    fi

    old_kernel_abis=()
    for abi in "${kernel_abis[@]}"; do
        if [ -z "${keep_kernel_abi[$abi]:-}" ]; then
            old_kernel_abis+=("$abi")
        fi
    done

    old_kernel_pkgs=()
    if [ ${#old_kernel_abis[@]} -gt 0 ]; then
        mapfile -t installed_pkgs < <(dpkg-query -W -f='${db:Status-Abbrev}\t${binary:Package}\n' 2>/dev/null | awk -F '\t' '$1 ~ /^ii/ {print $2}')
        for old_abi in "${old_kernel_abis[@]}"; do
            old_abi_re="${old_abi//./\\.}"
            for pkg in "${installed_pkgs[@]}"; do
                if [[ "$pkg" =~ ^linux-(image|headers|modules|restricted-modules|objects|signatures|tools|cloud-tools|kbuild)-.*${old_abi_re}(-|$) ]]; then
                    old_kernel_pkgs+=("$pkg")
                fi
            done
        done
    fi

    if [ ${#old_kernel_pkgs[@]} -eq 0 ]; then
        log "No Old Kernel Packages Found (Keeping Running Kernel And Newest $keep_kernels)"
    else
        log "Old Kernel Packages Found: ${old_kernel_pkgs[*]}"
        remove_old_kernels="false"
        if [ "$auto_mode" = "true" ]; then
            remove_old_kernels="true"
            log "Auto Mode: Removing Old Kernel Packages Without Prompt"
        else
            zenity --question --title="Old Kernel Packages" --text="Old Kernel Packages Detected:\n${old_kernel_pkgs[*]}\n\nThe Running Kernel And Newest $keep_kernels Kernels Will Be Kept.\n\nRemove These Packages Now?" --width=560
            if [ $? -eq 0 ]; then
                remove_old_kernels="true"
            fi
        fi
        if [ "$remove_old_kernels" = "true" ]; then
            log "Removing Old Kernel Packages: ${old_kernel_pkgs[*]}"
            sudo apt-get purge -y "${old_kernel_pkgs[@]}" 2>&1 | tee -a "$LOG_FILE"
            if [ "${PIPESTATUS[0]}" -eq 0 ]; then
                sudo update-grub 2>&1 | tee -a "$LOG_FILE" || warn "update-grub Failed After Kernel Removal"
                success "Removed Old Kernel Packages"
            else
                warn "Failed To Remove Old Kernel Packages"
            fi
        else
            warn "User Chose Not To Remove Old Kernel Packages"
        fi
        unset remove_old_kernels
    fi
    unset keep_kernels kernel_abis keep_kernel_abi abi_count start i running_kernel old_kernel_abis old_kernel_pkgs installed_pkgs old_abi old_abi_re pkg abi
else
    warn "Skipped Old Kernel Cleanup"
fi

# Reclaim Disk Space
if [ "$reclaim_disk" = "true" ]; then
    log "Reclaiming Disk Space"
    JOURNALD_CONF="/etc/systemd/journald.conf.d/99-debloat.conf"
    sudo mkdir -p /etc/systemd/journald.conf.d
    sudo cp -n "$JOURNALD_CONF" "$JOURNALD_CONF.bak" 2>/dev/null || true
    sudo tee "$JOURNALD_CONF" > /dev/null <<'EOF'
[Journal]
SystemMaxUse=200M
SystemMaxFileSize=50M
EOF
    sudo systemctl restart systemd-journald 2>/dev/null || warn "Failed To Restart systemd-journald"
    sudo journalctl --vacuum-size=200M 2>&1 | tee -a "$LOG_FILE" || warn "journalctl Vacuum Failed"
    log "Journal Capped At 200M ($JOURNALD_CONF)"
    unset JOURNALD_CONF

    if [ -d /var/lib/systemd/coredump ] || [ -f /etc/systemd/coredump.conf ] || command -v coredumpctl >/dev/null 2>&1; then
        COREDUMP_CONF="/etc/systemd/coredump.conf.d/99-debloat.conf"
        sudo mkdir -p /etc/systemd/coredump.conf.d
        sudo cp -n "$COREDUMP_CONF" "$COREDUMP_CONF.bak" 2>/dev/null || true
        sudo tee "$COREDUMP_CONF" > /dev/null <<'EOF'
[Coredump]
MaxUse=200M
KeepFree=1G
EOF
        if [ -d /var/lib/systemd/coredump ]; then
            sudo find /var/lib/systemd/coredump -mindepth 1 -delete 2>/dev/null || true
        fi
        log "Systemd Coredumps Cleared And Capped At 200M ($COREDUMP_CONF)"
        unset COREDUMP_CONF
    fi
    if [ -d /var/crash ]; then
        sudo find /var/crash -mindepth 1 -delete 2>/dev/null || true
        log "Crash Reports Cleared (/var/crash)"
    fi

    log "Removing Orphaned Packages"
    sudo apt-get autoremove --purge -y 2>&1 | tee -a "$LOG_FILE" || warn "apt autoremove Failed"
    mapfile -t rc_pkgs < <(dpkg-query -W -f='${db:Status-Abbrev}\t${binary:Package}\n' 2>/dev/null | awk '$1 == "rc" {print $2}')
    if [ ${#rc_pkgs[@]} -gt 0 ]; then
        log "Purging Residual Package Configs (${#rc_pkgs[@]}): ${rc_pkgs[*]}"
        sudo apt-get purge -y '~c' 2>&1 | tee -a "$LOG_FILE" || warn "Residual Package Config Purge Failed"
    else
        log "No Residual Package Configs Found"
    fi
    unset rc_pkgs
    sudo apt-get autoclean 2>&1 | tee -a "$LOG_FILE" || warn "apt autoclean Failed"
    sudo apt-get clean 2>&1 | tee -a "$LOG_FILE" || warn "apt clean Failed"

    rm -rf "$HOME/.cache/thumbnails" "$HOME/.thumbnails" 2>/dev/null || true
    log "Thumbnail Caches Cleared"

    if is_snap_active; then
        if sudo snap set system refresh.retain=2 2>/dev/null; then
            log "snapd refresh.retain Set To 2"
        else
            warn "Could Not Set snapd refresh.retain"
        fi
        snap_removed=0
        while read -r snap_name snap_rev; do
            if [ -z "$snap_name" ] || [ -z "$snap_rev" ]; then
                continue
            fi
            log "Removing Disabled Snap Revision: $snap_name ($snap_rev)"
            if sudo snap remove "$snap_name" --revision="$snap_rev" 2>&1 | tee -a "$LOG_FILE"; then
                snap_removed=$((snap_removed + 1))
            else
                warn "Failed To Remove Snap Revision $snap_name ($snap_rev)"
            fi
        done < <(LC_ALL=C snap list --all 2>/dev/null | awk 'NR>1 && $NF ~ /(^|,)disabled(,|$)/ {print $1, $3}')
        if [ "$snap_removed" -eq 0 ]; then
            log "No Disabled Snap Revisions Found"
        fi
        if [ -d /var/lib/snapd/cache ]; then
            sudo find /var/lib/snapd/cache -mindepth 1 -delete 2>/dev/null || true
            log "Snap Cache Cleared"
        fi
        unset snap_removed snap_name snap_rev
    fi

    if command -v flatpak >/dev/null 2>&1; then
        flatpak uninstall --user --unused -y --noninteractive 2>&1 | tee -a "$LOG_FILE" || true
        sudo flatpak uninstall --system --unused -y --noninteractive 2>&1 | tee -a "$LOG_FILE" || warn "Flatpak Unused Runtime Cleanup Failed"
        if [ -d "$HOME/.var/app" ]; then
            flatpak_data_cleaned="false"
            if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
                if flatpak uninstall --delete-data -y --noninteractive 2>&1 | tee -a "$LOG_FILE"; then
                    flatpak_data_cleaned="true"
                fi
            fi
            if [ "$flatpak_data_cleaned" = "false" ]; then
                mapfile -t installed_flatpaks < <(flatpak list --app --columns=application 2>/dev/null)
                for app_dir in "$HOME/.var/app"/*; do
                    [ -d "$app_dir" ] || continue
                    app_id="$(basename "$app_dir")"
                    app_installed="false"
                    for installed_id in "${installed_flatpaks[@]}"; do
                        if [ "$installed_id" = "$app_id" ]; then
                            app_installed="true"
                            break
                        fi
                    done
                    if [ "$app_installed" = "false" ]; then
                        rm -rf "$app_dir" 2>/dev/null || true
                    fi
                done
                unset installed_flatpaks app_dir app_id app_installed installed_id
            fi
            unset flatpak_data_cleaned
            find "$HOME/.var/app" -mindepth 2 -maxdepth 2 -type d -name cache -exec find {} -mindepth 1 -delete \; 2>/dev/null || true
            log "Flatpak Residual Data And App Caches Cleared"
        fi
        if ! pgrep -x flatpak >/dev/null 2>&1 && compgen -G "/var/tmp/flatpak-cache-*" >/dev/null; then
            sudo find /var/tmp -maxdepth 1 -type d -name 'flatpak-cache-*' -exec rm -rf {} + 2>/dev/null || true
            log "Flatpak Staging Caches Cleared"
        fi
    else
        log "Flatpak Not Installed - Skipping Unused Runtimes"
    fi

    success "Disk Reclaim Complete"
    df -h / 2>/dev/null | tail -n1 | tee -a "$LOG_FILE" || true
else
    warn "Skipped Disk Reclaim"
fi

# Reboot
if [ "$reboot_system" = "true" ]; then
    commence_reboot="true"
    if [ "$auto_mode" != "true" ]; then
        zenity --question --title="Reboot?" --text="All Selected Operations Finished.\nReboot Now?" --width=400
        if [ $? -ne 0 ]; then
            commence_reboot="false"
            warn "Reboot Cancelled By User"
        fi
    fi
    if [ "$commence_reboot" = "true" ]; then
        log "Rebooting..."
        sudo reboot
    fi
    unset commence_reboot
fi
