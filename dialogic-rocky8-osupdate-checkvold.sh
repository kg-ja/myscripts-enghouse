#!/bin/bash
# Rocky Linux 8 OS update prerequisite check - v1.3

if (( EUID != 0 )); then
    echo 'ERROR: Run this script as root.'
    exit 1
fi

clear

clear 

export LC_ALL=C
umask 077
CURRENT_TIMESTAMP=$(date)
HOST_NAME=$(hostname)
theSerial=$(dmidecode -t system | grep Serial | awk '{print $3}')
IP_VM=$(ip -4 addr show dev eth0 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1 | head -n1)
IP_HW=$(ip -4 addr show dev mgmt 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1 | head -n1)

IP_VM="${IP_VM:-NA}"
IP_HW="${IP_HW:-NA}"

LOG_FILE="/tmp/dialogic-rocky8-osupdate-check-$(hostname)-${IP_VM}-${IP_HW}-$(date +%Y%m%d-%H%M%S).txt"
UPLOAD_DIR=/eventdata/dialogic-rocky8-osupdate
MIN_VERSION=3.9.3-140.0.000

if ! (set -o noclobber; : > "$LOG_FILE"); then
    echo 'ERROR: Cannot create log file.' >&2
    exit 1
fi

chmod 755 $LOG_FILE

exec > >(tee -a "$LOG_FILE") 2>&1
trap 'rc=$?; printf "\nExit status: %s\nLog file: %s\n" "$rc" "$LOG_FILE"' EXIT

section() { printf '\n%s\n%s\n%s\n' '================================================================' "$1" '================================================================'; }



section 'DIALOGIC ROCKY LINUX 8 OS UPDATE - PREREQUISITE CHECK'
printf 'Hostname: %s\nDate: %s\nLog file: %s\n' "$(hostname)" "$(date)" "$LOG_FILE"
echo "======================================================================================="  >> $LOG_FILE
echo "Date: $CURRENT_TIMESTAMP"  >> $LOG_FILE
echo "Hostname: $HOST_NAME" >> $LOG_FILE
echo "VM MGMT IP: $IP_VM"  >> $LOG_FILE
echo "HP Mgmt IP: $IP_HW"  >> $LOG_FILE
echo "---------------------------------------------------------------------------------------"  >> $LOG_FILE
echo "HW/VM -SBC-License-Platform-Details"  >> $LOG_FILE
dmidecode -t system | grep Manufacturer  >> $LOG_FILE
dmidecode -t system | grep Product  >> $LOG_FILE
dmidecode -t system | grep Serial  >> $LOG_FILE
dmidecode -t system | grep UUID  >> $LOG_FILE
echo "---------------------------------------------------------------------------------------"  >> $LOG_FILE
echo "======================================================================================="  >> $LOG_FILE
cat /opt/bnet/release_info  >> $LOG_FILE
echo "---------------------------------------------------------------------------------------"  >> $LOG_FILE
echo ""
echo "Active kernel-version: $(uname -r)"  >> $LOG_FILE
echo "---------------------------------------------------------------------------------------"  >> $LOG_FILE
echo "***LIST-ALL-KERNEL-VERSIONS***"  >> $LOG_FILE
ls -l /boot/vmlinuz* >> $LOG_FILE
echo "======================================================================================="  >> $LOG_FILE

echo "***JAVA-VERSION***"  >> $LOG_FILE
java -version >> "$LOG_FILE" 2>&1

echo "---------------------------------------------------------------------------------------"  >> $LOG_FILE
/opt/bnet/scripts/getVMVSystemInfo  >> $LOG_FILE
echo "---------------------------------------------------------------------------------------"  >> $LOG_FILE


section '1. FILESYSTEM STORAGE SUMMARY'
space_ok=1
if ! df -hT; then space_ok=0; fi

