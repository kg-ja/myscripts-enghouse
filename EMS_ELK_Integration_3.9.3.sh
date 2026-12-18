#!/bin/bash

###############################################################################
# EMS_ELK_Integration_3.9.3.sh
#
# Purpose:
#   Validate Kibana service, recover if failed, then enforce basePath config
#   required for EMS integration.
###############################################################################

CURRENT_TIMESTAMP=$(date)
HOST_NAME=$(hostname)

DATE=$(date '+%Y-%m-%d %H:%M:%S')

theSerial=$(dmidecode -t system | grep Serial | awk '{print $3}')
iface=$(ip -o link show | awk -F': ' '$1==2 {print $2}')
IP_VM=$(ip addr show $iface | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)


clear

clear


LOG_FILE="/tmp/ems_elk_integration_3.9.3-$HOST_NAME-$IP_VM-$(date +"%Y_%m_%d_%I_%M_%p").txt"
KIBANA_SERVICE="kibana"
KIBANA_CONF="/etc/kibana/kibana.yml"
BASE_PATH='server.basePath: "/analytic"'
REWRITE_PATH='server.rewriteBasePath: true'

THRESHOLD_CONF="/opt/analytic/datareader/thresholds/config/default.json"
THRESHOLD_CHANGED=false
THRESHOLD_PROCESS='^/opt/analytic/datareader/node/bin/node[[:space:]]+/opt/analytic/datareader/thresholds/thresholdService\.js([[:space:]]|$)' 

exec > >(tee -a "$LOG_FILE") 2>&1



# Validate an IPv4 address without accepting hostnames or empty input.
valid_ipv4() {
    local ip="$1" octet
    local -a octets
    [[ "$ip" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || return 1
    IFS=. read -r -a octets <<< "$ip"
    for octet in "${octets[@]}"; do
        (( 10#$octet <= 255 )) || return 1
    done
}

# Edit only the requested JSON values, preserving other bytes.
threshold_config() {
    python3 - "$THRESHOLD_CONF" "$1" "${2:-}" <<'PYTHON'
import json, re, sys, os, shutil, tempfile, datetime, ipaddress
path, mode, ip = sys.argv[1:]
try:
    with open(path, encoding='utf-8', newline='') as f:
        original = f.read()
    config = json.loads(original)
    t = config['thresholdService']
    values = [t['interval'], t['emsEnable'], t['ems']['bnhost']]
    if mode in ('check', 'get', 'change'):
        host = values[2]
        valid = False
        if isinstance(host, str) and host.startswith('https://') and host.endswith(':8443'):
            try:
                ipaddress.IPv4Address(host[8:-5])
                valid = True
            except ValueError:
                pass
        checks = [values[0] == '30s', values[1] is True, valid]
        if mode == 'check':
            for key, value, ok in zip(('interval', 'emsEnable', 'bnhost'), values, checks):
                print('{}: {} [{}]'.format(key, json.dumps(value), 'PASS' if ok else 'FAIL'))
            sys.exit(0 if all(checks) else 1)
        if not all(checks):
            raise ValueError('EMS integration is not fully configured')
        if mode == 'get':
            print(host[8:-5])
            sys.exit(0)
        if str(ipaddress.IPv4Address(ip)) != ip:
            raise ValueError('Invalid EMS IPv4 address')
    if mode == 'change':
        keys = ('bnhost',)
        target = ['https://{}:8443'.format(ip)]
    elif mode in ('add', 'revert'):
        keys = ('interval', 'emsEnable', 'bnhost')
        target = ['30s', True, 'https://{}:8443'.format(ip)] if mode == 'add' else ['1s', False, 'https://BNHOST:8443']
    else:
        raise ValueError('Unknown threshold configuration operation')
    updated = original
    for key, value in zip(keys, target):
        pattern = r'("' + key + r'"\s*:\s*)(?:"(?:[^"\\]|\\.)*"|true|false)'
        updated, count = re.subn(pattern, lambda m: m.group(1) + json.dumps(value), updated)
        if count != 1:
            raise ValueError('Expected exactly one occurrence of ' + key)
    if mode == 'change':
        t['ems']['bnhost'] = target[0]
    else:
        t['interval'], t['emsEnable'], t['ems']['bnhost'] = target
    if json.loads(updated) != config:
        raise ValueError('Unexpected JSON changes; refusing to write')
    if updated == original:
        print('Threshold configuration already matches requested values.')
        sys.exit(0)
    backup = path + '.bak.' + datetime.datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    shutil.copy2(path, backup)
    st = os.stat(path)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, 'w', encoding='utf-8', newline='') as f:
            f.write(updated)
        os.chown(tmp, st.st_uid, st.st_gid)
        shutil.copystat(path, tmp)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)
    print('Backup: ' + backup)
    print('Threshold configuration updated successfully.')
    sys.exit(10)
except Exception as e:
    print('ERROR: {}'.format(e), file=sys.stderr)
    sys.exit(2)
PYTHON
}

kibana_default_threshold_change() {
    local BN_EMS_IP
    while true; do
        read -rp "Enter BN-EMS IPv4 address (mandatory): " BN_EMS_IP || return 1
        if valid_ipv4 "$BN_EMS_IP" && python3 -c 'import ipaddress,sys; ipaddress.IPv4Address(sys.argv[1])' "$BN_EMS_IP" 2>/dev/null; then
            break
        fi
        echo "ERROR: Enter a valid IPv4 address."
    done
    threshold_apply add "$BN_EMS_IP"
}

kibana_default_threshold_revert() {
    threshold_apply revert
}

# Exit code 10 from the JSON editor means a file was actually changed.
threshold_apply() {
    local rc=0
    THRESHOLD_CHANGED=false
    threshold_config "$@" || rc=$?
    case "$rc" in
        0) return 0 ;;
        10) THRESHOLD_CHANGED=true; return 0 ;;
        *) return "$rc" ;;
    esac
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

