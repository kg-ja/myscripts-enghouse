#!/bin/bash
# Rocky Linux 8 OS update prerequisite check - v1.6

if (( EUID != 0 )); then
    echo 'ERROR: Run this script as root.'
    exit 1
fi



if [[ -t 1 && -n ${TERM:-} ]]; then
    clear
fi

export LC_ALL=C
umask 077
CURRENT_TIMESTAMP=$(date)
HOST_NAME=$(hostname)
theSerial=$(dmidecode -t system 2>/dev/null | grep Serial | awk '{print $3}')
IP_VM=$(ip addr show eth0 2>/dev/null | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)
IP_HW=$(ip addr show mgmt 2>/dev/null | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)

postgres_version=$(psql --version 2>/dev/null | awk '{print $3}')

git_version=$(git --version 2>/dev/null | awk '{print $3}')

java_version=$(java -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')

kernel_version=$(uname -r)

# Active BorderNet software version
bn_software=$(/opt/bnet/scripts/swMgr Summary 2>/dev/null | tr '|' '\n' | awk -F= '$1=="ACTIVE_VERSION" {print $2; exit}')

# Operating system name and version
bn_osversion=$(source /etc/os-release 2>/dev/null && echo "$NAME $VERSION_ID" | tr -d ' ')

# Total number of logical CPUs
cpu=$(lscpu | awk '/^CPU\(s\):/ {print $2}')

# Total installed memory
memory=$(dmidecode -t memory 2>/dev/null | awk '
/^[[:space:]]*Size:/ {
    if ($2 ~ /^[0-9]+([.][0-9]+)?$/) {
        if ($3 == "MB") total_mb += $2
        else if ($3 == "GB") total_mb += $2 * 1024
        else if ($3 == "TB") total_mb += $2 * 1024 * 1024
    }
}
END {
    if (total_mb > 0)
        printf "%.2fGB", total_mb / 1024
}')

# Default values if information is unavailable
theSerial="${theSerial:-NA}"
IP_VM="${IP_VM:-NA}"
IP_HW="${IP_HW:-NA}"
bn_software="${bn_software:-NA}"
bn_osversion="${bn_osversion:-NA}"
cpu="${cpu:-NA}"
memory="${memory:-NA}"
git_version="${git_version:-NA}"
postgres_version="${postgres_version:-NA}"
java_version="${java_version:-NA}"
kernel_version="${kernel_version:-NA}"

LOG_FILE="/tmp/dialogic-rocky8-osupdate-check-$(hostname)-${IP_VM}-${IP_HW}-$(date +%Y%m%d-%H%M%S).txt"
UPLOAD_DIR=/eventdata/dialogic-rocky8-osupdate
MIN_VERSION=3.9.3-140.0.000


if ! (set -o noclobber; : > "$LOG_FILE"); then
    echo 'ERROR: Cannot create log file.' >&2
    exit 1
fi

chmod 755 $LOG_FILE


system_information()
{
echo "============================================================"
echo "                  SYSTEM INFORMATION"
echo "============================================================"
echo "Date                 : $CURRENT_TIMESTAMP"
echo "Hostname             : $HOST_NAME"
echo "Serial Number        : $theSerial"
echo "VM Management IP     : $IP_VM"
echo "HW Management IP     : $IP_HW"
echo "BorderNet Software   : $bn_software"
echo "Operating System     : $bn_osversion"
echo "CPU Count            : $cpu"
echo "Installed Memory     : $memory"
echo "Kernel Version       : $kernel_version"
echo "PostgreSQL Version   : $postgres_version"
echo "Git Version          : $git_version"
echo "Java Version         : $java_version"
echo "============================================================"
}

hardware_platform()
{

echo "1.HARDWARE BASIC INFO"
echo
echo "======================================================================================="
echo "HW/VM -SBC-License-Platform-Details"
dmidecode -t system | grep Manufacturer
dmidecode -t system | grep Product
dmidecode -t system | grep Serial
dmidecode -t system | grep UUID
echo "---------------------------------------------------------------------------------------"
cat /opt/bnet/release_info
echo "---------------------------------------------------------------------------------------"
/opt/bnet/scripts/getVMVSystemInfo
echo "---------------------------------------------------------------------------------------"
/opt/bnet/scripts/swMgr Summary
echo
echo "---------------------------------------------------------------------------------------"

/opt/bnet/bin/bnetscs -ver

echo
echo "---------------------------------------------------------------------------------------"

echo

}

# Write the inventory header only to the log; prerequisite checks remain interactive.
{
    system_information
    hardware_platform
} >> "$LOG_FILE" 2>&1

exec 3>>"$LOG_FILE"
exec > >(tee -a /dev/fd/3) 2>&1
exec 3>&-
finalize_log() {
    local rc=$? status final_log
    if (( rc == 0 )); then
        status=PASS
    else
        status=FAIL
    fi
    final_log="${LOG_FILE%.txt}_${status}.txt"
    if mv -n -- "$LOG_FILE" "$final_log" && [[ ! -e $LOG_FILE ]]; then
        LOG_FILE="$final_log"
    else
        printf '\n[WARN] Unable to rename log file to %s\n' "$final_log"
    fi
    printf '\nExit status: %s\nFinal result: %s\nLog file: %s\n' "$rc" "$status" "$LOG_FILE"
    exit "$rc"
}
trap finalize_log EXIT

section() { printf '\n%s\n%s\n%s\n' '================================================================' "$1" '================================================================'; }



section 'DIALOGIC ROCKY LINUX 8 OS UPDATE - PREREQUISITE CHECK'
printf 'Log file: %s\n' "$LOG_FILE"

# Retain the original detailed kernel and Java diagnostics.
echo "***LIST-ALL-KERNEL-VERSIONS***"
ls -l /boot/vmlinuz*
echo "---------------------------------------------------------------------------------------"
echo "***JAVA-VERSION***"
java -version
echo "---------------------------------------------------------------------------------------"

section '1. FILESYSTEM STORAGE SUMMARY'
space_ok=1
if ! df -hT; then space_ok=0; fi

check_space() {
    local mount="$1" minimum="$2" label="$3" available human backing target
    if [[ ! -d "$mount" ]]; then
        printf '[FAIL] %s: Required directory does not exist.\n' "$mount"
        space_ok=0
        return
    fi
    # /boot may reside on the root filesystem (e.g. KVM deployments).
    # Keep the dedicated mount requirement for all other paths.
    if [[ "$mount" != /boot ]] && ! mountpoint -q -- "$mount"; then
        printf '[FAIL] %s: Not a mounted filesystem.\n' "$mount"
        space_ok=0
        return
    fi
    if ! backing=$(findmnt -n -T "$mount" -o SOURCE) ||
       ! target=$(findmnt -n -T "$mount" -o TARGET); then
        printf '[FAIL] %s: Unable to identify backing filesystem.\n' "$mount"
        space_ok=0
        return
    fi
    if [[ "$mount" == /boot && "$target" != /boot ]]; then
        printf '[INFO] /boot shares filesystem %s mounted on %s.\n' "$backing" "$target"
    else
        printf '[INFO] %s: Filesystem %s mounted on %s.\n' "$mount" "$backing" "$target"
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

