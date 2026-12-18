#!/bin/bash
###############################################################################
# snmp_analytics_integration.sh - v1.1
# Configure Analytics threshold SNMP trap forwarding.
# Only snmpEnable, snmp.cshost and snmp.trapPort are modified.
###############################################################################

export LC_ALL=C
umask 077

CURRENT_TIMESTAMP=$(date)
HOST_NAME=$(hostname)
iface=$(ip -o link show 2>/dev/null | awk -F': ' '$1==2 {print $2}' | cut -d@ -f1)
iface=${iface:-N/A}
IP_VM=$(ip -4 addr show dev "$iface" 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1 | head -n1)
IP_VM=${IP_VM:-NA}

LOG_FILE=$(mktemp "/tmp/snmp_analytics_integration-${HOST_NAME}-${IP_VM}-$(date +%Y%m%d-%H%M%S)-XXXXXX.txt") || exit 1
exec > >(tee -a "$LOG_FILE") 2>&1

THRESHOLD_CONF="/opt/analytic/datareader/thresholds/config/default.json"
THRESHOLD_CHANGED=false
THRESHOLD_PROCESS='^/opt/analytic/datareader/node/bin/node[[:space:]]+/opt/analytic/datareader/thresholds/thresholdService\.js([[:space:]]|$)'
DEFAULT_TRAP_PORT=162

# Use the same configuration file as EMS_ELK_Integration_3.9.3.sh.
resolve_threshold_config() {
    if [[ ! -f "$THRESHOLD_CONF" ]]; then
        echo "ERROR: $THRESHOLD_CONF does not exist. No changes made."
        return 2
    fi
    THRESHOLD_CONF=$(readlink -f "$THRESHOLD_CONF") || return 2
    echo "Threshold configuration: $THRESHOLD_CONF"
}

# Status: 0 = configured, 1 = factory defaults, 3 = partial, 2 = error.
# Write: 0 = unchanged, 10 = updated, 2 = error.
threshold_config() {
    python3 - "$THRESHOLD_CONF" "$1" "${2:-}" "${3:-}" <<'PYTHON'
import datetime, ipaddress, json, os, re, shutil, sys, tempfile

path, mode, host, port = sys.argv[1:]

def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError('Duplicate JSON key: ' + key)
        result[key] = value
    return result

def valid_ip(value):
    try:
        return isinstance(value, str) and str(ipaddress.IPv4Address(value)) == value
    except ValueError:
        return False

def valid_port(value):
    return type(value) is int and 1 <= value <= 65535

try:
    with open(path, encoding='utf-8', newline='') as f:
        original = f.read()
    config = json.loads(original, object_pairs_hook=unique)
    t = config['thresholdService']
    snmp = t['snmp']
    values = [t['snmpEnable'], snmp['cshost'], snmp['trapPort']]
    checks = [values[0] is True, valid_ip(values[1]), valid_port(values[2])]
    defaults = values[0] is False and values[1] == 'CSHOST' and type(values[2]) is int and values[2] == 11662
    configured = all(checks)
    if mode == 'check':
        for key, value, ok in zip(('snmpEnable', 'cshost', 'trapPort'), values, checks):
            print('{}: {} [{}]'.format(key, json.dumps(value), 'PASS' if ok else 'FAIL'))
        if configured:
            print('SNMP integration configuration is already in place.')
            sys.exit(0)
        if defaults:
            print('SNMP integration is not configured (factory defaults).')
            sys.exit(1)
        print('SNMP integration is incomplete or disabled with non-default settings.')
        sys.exit(3)
    if mode == 'get':
        if not configured:
            raise ValueError('SNMP is not fully configured')
        print('{} {}'.format(values[1], values[2]))
        sys.exit(0)
    if mode == 'revert':
        target = [False, 'CSHOST', 11662]
    elif mode == 'add':
        if not valid_ip(host) or not valid_port(int(port)):
            raise ValueError('Invalid trap-manager IPv4 address or port')
        target = [True, host, int(port)]
    else:
        raise ValueError('Unknown operation')
    updated = original
    # Preserve the original document's formatting, replacing only value tokens.
    for key, value in zip(('snmpEnable', 'cshost', 'trapPort'), target):
        pattern = r'("' + key + r'"\s*:\s*)(?:"(?:[^"\\]|\\.)*"|true|false|null|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)'
        updated, count = re.subn(pattern, lambda m: m.group(1) + json.dumps(value), updated)
        if count != 1:
            raise ValueError('Expected exactly one occurrence of ' + key)
    t['snmpEnable'], snmp['cshost'], snmp['trapPort'] = target
    if json.loads(updated, object_pairs_hook=unique) != config:
        raise ValueError('Unexpected JSON changes; refusing to write')
    if updated == original:
        print('SNMP configuration already matches requested values.')
        sys.exit(0)

    st = os.stat(path)
    backup = path + '.bak.' + datetime.datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    # Backup may contain other integration credentials; restrict access.
    with open(backup, 'xb') as f:
        f.write(original.encode('utf-8'))
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, 'w', encoding='utf-8', newline='') as f:
            f.write(updated)
            f.flush()
            os.fsync(f.fileno())
        os.chown(tmp, st.st_uid, st.st_gid)
        shutil.copystat(path, tmp)
        with open(path, encoding='utf-8', newline='') as f:
            if f.read() != original:
                raise ValueError('Configuration changed concurrently; refusing to overwrite')
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)
    print('Backup: ' + backup)
    print('SNMP configuration updated successfully.')
    sys.exit(10)