kibana_threshold_service_reload() {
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
    echo "Configuration was saved. Investigate thresholds.service and /var/log/analytic/thresholds.log before retrying."
    return 2
}

Check_EMS_Integration() {
    clear
    basic_data
    local result=0
    echo "Checking Kibana configuration..."
    for entry in "$BASE_PATH" "$REWRITE_PATH"; do
        if grep -Fxq "$entry" "$KIBANA_CONF"; then
            echo "PASS: $entry"
        else
            echo "FAIL: $entry"
            result=1
        fi
    done
    echo "Checking threshold configuration..."
    threshold_config check || result=1
    if (( result == 0 )); then
	    echo
        echo "EMS integration configuration is already in place."
    else
	    echo
        echo "EMS integration configuration is incomplete or not in place."
    fi
    return "$result"
}

Add_EMS_Integration() {
    # Check if EMS integration is already configured.
    if Check_EMS_Integration; then
        echo
        echo "EMS integration is already configured. No changes made."
        return 0
    fi

    kibana_verify
    basic_data
    kibana_service_state
    kibana_default_threshold_change || return 2
    kibana_threshold_service_reload || return 2
    kibana_ems_enforce
    Check_EMS_Integration
}

Rmv_EMS_Integration() {
    # Check integration before making changes or recovering services.
    if ! Check_EMS_Integration; then
	    echo
        echo "EMS integration is not fully in place. No changes made."
        return 0
    fi

    kibana_verify
    basic_data
    kibana_service_state
    kibana_default_threshold_revert || return 2
    kibana_threshold_service_reload || return 2
    kibana_rmv_lines
}


