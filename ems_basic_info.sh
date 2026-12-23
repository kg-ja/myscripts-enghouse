#!/bin/bash

clear

clear
export LC_ALL=C
umask 077

CURRENT_TIMESTAMP=$(date)
HOST_NAME=$(hostname)
EMSIP=$(cat /var/adm/ems/ems_ip)
theSerial=$(dmidecode -t system | grep Serial | awk '{print $3}')
EMSROLE=$(cat /var/adm/ems/server_role)

IP_VM=$(ip addr show eth0 2>/dev/null | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)
IP_HW=$(ip addr show eno1 2>/dev/null | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)

manufacturer=$(dmidecode -s system-manufacturer 2>/dev/null)
product_name=$(dmidecode -s system-product-name 2>/dev/null)

couchbase_version=$(/opt/couchbase/bin/couchbase-server --version 2>/dev/null | awk '{print $3, $4}')



java_version=$(java -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')

kernel_version=$(uname -r)

# Operating system name and version
bnems_osversion=$(source /etc/os-release && echo "$NAME $VERSION_ID" | tr -d ' ')

# Software version of ems extracted
bnemssoftware=$(readlink /opt/ems/runems 2>/dev/null | awk -F/ '{print $4 "-" $5}')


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
IP_VM="${IP_VM:-NA}"
IP_HW="${IP_HW:-NA}"

bnems_osversion="${bnems_osversion:-NA}"
bnemssoftware="${bnemssoftware:-NA}"
cpu="${cpu:-NA}"
memory="${memory:-NA}"
java_version="${java_version:-NA}"
kernel_version="${kernel_version:-NA}"
manufacturer="${manufacturer:-NA}"
product_name="${product_name:-NA}"
couchbase_version="${couchbase_version:-NA}"


LOG_FILE=/tmp/$HOST_NAME-$EMSROLE-$theSerial-$IP_VM-$IP_HW-$bnemssoftware-$bnems_osversion-$(date +"%Y_%m_%d_%I_%M_%p").txt



# Preserve terminal output for progress messages, then log stdout and stderr.
exec 3>&1
exec >> "$LOG_FILE" 2>&1

system_information()
{
echo "============================================================"
echo "                  EMS SYSTEM INFORMATION"
echo "============================================================"
echo "Date                 : $CURRENT_TIMESTAMP"
echo "Hostname             : $HOST_NAME"
echo "VM Management IP     : $IP_VM"
echo "HW Management IP     : $IP_HW"
echo "Serial Number        : ${theSerial:-NA}"
echo "EMS Role             : ${EMSROLE:-NA}"
echo "Software version     : $bnemssoftware"
echo "Operating System     : $bnems_osversion"
echo "CPU Count            : $cpu"
echo "Installed Memory     : $memory"
echo "Manufacturer         : $manufacturer"
echo "Product Name         : $product_name"
echo "Couchbase Version    : $couchbase_version"
echo "Kernel Version       : $kernel_version"
echo "Java Version         : $java_version"
echo "============================================================"
}

hardware_platform()
{

echo "1.HARDWARE BASIC INFO"
echo
echo "---------------------------------------------------------------------------------------"
echo "HW/VM -SBC-License-Platform-Details"
dmidecode -t system | grep Manufacturer
dmidecode -t system | grep Product
dmidecode -t system | grep Serial
dmidecode -t system | grep UUID
echo "---------------------------------------------------------------------------------------"
cat /opt/ems/release_info
echo "---------------------------------------------------------------------------------------"

echo

}

hardware_plat_details()

{
echo

echo "2.HARDWARE-PLATFORM-INFORMATION"
echo "---------------------------------------------------------------------------------------"

echo "***CPU-INFO***"
lscpu

echo "======================================================================================="
echo "***MEMORY-PRINTOUT***"
#echo
#echo
#echo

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
echo "---------------------------------------------------------------------------------------"
free -h
echo "---------------------------------------------------------------------------------------"

}

hardware_os()

{
echo
echo "3.SOFTWARE OS KERNEL DETAILS"
ls -ltrh /opt/ems
echo "---------------------------------------------------------------------------------------"

echo "***OS-RELEASE***"
echo "/etc/redhat-release"
cat /etc/redhat-release
echo "---------------------------------------------------------------------------------------"
echo "/etc/os-release"
cat /etc/os-release
echo "---------------------------------------------------------------------------------------"
echo "/etc/centos-release"
[[ ! -r /etc/centos-release ]] || cat /etc/centos-release
echo "======================================================================================="

echo "***KERNEL-VERSION ACTIVE***"
uname -r
echo "---------------------------------------------------------------------------------------"
echo "***LIST-ALL-KERNEL-VERSIONS***"
ls -l /boot/vmlinuz*
echo "======================================================================================="

echo "***KEXEC-VERSION***"
rpm -qa | grep kexec
echo "---------------------------------------------------------------------------------------"
}

cpu_memory_details()

{
echo
echo "4.CPU MEMORY DETAILS"

echo "======================================================================================="
echo "***MEMORY-PRINTOUT***"
top -b -n 1 -o %MEM | head -n 16
echo "======================================================================================="

echo "***CPU-PRINTOUT***"
top -b -n 1 -o %CPU | head -n 16
echo "---------------------------------------------------------------------------------------"
[[ ! -r /proc/kbnet/cpu_usage ]] || cat /proc/kbnet/cpu_usage
echo "======================================================================================="

echo "======================================================================================="
echo "***SYSTEM-UPTIME-INFO***"
uptime
echo "---------------------------------------------------------------------------------------"
echo "***Time Of Last System Boot***"
who -b
echo "======================================================================================="

echo "***System Reboots***"
last -n 10 reboot
echo "======================================================================================="

}

timedate_info ()
{
echo
echo "5.TIME SYNCHRONIZATION"
echo "======================================================================================="
echo "***TIME-SYNC***"
echo
timedatectl status
echo
echo "---------------------------------------------------------------------------------------"
cat /etc/chrony.conf
echo "---------------------------------------------------------------------------------------"

echo "***TIME-SOURCES-TRACKING***"
echo
chronyc sources
echo "---------------------------------------------------------------------------------------"
chronyc tracking
echo "---------------------------------------------------------------------------------------"
chronyc ntpdata
echo "======================================================================================="
}

host_dns_info()

{
echo
echo "6.HOST DNS INFO"
echo "***HOST-INFO***"
cat /etc/hostname
echo "---------------------------------------------------------------------------------------"
cat /etc/hosts
echo "======================================================================================="

echo "***DNS-INFO***"
cat /etc/resolv.conf
echo "======================================================================================="
}

storage_info ()

{
echo
echo "7.STORAGE INFO"
echo "***Full summary of available and used disk space usage of the file system***"
df -h
echo "---------------------------------------------------------------------------------------"

lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT

echo "======================================================================================="
du -xsh /var/
echo "---------------------------------------------------------------------------------------"
du -xsh /var/crash/
echo "---------------------------------------------------------------------------------------"
du -sh /data/
echo "---------------------------------------------------------------------------------------"

du -xh / --max-depth=1 | sort -rh | head -20

echo "======================================================================================="

}

ems_details ()
{
echo
echo "======================================================================================="
echo "8.EMS DETAILS"
echo

echo "***CHECK NALPEEIRON DNS RESOLUTION***"
echo
echo "---------------------------------------------------------------------------------------"
ping -c 3 -W 2 dialogic.nalpeiron.com
echo "---------------------------------------------------------------------------------------"
echo
timeout 10 getent hosts dialogic.nalpeiron.com
echo
echo "---------------------------------------------------------------------------------------"
echo

if timeout 5 bash -c "</dev/tcp/dialogic.nalpeiron.com/80" &>/dev/null; then
    echo "dialogic.nalpeiron.com port 80 is reachable"
else
    echo "dialogic.nalpeiron.com port 80 is not reachable"

fi
echo "---------------------------------------------------------------------------------------"
echo

echo "---------------------------------------------------------------------------------------"
echo "***CRONTAB-ENTRIES***"
echo "---------------------------------------------------------------------------------------"
crontab -l
echo "---------------------------------------------------------------------------------------"

echo "---------------------------------------------------------------------------------------"

echo "***SOFTWARE-INFORMATION***"

echo "---------------------------------------------------------------------------------------"
ls -ltrh /data/software
echo "---------------------------------------------------------------------------------------"
echo "***SYSTEM-UPGRADE-INFO***"
tail -n 50 /var/adm/ems/emshistory.log
echo "======================================================================================="

echo "***KERNEL-CORE-INFO***"
ls -ltrh /var/crash
echo "======================================================================================="

echo "***EMS-SERVICES-INFO***"
echo "---------------------------------------------------------------------------------------"
echo "***EMS***"
systemctl show ems -p LoadState -p ActiveState -p SubState
echo "---------------------------------------------------------------------------------------"
echo "***couchbase-server***"
systemctl show couchbase-server -p LoadState -p ActiveState -p SubState
echo "---------------------------------------------------------------------------------------"

echo "***EMS-FEATURES***"
echo "---------------------------------------------------------------------------------------"

cat /var/log/dlgcld/dlgcld*.log | grep  GetUdf | tail -50

echo "---------------------------------------------------------------------------------------"

echo "***EMS-LOG_SNIPPET***"
echo "---------------------------------------------------------------------------------------"

zgrep BNNSL  /archive/log/ems/*/ems.log* | tail -1

echo "---------------------------------------------------------------------------------------"

cat /archive/log/ems/ems.log | grep -i BNNSL | tail -1

echo "---------------------------------------------------------------------------------------"

cat /archive/log/ems/ems.log | grep -i tomcat | tail -20

echo "---------------------------------------------------------------------------------------"

grep -i "skipping" /archive/log/ems/ems.log | tail -10

echo "---------------------------------------------------------------------------------------"

grep -i "keepAlive" /archive/log/ems/ems.log | tail -10
echo "---------------------------------------------------------------------------------------"

grep -i "Keep Alive" /archive/log/ems/ems.log | tail -15

echo "---------------------------------------------------------------------------------------"

grep -i "KA counter" /archive/log/ems/ems.log | tail -10

echo "---------------------------------------------------------------------------------------"

grep -i "Corrupted" /archive/log/ems/ems.log  | tail -10

echo "======================================================================================="

echo "***EMS-MESSAGES-LOG_SNIPPET***"
echo "---------------------------------------------------------------------------------------"

grep -i "Drop" /var/log/messages | tail -10

grep -i "ERROR" /var/log/messages | tail -5

echo "======================================================================================="

echo "***EMS-REST-API-LOG_SNIPPET***"
echo "---------------------------------------------------------------------------------------"

tail -20 /archive/log/emsrestapi/emsrestapi.log

echo "======================================================================================="

echo "***EMS-FEATURE-LIST_SNIPPET***"
echo "---------------------------------------------------------------------------------------"

cat /archive/log/ems/ems.log | grep -i featureList  | head -1
echo "---------------------------------------------------------------------------------------"
cat /archive/log/ems/ems.log | grep -i featureList  | tail -1

echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="

echo "***SNMP-SETUP-SNIPPET***"
echo "---------------------------------------------------------------------------------------"
cat /etc/snmp/snmpd.conf | grep .1 | grep view | grep -v all | grep -v roview |grep -v rwview
echo "---------------------------------------------------------------------------------------"

awk '$1 == "com2sec" {$4="[REDACTED]"; print}' /etc/snmp/snmpd.conf
echo "---------------------------------------------------------------------------------------"
cat /etc/snmp/snmpd.conf | grep group
echo "======================================================================================="

echo "CURRENT SNMPv3 USERS"
echo "---------------------------------------------------------------------------------------"
echo "rouser\| rwuser count"
cat /etc/snmp/snmpd.conf | grep "rouser\| rwuser" | wc -l
echo "---------------------------------------------------------------------------------------"
echo " Specific Users: "
cat /etc/snmp/snmpd.conf | grep "rouser\| rwuser"
echo "======================================================================================="
echo
echo "usmUser  count"
cat /var/lib/net-snmp/snmpd.conf | grep -i usmUser | wc -l
echo "---------------------------------------------------------------------------------------"
echo "SNMPv3 key material omitted for security"
echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="
echo "***SNMP-SERVICES-INFO***"
echo "---------------------------------------------------------------------------------------"
echo "***SNMP-SERVICE***"

echo "---------------------------------------------------------------------------------------"
systemctl --no-pager status snmpd -n 5
echo "---------------------------------------------------------------------------------------"
echo "***EMS-USERS-INFO***"
echo "---------------------------------------------------------------------------------------"
echo "***Current-Logged-IN***"
who
echo "---------------------------------------------------------------------------------------"
cat /etc/passwd
echo "---------------------------------------------------------------------------------------"

echo "***EMS-SSH-CONFIG-SNIPPET***"
echo "---------------------------------------------------------------------------------------"
cat /etc/ssh/sshd_config | grep -i "PermitRootLogin\|PasswordAuthentication\|PubkeyAuthentication\|AuthorizedKeysFile"
echo "---------------------------------------------------------------------------------------"

}

network_details()
{
echo
echo "9.NETWORK DETAILS"
echo
echo "*NMCLI DEVICE STATUS"
nmcli device status
echo
echo "---------------------------------------------------------------------------------------"

echo
echo "*NMCLI CONNECTION"
nmcli connection
echo
echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="

echo "---------------------------------------------------------------------------------------"
echo "***NETWORK CONFIGURATION***"
for iface in mgmt eno1 eno2 eth0 eth1 nic0 nic1; do
    cfg="/etc/sysconfig/network-scripts/ifcfg-$iface"
    if [[ -r "$cfg" ]]; then
        echo "--- $iface ---"
        grep -E '^[[:space:]]*(DEVICE|NAME|HWADDR|MACADDR|IPADDR[0-9]*|NETMASK[0-9]*|PREFIX[0-9]*|GATEWAY[0-9]*|BOOTPROTO|ONBOOT|MTU)=' "$cfg"
    fi
done

echo "***NETWORK-STATS***"
ip address
echo "---------------------------------------------------------------------------------------"
echo "*ROTUING-INFO*"
ip route
echo "---------------------------------------------------------------------------------------"
echo "*ARP-TABLE*"
ip neigh show
echo "======================================================================================="
echo "***INTERFACE LINK DETAILS***"
for iface in eth0 eth1 mgmt eno1 eno2 nic0 nic1; do
    if [[ -d "/sys/class/net/$iface" ]]; then
        echo "--- $iface ---"
        ethtool "$iface"
    fi
done

}

#MAIN

echo "======================================================================================="
echo "***$CURRENT_TIMESTAMP - START OF LOG***"
echo "======================================================================================="
echo
echo "Script running, please wait" >&3 
echo "---------------------------------------------------------------------------------------"

system_information
hardware_platform
hardware_plat_details
hardware_os
cpu_memory_details
timedate_info
host_dns_info
storage_info
ems_details
network_details

echo
 
chmod 755 "$LOG_FILE"

echo "This script has completed........"
echo "This script has completed. Log file: $LOG_FILE" >&3 
echo
echo
echo "---------------------------------------------------------------------------------------"
echo "Log File  : $LOG_FILE"
echo "=============================================="

exit 0;