except Exception as e:
    print('ERROR: {}'.format(e), file=sys.stderr)
    sys.exit(2)
PYTHON
}

valid_ipv4() {
    python3 -c 'import ipaddress,sys; sys.exit(0 if str(ipaddress.IPv4Address(sys.argv[1])) == sys.argv[1] else 1)' "$1" 2>/dev/null
}

prompt_ip() {
    local value
    while true; do
        read -rp "Enter SNMP trap manager IPv4 address (mandatory): " value || return 1
        if valid_ipv4 "$value"; then
            SNMP_IP="$value"
            return 0
        fi
        echo "ERROR: Enter a valid IPv4 address."
    done
}

prompt_port() {
    local value default="$1"
    while true; do
        read -rp "Enter SNMP trap destination port [$default]: " value || return 1
        value=${value:-$default}
        if [[ "$value" =~ ^[0-9]{1,5}$ ]] && (( 10#$value >= 1 && 10#$value <= 65535 )); then
            SNMP_PORT=$((10#$value))
            return 0
        fi
        echo "ERROR: Enter a port between 1 and 65535."
    done
}

# Yes/no prompt: EOF cancels, invalid input is rejected.
ask_yes_no() {
    local answer
    while true; do
        read -rp "$1 [y/N]: " answer || return 2
        case "$answer" in
            y|Y|yes|YES|Yes) return 0 ;;
            n|N|no|NO|No|"") return 1 ;;
            *) echo "Please enter y or n." ;;
        esac
    done
}

Check_SNMP_Integration() {
    echo
    echo "Checking SNMP integration configuration..."
    threshold_config check
}

# Confirm the supervisor is available before modifying the configuration.
threshold_apply() {
    local rc=0
    THRESHOLD_CHANGED=false
    if ! systemctl is-active --quiet thresholds; then
        echo "ERROR: thresholds.service is not active. No changes made."
        return 2
    fi
    threshold_worker >/dev/null || return 2
    threshold_config "$@" || rc=$?
    case "$rc" in
        0) return 0 ;;
        10) THRESHOLD_CHANGED=true; return 0 ;;
        *) return 2 ;;
    esac
}

verify_and_reload() {
    snmp_threshold_service_reload || return 2
    local rc=0
    Check_SNMP_Integration || rc=$?
    if [[ "$rc" == "$1" ]]; then
        echo "SNMP operation completed successfully."
        return 0
    fi
    echo "ERROR: Final SNMP configuration verification failed."
    return 2
}

Add_SNMP_Integration() {
    local rc=0 SNMP_IP SNMP_PORT
    Check_SNMP_Integration || rc=$?
    case "$rc" in
        0)
            echo "SNMP integration already configured."
            change_snmp_settings
            return $? ;;
        1|3) ;;
        *) echo "ERROR: Cannot verify configuration. No changes made."; return 2 ;;
    esac
    prompt_ip || return 1
    prompt_port "$DEFAULT_TRAP_PORT" || return 1
    threshold_apply add "$SNMP_IP" "$SNMP_PORT" || return 2
    verify_and_reload 0
}