Change_EMS_Integration() {
    local current_ip new_ip answer verified_ip

    # Check all existing EMS integration settings before prompting.
    if ! Check_EMS_Integration; then
        echo
        echo "EMS integration is not fully in place. No changes made. Use option 2 first."
        return 0
    fi

    current_ip=$(threshold_config get) || return 2
    echo
    echo "Current BN-EMS IPv4 address: $current_ip"

    while true; do
        if ! read -rp "Do you want to change the BN-EMS IP address? [y/N]: " answer; then
            echo "Input cancelled. No changes made."
            return 1
        fi
        case "$answer" in
            y|Y|yes|Yes|YES) break ;;
            n|N|no|No|NO|"")
                echo "EMS IP configuration unchanged. No changes made."
                return 0 ;;
            *) echo "Please enter y or n." ;;
        esac
    done

    while true; do
        if ! read -rp "Enter new BN-EMS IPv4 address (mandatory): " new_ip; then
            echo "Input cancelled. No changes made."
            return 1
        fi
        if valid_ipv4 "$new_ip" &&
           python3 -c 'import ipaddress,sys; sys.exit(0 if str(ipaddress.IPv4Address(sys.argv[1])) == sys.argv[1] else 1)' "$new_ip" 2>/dev/null; then
            break
        fi
        echo "ERROR: Enter a valid IPv4 address."
    done

    if [[ "$new_ip" == "$current_ip" ]]; then
        echo "The new EMS IP address is the same as the current address. No changes made."
        return 0
    fi

    # Ensure the targeted worker can be reloaded before changing the JSON.
    if ! systemctl is-active --quiet thresholds; then
        echo "ERROR: thresholds.service is not active. No changes made."
        return 2
    fi
    threshold_worker >/dev/null || return 2

    # Modify only ems.bnhost. The existing add/remove modes are unchanged.
    threshold_apply change "$new_ip" || return 2
    kibana_threshold_service_reload || return 2

    verified_ip=$(threshold_config get) || return 2
    if [[ "$verified_ip" != "$new_ip" ]]; then
        echo "ERROR: Final EMS IP verification failed."
        return 2
    fi
    echo
    echo "EMS IP configuration updated successfully."
    echo "Previous BN-EMS IP: $current_ip"
    echo "New BN-EMS IP: $verified_ip"
    echo "bnhost: https://$verified_ip:8443"
    return 0
}


basic_data()

