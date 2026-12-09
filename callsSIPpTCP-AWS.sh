#!/bin/bash

CURRENT_TIMESTAMP=$(date)
HOST_NAME=$(hostname)

DATE=$(date '+%Y-%m-%d %H:%M:%S')

theSerial=$(dmidecode -t system | grep Serial | awk '{print $3}')
iface=$(ip -o link show | awk -F': ' '$1==2 {print $2}')
theIPaddress=$(ip addr show $iface | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)


DIR=/root/sipp-3.7.7/


uacserverIP=192.168.5.5
uacserverPort=5060

uassserverIP=192.168.6.228
uassserverPort=5060

SBC1UACIP=192.168.2.100


SBC1UASIP=192.168.1.100


LOG_FILE=/tmp/SIPp_CALLS-$HOST_NAME.log


kill_sipp() {


echo "[$DATE] Checking for SIPp processes..." >> $LOG_FILE

# Find all running SIPp processes and kill them
PIDS=$(pgrep -f sipp | xargs)

if [ -n "$PIDS" ]; then
    echo "[$DATE] Found SIPp PIDs: $PIDS. Killing..." >> $LOG_FILE
    kill -9 $PIDS
    echo "[$DATE] SIPp processes killed." >> $LOG_FILE
else
    echo "[$DATE] No SIPp processes running." >> $LOG_FILE
fi

}


uac_to_uas_TCPcall() {

cd $DIR

# Launch script in background
./sipp -sf uas.xml -t t1 -i $uassserverIP -p $uassserverPort &

# Get its PID for command above
PID=$!

echo "===The-PID-for-SIpp-is-$PID ===" >> $LOG_FILE


echo "===SIPp-CALLING-SBC28-$SBC1UACIP===" >> $LOG_FILE

./sipp -i $uacserverIP -p $uacserverPort -sf uac_usercalls.xml -t t1  -m 1 -inf usercalls200.csv -d 5000 -l 1 $SBC1UACIP:5060


sleep 5



echo "===Killing-The-PID-for-SIpp-$PID ===" >> $LOG_FILE
kill -s SIGKILL $PID

# not used anymore
#kill -9 $(ps -ef | grep [s]ipp | awk '{print $2}')

echo "==========================SIPp-CALL-ENDED-$CURRENT_TIMESTAMP===================================" >> $LOG_FILE
}

uas_to_uac_TCPcall() {

cd $DIR

# Launch script in background
./sipp -sf uas.xml -t t1 -i $uacserverIP -p 5060 &

# Get its PID for command above
PID=$!

echo "===The-PID-for-SIpp-is-$PID ===" >> $LOG_FILE


echo "===SIPp-CALLING-SBC28-$SBC1UASIP===" >> $LOG_FILE

./sipp -i $uassserverIP -p $uassserverPort -sf uac_usercalls.xml -t t1  -m 1 -inf usercalls200.csv -d 5000 -l 1 $SBC1UASIP:5060



sleep 5




echo "===Killing-The-PID-for-SIpp-$PID ===" >> $LOG_FILE
kill -s SIGKILL $PID

# not used anymore
#kill -9 $(ps -ef | grep [s]ipp | awk '{print $2}')

echo "==========================SIPp-CALL-ENDED-$CURRENT_TIMESTAMP===================================" >> $LOG_FILE
}


# main menu

clear

echo "Current DATE: $DATE]" > $LOG_FILE

echo "The Interface name of this system is $iface " >> $LOG_FILE

echo "The IP address of this system is $theIPaddress " >> $LOG_FILE

echo "The Hostname of this system is $HOST_NAME " >> $LOG_FILE


kill_sipp

echo "This script is running"

uac_to_uas_TCPcall

kill_sipp

uas_to_uac_TCPcall


chmod 755 $LOG_FILE

mv $LOG_FILE /tmp/SIPp_CALLS-$HOST_NAME-$(date +"%Y_%m_%d_%I_%M_%p").log

exit 0;