Rmv_SNMP_Integration() {
    local rc=0
    Check_SNMP_Integration || rc=$?
    case "$rc" in
        1) echo "SNMP integration already removed. No changes made."; return 0 ;;
        0|3) ;;
        *) echo "ERROR: Cannot verify configuration. No changes made."; return 2 ;;
    esac
    threshold_apply revert || return 2
    verify_and_reload 1
}

Change_SNMP_Integration() {
    local rc=0
    Check_SNMP_Integration || rc=$?
    case "$rc" in
        0) change_snmp_settings ;;
        1|3) echo "SNMP integration is not fully configured. No changes made. Use option 2 first."; return 0 ;;
        *) echo "ERROR: Cannot verify configuration. No changes made."; return 2 ;;
    esac
}

change_snmp_settings() {
    local values current_ip current_port SNMP_IP SNMP_PORT rc=0
    values=$(threshold_config get) || return 2
    read -r current_ip current_port <<< "$values"
    SNMP_IP="$current_ip"
    SNMP_PORT="$current_port"

    echo "Current trap manager IP: $current_ip"
    echo "Current trap destination port: $current_port"
    ask_yes_no "Do you want to change the SNMP trap manager IP?" || rc=$?
    case "$rc" in
        0) prompt_ip || return 1 ;;
        1) ;;
        *) echo "Input cancelled. No changes made."; return 1 ;;
    esac
    rc=0
    ask_yes_no "Do you want to change the SNMP trap destination port?" || rc=$?
    case "$rc" in
        0) prompt_port "$current_port" || return 1 ;;
        1) ;;
        *) echo "Input cancelled. No changes made."; return 1 ;;
    esac
    if [[ "$SNMP_IP" == "$current_ip" && "$SNMP_PORT" == "$current_port" ]]; then
        echo "SNMP configuration unchanged. No changes made."
        return 0
    fi
    threshold_apply add "$SNMP_IP" "$SNMP_PORT" || return 2
    verify_and_reload 0
}