{ 
    clear
    {
        echo
        echo "EMS ELK Integration 3.9.3"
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



kibana_verify() {

###############################################################################
# 1. Verify Kibana service exists
###############################################################################

echo "Validating Kibana service presence..."

if ! systemctl list-unit-files | grep -q "^${KIBANA_SERVICE}.service"; then
    echo "ERROR: Kibana service is not installed on this server."
    exit 1
fi

###############################################################################
# 2. Validate kibana.yml
###############################################################################

echo "Validating Kibana configuration file..."

if [[ ! -f "$KIBANA_CONF" ]]; then
    echo "ERROR: $KIBANA_CONF does not exist. Cannot proceed."
    exit 2
fi


}


kibana_service_state()
{

###############################################################################
# 3. Evaluate Kibana service state
###############################################################################

echo "Checking Kibana service status..."
STATUS_OUTPUT=$(systemctl status kibana 2>&1)

if echo "$STATUS_OUTPUT" | grep -q "Active: failed"; then
    echo "Kibana service is in FAILED state. Initiating recovery."

    echo "Locating Kibana processes..."
    PIDS=$(pgrep -f "/usr/share/kibana" | xargs)

    if [[ -n "$PIDS" ]]; then
        echo "Kibana PIDs found: $PIDS"
        echo "Force-terminating Kibana processes..."
        pkill -9 -f "/usr/share/kibana"
        sleep 5
    else
        echo "No running Kibana processes detected."
    fi

    echo "Restarting Kibana service..."
    systemctl restart kibana
    sleep 10

    if systemctl is-active --quiet kibana; then
        echo "Kibana service recovered successfully."
    else
        echo "ERROR: Kibana failed to recover after restart."
        systemctl status kibana
        exit 2
    fi
else
    echo "Kibana service is not in failed state."
    systemctl status kibana | grep Active
fi

}

kibana_rmv_lines()

{
###############################################################################
# Check each line individually
###############################################################################

FOUND_BASEPATH=false
FOUND_REWRITE=false

grep -Fxq "$BASE_PATH" "$KIBANA_CONF" && FOUND_BASEPATH=true
grep -Fxq "$REWRITE_PATH" "$KIBANA_CONF" && FOUND_REWRITE=true

if [[ "$FOUND_BASEPATH" != true ]]; then
    echo "ERROR: Missing line: $BASE_PATH" 
fi

if [[ "$FOUND_REWRITE" != true ]]; then
    echo "ERROR: Missing line: $REWRITE_PATH" 
fi

###############################################################################
# Both lines are present — remove them
###############################################################################

echo "Removing any matching integration lines."
echo "Removing EMS basePath configuration..."

sed -i "\|^${BASE_PATH}$|d" "$KIBANA_CONF"
sed -i "\|^${REWRITE_PATH}$|d" "$KIBANA_CONF"

echo "The following entries were removed:"
echo "  - $BASE_PATH"
echo "  - $REWRITE_PATH"


###############################################################################
# 5. Restart Kibana to apply config
###############################################################################

echo "Restarting Kibana to apply new configuration..."
systemctl restart kibana
sleep 10

if systemctl is-active --quiet kibana; then
    echo "Kibana restarted successfully with EMS configuration."
else
    echo "ERROR: Kibana failed to start after configuration update."
    systemctl status kibana
    exit 4
fi

echo "EMS ELK Integration configuration successfully removed."

}


kibana_ems_enforce() {

###############################################################################
# 4. Enforce EMS basePath configuration
###############################################################################

echo "Applying EMS basePath configuration..."

if ! grep -q "^server.basePath:" "$KIBANA_CONF"; then
    echo "$BASE_PATH" >> "$KIBANA_CONF"
    echo "Added: $BASE_PATH"
else
    echo "server.basePath already present."
fi

if ! grep -q "^server.rewriteBasePath:" "$KIBANA_CONF"; then
    echo "$REWRITE_PATH" >> "$KIBANA_CONF"
    echo "Added: $REWRITE_PATH"
else
    echo "server.rewriteBasePath already present."
fi

###############################################################################
# 5. Restart Kibana to apply config
###############################################################################

echo "Restarting Kibana to apply new configuration..."
systemctl restart kibana
sleep 10

if systemctl is-active --quiet kibana; then
    echo "Kibana restarted successfully with EMS configuration."
else
    echo "ERROR: Kibana failed to start after configuration update."
    systemctl status kibana
    exit 4
fi

echo "Kibana basePath configuration applied."

}



# MAIN



echo " Welcome to Analytics EMS Integration "
    echo " Please choose from options below"
    echo ""
	echo "1. Check if configuration is already in place for Analytics to be accessed via SBC_EMS"
    echo "2. Configure Analytics to be accessed via SBC_EMS"
    echo "3. Remove Configuration from Analytics for SBC_EMS Integration "    
    echo "4. Change EMS IP configuration"
    echo "5. Exit"
    echo ""

if ! read -rp "Enter your choice [1-5]: " choice; then
    echo "ERROR: Unable to read menu choice."
    RESULT=1
else
    case "$choice" in
        1) Check_EMS_Integration ;;
        2) Add_EMS_Integration ;;
        3) Rmv_EMS_Integration ;;
        4) Change_EMS_Integration ;;
        5) echo "Exiting..." ;;
        *) echo "Invalid option. Please choose a number between 1 and 5."; false ;;
    esac
    RESULT=$?
fi

echo "This script has completed........" 
echo 
echo 
echo "---------------------------------------------------------------------------------------"
echo "Log File  : $LOG_FILE" 
echo "==============================================" 

echo "Script exit code: $RESULT"
exit "$RESULT"