check_space() {
    local mount="$1" minimum="$2" label="$3" available human
    if ! mountpoint -q -- "$mount"; then
        printf '[FAIL] %s: Not a mounted filesystem.\n' "$mount"
        space_ok=0
        return
    fi
    if ! available=$(df -B1 --output=avail -- "$mount" | tail -n 1); then
        available=''
    fi
    available=${available//[[:space:]]/}
    if [[ ! $available =~ ^[0-9]+$ ]]; then
        printf '[FAIL] %s: Unable to determine available space.\n' "$mount"
        space_ok=0
        return
    fi
    human=$(numfmt --to=iec-i --suffix=B --format='%.2f' "$available")
    if (( available > minimum )); then
        printf '[PASS] %-12s Available: %-12s Required: > %s\n' "$mount" "$human" "$label"
    else
        printf '[FAIL] %-12s Available: %-12s Required: > %s\n' "$mount" "$human" "$label"
        space_ok=0
    fi
}

section '2. STORAGE CRITERIA'
set -o pipefail
check_space /boot $((120*1024**2)) '120 MiB'
check_space / $((4*1024**3)) '4 GiB'
check_space /eventdata $((22*1024**3)) '22 GiB'
if (( space_ok )); then
    echo 'RESULT: Space criteria is met.'
else
    echo 'RESULT: Space criteria is NOT met.'
fi

section '3. SOFTWARE SUMMARY AND VERSION CHECK'
software_ok=0
if summary=$(/opt/bnet/scripts/swMgr Summary 2>&1); then
    printf '%s\n' "$summary"
    if [[ $summary =~ (^|[[:space:]])ACTIVE_VERSION=bordernet-([0-9]+\.[0-9]+\.[0-9]+-[0-9]+(\.[0-9]+\.[0-9]+)?)\|DESIGNATED_ROLE= ]]; then
        active_version=${BASH_REMATCH[2]}
        printf '\nActive version:  %s\nMinimum version: %s\n' "$active_version" "$MIN_VERSION"
        # Compare numeric version components, including zero-padded build numbers.
        IFS='.-' read -r -a active_parts <<< "$active_version"
        IFS='.-' read -r -a min_parts <<< "$MIN_VERSION"
        # Legacy versions omit the final two build components; treat them as zero.
        if (( ${#active_parts[@]} == 4 )); then
            active_parts+=(0 0)
        fi
        software_ok=1
        for i in "${!min_parts[@]}"; do
            if (( 10#${active_parts[i]} > 10#${min_parts[i]} )); then
                break
            elif (( 10#${active_parts[i]} < 10#${min_parts[i]} )); then
                software_ok=0
                break
            fi
        done
    else
        echo 'ERROR: Unable to extract a valid ACTIVE_VERSION from swMgr Summary.'
    fi
else
    printf '%s\n' "$summary"
    echo 'ERROR: swMgr Summary failed.'
fi
if (( software_ok )); then
    echo 'RESULT: Software criteria is met.'
else
    echo 'RESULT: Software criteria is NOT met.'
fi

section '4. OPERATING SYSTEM CHECK'
os_ok=0
if [[ -r /etc/os-release ]]; then
    os_id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '\"\047')
    os_version=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d '\"\047')
    os_name=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release)
    printf 'Detected OS: %s\nOS ID: %s\nOS version: %s\nRequired OS: Rocky Linux 8.x\n' "$os_name" "$os_id" "$os_version"
    if [[ $os_id == rocky && $os_version =~ ^8(\.[0-9]+)*$ ]]; then
        os_ok=1
    fi
else
    echo 'ERROR: Unable to read /etc/os-release.'
fi
if (( os_ok )); then
    echo '[PASS] RESULT: Operating system criteria is met.'
else
    echo '[FAIL] RESULT: Operating system criteria is NOT met.'
fi

section '5. OVERALL PREREQUISITE STATUS' 
if (( ! space_ok || ! software_ok || ! os_ok )); then
    echo '[FAIL] One or more prerequisite checks failed.'
    echo 'Do not proceed with OS update preparation until the failed checks are resolved.'
    echo 'No upload directory was created by this run.'
    exit 1
fi
echo '[PASS] Storage, software and operating system criteria are met.'
echo 'Server meets the checked prerequisites for Rocky Linux 8 OS update preparation.'

section '6. PREPARE UPLOAD DIRECTORY'
while true; do
    printf 'Would you like to create the relevant folder to upload the necessary files? [yes/no]: '
    if ! IFS= read -r answer; then
        printf '\nNo input received. Exiting without creating a folder.\n'
        exit 0
    fi
    printf '\nCustomer selection: %q\n' "$answer"
    case "${answer,,}" in
        n|no) echo 'Folder creation declined. Exiting.'; exit 0 ;;
        y|yes) break ;;
        *) echo 'Please enter yes or no.' ;;
    esac
done

# Refuse symlinks and non-directory objects at the destination.
if [[ -L $UPLOAD_DIR || ( -e $UPLOAD_DIR && ! -d $UPLOAD_DIR ) ]]; then
    echo "ERROR: Unsafe upload directory path: $UPLOAD_DIR"
    exit 1
fi
# Check existing directory before making any changes.
if [[ -d $UPLOAD_DIR ]]; then
    printf 'Existing upload directory found: %s\n' "$UPLOAD_DIR"
    ls -ld -- "$UPLOAD_DIR"
else
    printf 'Upload directory does not exist. Creating: %s\n' "$UPLOAD_DIR"
    if ! mkdir -m 0755 -- "$UPLOAD_DIR"; then
        echo 'ERROR: Failed to create upload directory.'
        exit 1
    fi
fi

if ! owner=$(stat -c '%U:%G' -- "$UPLOAD_DIR"); then
    echo 'ERROR: Unable to determine directory ownership.'
    exit 1
fi
if [[ $owner != sysadmin:sysadmin ]]; then
    printf '[WARN] Current ownership: %s. Correcting to sysadmin:sysadmin.\n' "$owner"
    if ! chown sysadmin:sysadmin -- "$UPLOAD_DIR"; then
        echo 'ERROR: Failed to correct directory ownership.'
        exit 1
    fi
else
    echo '[PASS] Directory ownership is correct: sysadmin:sysadmin.'
fi

# Ensure owner permissions without changing existing group/other permissions.
if ! mode=$(stat -c '%a' -- "$UPLOAD_DIR"); then
    echo 'ERROR: Unable to determine directory permissions.'
    exit 1
fi
if (( (8#$mode & 0700) != 0700 )); then
    printf '[WARN] Current permissions: %s. Adding owner read/write/execute.\n' "$mode"
    if ! chmod u+rwx -- "$UPLOAD_DIR"; then
        echo 'ERROR: Failed to correct directory permissions.'
        exit 1
    fi
else
    printf '[PASS] Owner permissions are correct: %s.\n' "$mode"
fi

# Verify effective access as the actual upload account, including parent paths.
if ! runuser -u sysadmin -- test -r "$UPLOAD_DIR" ||
   ! runuser -u sysadmin -- test -w "$UPLOAD_DIR" ||
   ! runuser -u sysadmin -- test -x "$UPLOAD_DIR"; then
    echo 'ERROR: sysadmin does not have effective read/write/traverse access.'
    echo 'Check parent directory permissions, ACLs and filesystem mount options.'
    exit 1
fi
if [[ $(stat -c '%U:%G' -- "$UPLOAD_DIR") != sysadmin:sysadmin ]]; then
    echo 'ERROR: Final ownership verification failed.'
    exit 1
fi
echo '[PASS] sysadmin has read, write and traverse access.'
printf 'SUCCESS: Relevant folder created or verified: %s\n' "$UPLOAD_DIR"
ls -ld -- "$UPLOAD_DIR"
printf '\nYou can now upload the following files using WinSCP or similar software:\n'
printf '  1. dialogic-rocky8-osupdate-bundle.run\n  2. dialogic-rocky8-osupdate-bundle.run.sha256.txt\n'
printf '\nDestination: %s\n' "$UPLOAD_DIR"
echo 'Prerequisite check and upload directory preparation completed successfully.'

