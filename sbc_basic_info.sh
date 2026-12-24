#!/bin/bash

clear

clear

# Validate privileges before collecting system information.
if (( EUID != 0 )); then
    echo "This script must be run as root" >&2
    exit 1
fi

export LC_ALL=C
umask 077

CURRENT_TIMESTAMP=$(date)
HOST_NAME=$(hostname)
theSerial=$(dmidecode -t system | grep Serial | awk '{print $3}')
IP_VM=$(ip addr show eth0 2>/dev/null | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)
IP_HW=$(ip addr show mgmt 2>/dev/null | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)

manufacturer=$(dmidecode -s system-manufacturer 2>/dev/null)
product_name=$(dmidecode -s system-product-name 2>/dev/null)
platform_type=$(awk -F= '$1=="PLATFORM_TYPE" {print $2; exit}' /opt/bnet/release_info 2>/dev/null)


postgres_version=$(psql --version 2>/dev/null | awk '{print $3}')

git_version=$(git --version 2>/dev/null | awk '{print $3}')

java_version=$(java -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')

kernel_version=$(uname -r)

# Active BorderNet software version
bn_software=$(/opt/bnet/scripts/swMgr Summary 2>/dev/null | tr '|' '\n' | awk -F= '$1=="ACTIVE_VERSION" {print $2; exit}')

# Operating system name and version
bn_osversion=$(source /etc/os-release && echo "$NAME $VERSION_ID" | tr -d ' ')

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
bn_software="${bn_software:-NA}"
bn_osversion="${bn_osversion:-NA}"
cpu="${cpu:-NA}"
memory="${memory:-NA}"
git_version="${git_version:-NA}"
postgres_version="${postgres_version:-NA}"
java_version="${java_version:-NA}"
kernel_version="${kernel_version:-NA}"
manufacturer="${manufacturer:-NA}"
product_name="${product_name:-NA}"
platform_type="${platform_type:-NA}"

LOG_FILE="/tmp/${HOST_NAME}-${theSerial:-NA}-${IP_VM}-${IP_HW}-${bn_software}-${bn_osversion}-$(date +'%Y_%m_%d_%H_%M_%S').txt"


# Preserve terminal output for progress messages, then log stdout and stderr.
exec 3>&1
exec >> "$LOG_FILE" 2>&1

system_information()
{
echo "============================================================"
echo "                  SBC SYSTEM INFORMATION"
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
echo "Manufacturer         : $manufacturer"
echo "Platform Type        : $platform_type"
echo "Product Name         : $product_name"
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
#dmidecode -t memory | grep -i 'Size:' | grep -v 'No Module Installed' | grep -i 'MB'  | awk '{sum += $2} END {print sum, "MB"}'
#echo
#dmidecode -t memory | grep -i 'Size:' | grep -v 'No Module Installed' | grep -i 'GB'  | awk '{sum += $2} END {print sum, "GB"}'
#echo
#$echo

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
free -k
echo "---------------------------------------------------------------------------------------"
echo "======================================================================================="
echo "======================================================================================="

}


hardware_os()

{
echo
echo "3.SOFTWARE OS KERNEL DETAILS"
cd /opt/bnet
ls -ltrh
echo "---------------------------------------------------------------------------------------"

echo "***OS-RELEASE***"
echo "/etc/redhat-release"
cat /etc/redhat-release
echo "---------------------------------------------------------------------------------------"
echo "/etc/os-release"
cat /etc/os-release
echo "---------------------------------------------------------------------------------------"
echo "/etc/centos-release"
cat /etc/centos-release
echo "======================================================================================="

echo "***KERNEL-VERSION ACTIVE***"
uname -r
echo "---------------------------------------------------------------------------------------"
echo "***LIST-ALL-KERNEL-VERSIONS***"
ls -l /boot/vmlinuz*
echo "======================================================================================="


echo "***JAVA-VERSION***"
java -version
echo "---------------------------------------------------------------------------------------"
echo "======================================================================================="

echo "***KEXEC-VERSION***"
rpm -qa | grep kexec
echo "---------------------------------------------------------------------------------------"
echo "======================================================================================="
}


cpu_memory_details()

{
echo
echo "4.CPU MEMORY DETAILS"

echo "======================================================================================="
echo "---------------------------------------------------------------------------------------"
echo "***MEMORY-PRINTOUT***"
top -b -n 1 -o %MEM | head -n 16
echo "======================================================================================="

echo "***CPU-PRINTOUT***"
top -b -n 1 -o %CPU | head -n 16
echo "---------------------------------------------------------------------------------------"
cat /proc/kbnet/cpu_usage
echo "======================================================================================="

echo "======================================================================================="
echo "***SYSTEM-UPTIME-INFO***"
uptime
echo "---------------------------------------------------------------------------------------"
echo "***Time Of Last System Boot***"
who -b
echo "======================================================================================="

echo "***System Reboots***"
last reboot
echo "======================================================================================="

}


timedate_info ()
{
echo
echo "5.TIME SYNCHRONIZATION"
echo "======================================================================================="
echo "---------------------------------------------------------------------------------------"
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
cd /etc
cat hostname
echo "---------------------------------------------------------------------------------------"
cat hosts
echo "======================================================================================="

echo "***DNS-INFO***"
cd /etc
cat resolv.conf
echo "======================================================================================="
}


storage_info ()

{
echo
echo "7.STORAGE INFO"
echo "***Full summary of available and used disk space usage of the file system***"
df -hT
echo "---------------------------------------------------------------------------------------"

lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT

echo "======================================================================================="
echo "---------------------------------------------------------------------------------------"
echo "***STORAGE-INFO***"
du -sh /archive/software/
du -sh /cores
du -sh /var/crash/
du -sh /eventdata/
du -sh /archive/backup/config
du -sh /archive/SIP_capture
du -sh /archive/Trace_captures
echo "---------------------------------------------------------------------------------------"

du -h / --exclude=/proc --exclude=/sys --exclude=/dev --exclude=/run --max-depth=1 | sort -rh | head -20
}


sbc_details ()
{
echo
echo "======================================================================================="
echo "8.SBC DETAILS"
echo


cd /config/mibs/current/platform/host
echo "***HOST-MIB-INFO***"
ls -ltrh
echo "======================================================================================="
echo "***SBC-DATA***"
echo "======================================================================================="

echo "***CURRENT-MIB-DIRECTORY-PRINT***"
cd /config/mibs/current  
git branch -v
echo "---------------------------------------------------------------------------------------"
git log --pretty="%h, %ar : %s" -5

echo "---------------------------------------------------------------------------------------"
echo "***ps -ef | grep git***"
echo

ps -ef | grep git

echo


echo "----------------------------------"

ss -ltnp | grep 9418

echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="

echo "***LICENSE-TRIAL-INFO***"
cat /config/mibs/current/localmgmt/license/License_trial.xml
echo "---------------------------------------------------------------------------------------"

echo "***LICENSE-PROD-INFO***"
cat /config/mibs/current/localmgmt/license/License_prod.xml
echo "======================================================================================="

echo
echo "***LICENSE-NETOWRKWIDE-INFO***"
cat /config/mibs/current/localmgmt/networkwidelicense/NetworkWideLicensingCfg.xml
echo " ======================================================================================="


echo
echo "***SYSTEM-UPGRADE-HISTORY***"
cd /var/adm/bnet
cat bnethistory.log
echo "---------------------------------------------------------------------------------------"
echo
echo "***SYSTEM-UPGRADE-LOG***"
echo
tail -20 /var/adm/bnet/bnetupgrade.log
echo

echo "---------------------------------------------------------------------------------------"
echo "======================================================================================="

echo
echo "***CORE-INFO***"
cd /cores
ls -ltrh
echo "======================================================================================="

echo "***KERNEL-CORE-INFO***"
cd /var/crash
ls -ltrh
echo "======================================================================================="


echo "---------------------------------------------------------------------------------------"
echo "***CRONTAB-ENTRIES***"
echo "---------------------------------------------------------------------------------------"
crontab -l
echo "---------------------------------------------------------------------------------------"


echo "======================================================================================="
echo "***APP-PARAMs-Snippet***"

ls -ltr /config/mibs/current/appparams/AppParams.xml
echo "---------------------------------------------------------------------------------------"
cat /config/mibs/current/appparams/AppParams.xml | grep PortReuseForReinvite
cat /config/mibs/current/appparams/AppParams.xml | grep PortReuseForHold
echo "---------------------------------------------------------------------------------------"
cat /config/mibs/current/appparams/AppParams.xml | grep MaxAllowedCallDuration
echo "---------------------------------------------------------------------------------------"
cat /config/mibs/current/appparams/AppParams.xml | grep RemoveSDPForUnrelRelConn18xWithSDP
echo "---------------------------------------------------------------------------------------"
echo "======================================================================================="


echo "***SKEW ADJUSTMENT CHECK***"
echo "---------------------------------------------------------------------------------------"
cat /opt/bnet/bin/runcommonenv | grep SLEEP_TIMER_VALUE
echo "---------------------------------------------------------------------------------------"
grep SLEEP /archive/logger/*/bnett*
echo "---------------------------------------------------------------------------------------"
echo " ======================================================================================="


echo "***GLASSFISH-INFO***"
echo "---------------------------------------------------------------------------------------"
echo "***GLASSFISH-SERVICE***"
systemctl status glassfish
echo "---------------------------------------------------------------------------------------"
cd /opt/glassfish/glassfish/domains/domain1/logs
ls -ltrh
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"

echo "/opt/glassfish/glassfish/domains/domain1/config" 
ls -ltrh /opt/glassfish/glassfish/domains/domain1/config
echo "---------------------------------------------------------------------------------------"
echo "Check glassfish domain file" 

if [ -s /opt/glassfish/glassfish/domains/domain1/config/domain.xml ]; then
    echo "Domain.xml Has content"
else
    echo "Domain.xml Empty or does not exist"
fi

echo "---------------------------------------------------------------------------------------"
echo "***GLASSFISH-LOG-SNIPPET***"
tail -20 server.log
echo "---------------------------------------------------------------------------------------"
cd /opt/glassfish/glassfish/domains/domain1/logs/server/tx
cat recoveryfile

echo "======================================================================================="


echo "***BNET-PIPEs***"
ls -ltrh /opt/bnet/bin/ | grep pipe

echo "---------------------------------------------------------------------------------------"


echo "======================================================================================="

echo "***SDR-FILE-INFO***"
cd /eventdata
ls -ltrh

echo "---------------------------------------------------------------------------------------"

echo "***SDRs-NOTSENT***"
cd /eventdata/notsent
ls -1 | wc -l

echo "---------------------------------------------------------------------------------------"

echo "***SDRs-SENT***"
cd /eventdata/sent
ls -1 | wc -l

echo "---------------------------------------------------------------------------------------"

echo "***SDRs-ANALYTICS***"
cd /eventdata/analytic
ls -1 | wc -l

echo

echo "***BNET-SERVICES-INFO***"
echo "---------------------------------------------------------------------------------------"
echo "***GLASSFISH-SERVICE***"
systemctl status glassfish  | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"
echo "***BNETSCS-SERVICE***"
systemctl status bnetscs  | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***BNETPM-SERVICE***"
systemctl status bnetpm  | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***BNETPPS-SERVICE***"
systemctl status bnetpps | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***BNETVIEWMGR-SERVICE***"
systemctl status bnetgwmgr | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***BNETTRM-SERVICE***"
systemctl status bnettrm | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***BNETDAS-SERVICE***"
systemctl status bnetdas | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"
echo "***BNETFTR-SERVICE***"
systemctl status bnetftr | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***BNETGSM-SERVICE***"
systemctl status bnetgsm | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***BNETFMS-SERVICE***"
systemctl status bnetfms | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***SBCRESTAPI***"
systemctl status sbcrestapi | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "***POSTGRES***"
systemctl status "postgres*" | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"
echo "***ps -ef | grep postgres***"
ps -ef | grep postgres
echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="
ps -ef | grep runbnet
echo "======================================================================================="
echo "***SYS-DROP***"
echo "---------------------------------------------------------------------------------------"
cat /proc/kbnet/sys_drop
sleep 15
echo "---------------------------------------------------------------------------------------"

cat /proc/kbnet/sys_drop

echo "======================================================================================="


echo "***BNETSCS-LOG_SNIPPET***"
echo "---------------------------------------------------------------------------------------"


echo "***BNETSCS-HOST-RESOLVING_ERROR***"

echo

echo " Amount of RESOLVER Entries:"


grep -iE 'resolve host|ResolverDnsResolveIpByHost|RESOLVER' /archive/logger/*/bnetscs_* | wc -l

echo
echo

cat /archive/logger/*/bnetscs* | grep -iE 'resolve host|ResolverDnsResolveIpByHost|RESOLVER' | tail -10


echo "---------------------------------------------------------------------------------------"
cat /archive/logger/*/bnetscs* | grep "ERROR  - RESOLVER" | grep host  | tail -10

echo "---------------------------------------------------------------------------------------"
echo "***BNETSCS-OTHER-ERRORS***"
echo "---------------------------------------------------------------------------------------"

grep -i "exceeded" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10
echo "---------------------------------------------------------------------------------------"

grep -i "sessions" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10

echo "---------------------------------------------------------------------------------------"

grep -i "Un-Configured" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10

echo "---------------------------------------------------------------------------------------"

grep -i "Transcoding" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10


echo "---------------------------------------------------------------------------------------"

grep -i "Rejected" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10


echo "---------------------------------------------------------------------------------------"


grep -i "GetNextIndex" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10

echo "---------------------------------------------------------------------------------------"


grep -i "MirroringQueue" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10

echo "---------------------------------------------------------------------------------------"


grep -i "ACL" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10


echo "---------------------------------------------------------------------------------------"

echo "***BNETSCS-MISSING PEER_ERROR***"

echo "-------------------------------"

echo " Amount of Entries:"

echo

grep -i "SipPeer" /archive/logger/*/bnetscs_*  | grep -v "Info"  | wc -l

echo

grep -i "SipPeer" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -30

echo "---------------------------------------------------------------------------------------"

echo " Amount of Entries:"

echo

grep -i "peers/sip" /archive/logger/*/bnetscs_*  | grep -v "Info"  | wc -l

echo


grep -i "peers/sip" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -30


echo "---------------------------------------------------------------------------------------"

echo " Amount of UnconfiguredPeer Entries:"

grep -i "UnconfiguredPeer" /archive/logger/*/bnetscs_*  | grep -v "Info"  | wc -l

echo
echo

echo " Unconfigured Peer:"
echo

grep 'UnconfiguredPeer' /archive/logger/*/bnetscs_* | tail -15
echo


echo "---------------------------------------------------------------------------------------"


echo

echo " Amount of SipGatewayRvSipStack MSGBUILDER Entries:"


grep -i 'SipGatewayRvSipStack' /archive/logger/*/bnetscs_*  | grep 'MSGBUILDER' | wc -l
echo
echo

grep 'SipGatewayRvSipStack' /archive/logger/*/bnetscs_*  | grep 'MSGBUILDER'  | tail -10

echo


echo "---------------------------------------------------------------------------------------"

echo

echo " Amount of Bad pointer\|RA_Alloc Entries:"


grep -i "Bad pointer\|RA_Alloc" /archive/logger/*/bnetscs_* | wc -l

echo
echo

grep -i "Bad pointer\|RA_Alloc" /archive/logger/*/bnetscs_* | tail -10

echo "---------------------------------------------------------------------------------------"

echo " Amount of SDP Parse Error Entries:"

grep -i "SDP Parse Error" /archive/logger/*/bnetscs_* | wc -l

echo
echo

echo " SDP Parse Error:"
echo

grep -i "SDP Parse Error" /archive/logger/*/bnetscs_*  | tail -15
echo


echo "---------------------------------------------------------------------------------------"

grep -i BINDTODEVICE /archive/logger/*/bnetscs_* | tail -10
echo "---------------------------------------------------------------------------------------"


echo " Amount of Resource limit Entries:"


grep -i "Resource limit" /archive/logger/*/bnetscs_* | wc -l

echo
echo

grep -i "Resource limit" /archive/logger/*/bnetscs_* | tail -10
echo "---------------------------------------------------------------------------------------"


grep -i "fqdn" /archive/logger/*/bnetscs_*  | grep -v "Info"  | tail -10
echo "---------------------------------------------------------------------------------------"


grep -i "postgres" /archive/logger/*/bnetscs_* | grep -v "Info" | tail -10

echo "---------------------------------------------------------------------------------------"

echo "***BNETPPS-LOG_SNIPPET***"
echo "---------------------------------------------------------------------------------------"

grep -i fail /archive/logger/*/bnetpps_* | tail -15

echo "---------------------------------------------------------------------------------------"

grep -i socket /archive/logger/*/bnetpps_* | grep -v "Info" | tail -15

grep -i operation /archive/logger/*/bnetpps_* | grep -v "Info" | tail -5


echo "======================================================================================="


echo "***BNETPM-LOG_SNIPPET***"
echo "---------------------------------------------------------------------------------------"

grep -i "Configure HA" /archive/logger/*/bnetpm_* | grep -v "License" | tail -15


echo "---------------------------------------------------------------------------------------"

grep -i fail /archive/logger/*/bnetpm_* | grep -v "License" | tail -15


echo "======================================================================================="


echo "***SBC-MESSAGES-LOG_SNIPPET***"
echo "---------------------------------------------------------------------------------------"

grep -i "Drop" /var/log/messages | tail -20
echo "---------------------------------------------------------------------------------------"

grep -i "PRE_ROUTING" /var/log/messages | tail -10

echo "---------------------------------------------------------------------------------------"

grep -i "ERROR" /var/log/messages | tail -10

echo "---------------------------------------------------------------------------------------"

grep -i "avahi-daemon" /var/log/messages | tail -15

echo "======================================================================================="


echo "***SBC-bnsbc_license_SNIPPET***"
ls -ltrh /var/log/bnsbc_license*
echo "---------------------------------------------------------------------------------------"

echo "***License_Detils***"
echo "---------------------------------------------------------------------------------------"
echo "*Sessions*"
cat /var/log/bnsbc_license* | grep BNNSL | tail -5
echo "---------------------------------------------------------------------------------------"
echo "*EMS*"
cat /var/log/bnsbc_license* | grep BNEMS | tail -5
echo "---------------------------------------------------------------------------------------"
echo "*IPSec-Tunnels*"
cat /var/log/bnsbc_license* | grep BNIPS | tail -5
echo "---------------------------------------------------------------------------------------"
echo "*Transcoding-Gateway-Sessions*"
cat /var/log/bnsbc_license* | grep BNTSL | tail -5
echo "---------------------------------------------------------------------------------------"
echo "*Srtp-Sessions*"
cat /var/log/bnsbc_license* | grep BNSRS | tail -5

echo "---------------------------------------------------------------------------------------"
grep -i "EmsConnectionLostGraceTime=0" /var/log/bnsbc_license* | tail -10
echo "---------------------------------------------------------------------------------------"
grep -i "EmsConnectionLostGraceTime" /var/log/bnsbc_license* | tail -25


echo "======================================================================================="


echo "***SBC-REST-API-LOG_SNIPPET***"
echo "---------------------------------------------------------------------------------------"

grep -i "url:" /archive/log/sbcrestapi/sbcrestapi.log | tail -3

grep -i "operationId:" /archive/log/sbcrestapi/sbcrestapi.log | tail -3

grep -i "Connection timed out" /archive/log/sbcrestapi/sbcrestapi.log | tail -3

echo "======================================================================================="


echo "***SNMP-SETUP-SNIPPET***"
echo "---------------------------------------------------------------------------------------"
cat /etc/snmp/snmpd.conf | grep .1 | grep view | grep -v all | grep -v roview |grep -v rwview
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"

cat /etc/snmp/snmpd.conf | grep com2sec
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
cat /var/lib/net-snmp/snmpd.conf | grep -i usmUser
echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="
echo "***SNMP-SERVICES-INFO***"
echo "---------------------------------------------------------------------------------------"
echo "***SNMP-SERVICE***"
systemctl status snmpd  | grep "Active\b"
echo "---------------------------------------------------------------------------------------"
systemctl status snmpd
echo "---------------------------------------------------------------------------------------"


echo "======================================================================================="
echo "***********ANALYTICS-SETUP-SNIPPET************"
echo "---------------------------------------------------------------------------------------"
echo "***HOST-CONFIG***"
cat /opt/analytic/dataforwarder/config/forwarder.yml | grep hosts
echo "---------------------------------------------------------------------------------------"
cat /opt/analytic/dataforwarder/config/forwarder.yml | head -5
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"
echo "***DATA-FWD-LOG***"
tail -15 /archive/analytic/dataforwarder.log.0
echo "---------------------------------------------------------------------------------------"
echo "***DATA-FWD-LOG-SDR***"
tail -15 /archive/analytic/dataforwarder.log.0  | grep "sdr"
echo "======================================================================================="

echo "***SBC-USERS-INFO***"
echo "---------------------------------------------------------------------------------------"
echo "***Current-Logged-IN***"
who
echo "---------------------------------------------------------------------------------------"
cat /etc/passwd
echo "---------------------------------------------------------------------------------------"
echo "======================================================================================="


echo "***SBC-SSH-CONFIG-SNIPPET***"
echo "---------------------------------------------------------------------------------------"
cat /etc/ssh/sshd_config | grep -i "PermitRootLogin\|PasswordAuthentication\|PubkeyAuthentication\|AuthorizedKeysFile"
echo "---------------------------------------------------------------------------------------"
echo "======================================================================================="


echo "======================================================================================="

}


network_details()
{
echo
echo "9.NETWORK DETAILS"

echo "---------------------------------------------------------------------------------------"
cd /etc/sysconfig/network-scripts
ls -ltrh
echo "---------------------------------------------------------------------------------------"

echo "---------------------------------------------------------------------------------------"
echo "*HA-HW*"
cat /etc/sysconfig/network-scripts/ifcfg-ha | grep "DEVICE\|NAME"
cat /etc/sysconfig/network-scripts/ifcfg-ha | grep "HWADDR\|MACADDR"
echo "*MGMT-HW*"
cat /etc/sysconfig/network-scripts/ifcfg-mgmt | grep "DEVICE\|NAME"
cat /etc/sysconfig/network-scripts/ifcfg-mgmt | grep "HWADDR\|MACADDR"
echo "======================================================================================="
echo "======================================================================================="


echo "---------------------------------------------------------------------------------------"
echo "*HA-VM*"
cat /etc/sysconfig/network-scripts/ifcfg-eth1| grep "DEVICE\|NAME"
cat /etc/sysconfig/network-scripts/ifcfg-eth1 | grep "HWADDR\|MACADDR"
echo "*MGMT-VM*"
cat /etc/sysconfig/network-scripts/ifcfg-eth0 | grep "DEVICE\|NAME"
cat /etc/sysconfig/network-scripts/ifcfg-eth0 | grep "HWADDR\|MACADDR"
echo "======================================================================================="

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

echo "======================================================================================="

echo "***NETWORK-STATS***"
ip address
echo "---------------------------------------------------------------------------------------"
ifconfig -a
echo "---------------------------------------------------------------------------------------"
echo "*ROTUING-INFO*"
ip route
echo "---------------------------------------------------------------------------------------"
route
echo "---------------------------------------------------------------------------------------"
echo "*ARP-TABLE*"
arp -a
echo "======================================================================================="
echo "*INTERFACE-CHECK-VM*"
echo "---------------------------------------------------------------------------------------"
cd /etc/sysconfig/network-scripts
echo "*ETH-0*"
cat ifcfg-eth0
echo "---------------------------------------------------------------------------------------"
ethtool eth0
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"
echo "*ETH-1*"
cat ifcfg-eth1
echo "---------------------------------------------------------------------------------------"
ethtool eth1
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"
echo "*ETH-2*"
cat ifcfg-eth2
echo "---------------------------------------------------------------------------------------"
ethtool eth2
echo "---------------------------------------------------------------------------------------"
echo "---------------------------------------------------------------------------------------"
echo "*ETH-3*"
cat ifcfg-eth3
ethtool eth3
echo "---------------------------------------------------------------------------------------"
echo "======================================================================================="


echo "======================================================================================="
echo "*-TRAFFIC-INTERFACE-STATS-VM*"
echo "---------------------------------------------------------------------------------------"
echo "*ETH-2*"
ethtool -S eth2
echo "---------------------------------------------------------------------------------------"
echo "*ETH-3*"
ethtool -S eth3
echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="
echo "======================================================================================="


echo "*INTERFACE-CHECK-COTS*"
echo "---------------------------------------------------------------------------------------"
cd /etc/sysconfig/network-scripts
echo "*MGMT*"
cat ifcfg-mgmt
echo "---------------------------------------------------------------------------------------"
echo "*HA*"
cat ifcfg-ha
echo "======================================================================================="

echo "*Session1*"
cat ifcfg-session1
echo "---------------------------------------------------------------------------------------"

echo "*Session2*"
cat ifcfg-session2

echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="
echo "*NIC-0/3*"
echo "---------------------------------------------------------------------------------------"
cat ifcfg-nic0 | grep "ADDR\|DEVICE"
ethtool nic0
echo "---------------------------------------------------------------------------------------"
cat ifcfg-nic3 | grep "ADDR\|DEVICE"
ethtool nic3
echo "---------------------------------------------------------------------------------------"
echo "*NIC-1/2*"
echo "---------------------------------------------------------------------------------------"
cat ifcfg-nic1 | grep "ADDR\|DEVICE"
ethtool nic1
echo "---------------------------------------------------------------------------------------"
cat ifcfg-nic2 | grep "ADDR\|DEVICE"
ethtool nic2
echo "======================================================================================="
echo "*NIC-4/8*"
echo "---------------------------------------------------------------------------------------"
cat ifcfg-nic4 | grep "ADDR\|DEVICE"
ethtool nic4
echo "---------------------------------------------------------------------------------------"
cat ifcfg-nic8 | grep "ADDR\|DEVICE"
ethtool nic8
echo "======================================================================================="
echo "*ETH-5/9*"
cat ifcfg-nic5 | grep "ADDR\|DEVICE"
ethtool nic5
echo "---------------------------------------------------------------------------------------"
cat ifcfg-nic9 | grep "ADDR\|DEVICE"
ethtool nic9
echo "======================================================================================="


echo "======================================================================================="
echo "*-TRAFFIC-INTERFACE-STATS-COT*"
echo "---------------------------------------------------------------------------------------"
echo "*NIC-4*"
ethtool -S nic4
echo "---------------------------------------------------------------------------------------"
echo "*NIC-5*"
ethtool -S nic5
echo "---------------------------------------------------------------------------------------"

echo "======================================================================================="
echo "======================================================================================="

}


# MAIN


printf 'Script running, please wait...\nLog file: %s\n' "$LOG_FILE" >&3

system_information
hardware_platform
hardware_plat_details
hardware_os
cpu_memory_details
timedate_info
host_dns_info
storage_info
sbc_details
network_details



chmod 755 $LOG_FILE

{
    echo
    echo "============================================================"
    echo "             SCRIPT COMPLETED"
    echo "============================================================"
    echo "Hostname       : $HOST_NAME"
    echo "Start Time     : $CURRENT_TIMESTAMP"
    echo "Completion Time: $(date)"
    echo "Log File       : $LOG_FILE"
    echo "============================================================"
} | tee -a "$LOG_FILE" >&3

exec 3>&-

exit 0