# Identify exactly one threshold worker and confirm its supervisor is an ancestor.
threshold_worker() {
    local -a pids
    local pid parent args depth=0
    mapfile -t pids < <(pgrep -f "$THRESHOLD_PROCESS")
    if (( ${#pids[@]} != 1 )); then
        echo "ERROR: Expected exactly one threshold worker; found ${#pids[@]}." >&2
        return 1
    fi
    pid=${pids[0]}
    parent=$pid
    while (( parent > 1 && depth < 32 )); do
        parent=$(ps -o ppid= -p "$parent" | tr -d '[:space:]')
        [[ "$parent" =~ ^[0-9]+$ ]] || return 1
        args=$(ps -o args= -p "$parent") || return 1
        if [[ "$args" =~ (^|[[:space:]/])runthresholds([[:space:]]|$) ]]; then
            printf '%s %s\n' "$pid" "$parent"
            return 0
        fi
        ((depth+=1))
    done
    echo "ERROR: Cannot verify runthresholds supervisor; no process will be terminated." >&2
    return 1
}

snmp_threshold_service_reload() {
    local worker old_pid supervisor new_worker new_pid new_supervisor elapsed
    if [[ "$THRESHOLD_CHANGED" != true ]]; then
        echo "Threshold configuration unchanged; worker reload skipped."
        return 0
    fi
    echo "Reloading threshold worker without restarting thresholds.service..."
    python3 -m json.tool "$THRESHOLD_CONF" >/dev/null || return 2
    systemctl is-active --quiet thresholds || {
        echo "ERROR: thresholds.service is not active; reload aborted."
        return 2
    }
    worker=$(threshold_worker) || return 2
    read -r old_pid supervisor <<< "$worker"
    echo "Current threshold PID: $old_pid; supervisor PID: $supervisor"
    # Recheck identity immediately before signalling the worker.
    [[ "$(threshold_worker)" == "$worker" ]] || return 2
    kill -TERM "$old_pid" || return 2
    for ((elapsed=1; elapsed<=30; elapsed++)); do
        sleep 1
        if ! kill -0 "$supervisor" 2>/dev/null; then
            echo "ERROR: runthresholds supervisor exited."
            return 2
        fi
        new_worker=$(threshold_worker 2>/dev/null) || continue
        read -r new_pid new_supervisor <<< "$new_worker"
        if [[ "$new_pid" != "$old_pid" && "$new_supervisor" == "$supervisor" ]] &&
           ! kill -0 "$old_pid" 2>/dev/null && systemctl is-active --quiet thresholds; then
            sleep 2
            if [[ "$(threshold_worker 2>/dev/null)" == "$new_worker" ]] && systemctl is-active --quiet thresholds; then
                echo "PASS: Threshold worker relaunched successfully (old PID: $old_pid, new PID: $new_pid)."
                return 0
            fi
        fi
    done
    echo "ERROR: Threshold worker relaunch not verified within the polling window."
    echo "Configuration was saved, but runtime reload was not verified. Investigate thresholds.service and /var/log/analytic/thresholds.log before retrying."
    return 2
}

basic_data()

{ 
    {
        echo
        echo "SNMP Analytics Integration"
        echo "-------------------------------------"
        echo "Date: $CURRENT_TIMESTAMP"
        echo "Hostname: $HOST_NAME"
        echo "VM MGMT IP: $IP_VM"
        echo "INTERFACE NAME: $iface"
        echo "----------------------------------------------------------"

        # Hardware platform information
        dmidecode -s system-manufacturer | sed 's/^/Manufacturer: /'
        dmidecode -s system-product-name | sed 's/^/Product Name: /'

        # CPU information
        LC_ALL=C lscpu | grep -E '^(CPU\(s\)|Architecture|Vendor ID|Model name):'

        # Total installed physical memory
        dmidecode -t memory | awk '
        /^[[:space:]]*Size:/ {
            if ($2 ~ /^[0-9]+([.][0-9]+)?$/) {
                if ($3 == "MB") total_mb += $2
                else if ($3 == "GB") total_mb += $2 * 1024
                else if ($3 == "TB") total_mb += $2 * 1024 * 1024
            }
        }
        END {
            printf "Total Installed Memory: %.2f GB\n", total_mb / 1024
        }'

        echo "---------------------------------------------------------------"

        # Operating system and kernel version
        grep -E '^(NAME|VERSION)=' /etc/os-release
        echo "Kernel version: $(uname -r)"

        echo "----------------------------------------------------------------"

        # Java version
        if command -v java >/dev/null 2>&1; then
            java -version 2>&1 | head -n 1
        else
            echo "Java version: Not installed or not in PATH"
        fi

        echo "---------------------------------------------------------------"
        echo

    } >> "$LOG_FILE"


}




main() {
    local choice RESULT=0
    if (( EUID != 0 )); then
        echo "ERROR: Run this script as root."
        return 1
    fi
    if ! command -v python3 >/dev/null 2>&1; then
        echo "ERROR: Python 3 is required."
        return 2
    fi
    basic_data
    echo "=================================================="
    echo "SNMP Analytics Integration"
    echo "=================================================="
    echo "1. Check if SNMP configuration is already in place"
    echo "2. Add SNMP configuration"
    echo "3. Remove SNMP configuration"
    echo "4. Change SNMP configuration"
    echo "5. Exit"
    echo
    read -rp "Enter your choice [1-5]: " choice || return 1
    case "$choice" in
        5) echo "Exiting..."; return 0 ;;
        1|2|3|4) resolve_threshold_config || return 2 ;;
        *) echo "Invalid option. Please choose 1 through 5."; return 1 ;;
    esac

    case "$choice" in
        1)
            Check_SNMP_Integration || RESULT=$?
            # Partial configuration is a check failure, not a write failure.
            if [[ "$RESULT" == 3 ]]; then RESULT=1; fi
            ;;
        2) Add_SNMP_Integration || RESULT=$? ;;
        3) Rmv_SNMP_Integration || RESULT=$? ;;
        4) Change_SNMP_Integration || RESULT=$? ;;
    esac
    return "$RESULT"
}

main
RESULT=$?
echo
echo "---------------------------------------------------------------------------------------"
echo "Log File: $LOG_FILE"
echo "Script exit code: $RESULT"
exit "$RESULT"
