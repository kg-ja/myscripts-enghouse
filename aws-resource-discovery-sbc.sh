
#!/bin/bash

export AWS_PAGER=""
umask 077

CURRENT_TIMESTAMP=$(date)
HOST_NAME=$(hostname)
theSerial=$(dmidecode -t system 2>/dev/null | grep Serial | awk '{print $3}')
IP_VM=$(ip addr show eth0 2>/dev/null | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)
IP_HW=$(ip addr show mgmt 2>/dev/null | grep "inet\b" | awk '{print $2}' | cut -d/ -f1 | head -n1)

IP_VM="${IP_VM:-NA}"
IP_HW="${IP_HW:-NA}"

LOG_FILE="/tmp/aws-resource-discovery-$HOST_NAME-$IP_VM-$IP_HW-$(date +"%Y_%m_%d_%I_%M_%p").txt"

# ============================================================
# HARDWARE AND SOFTWARE INFORMATION
# ============================================================

hardware_platform()
{

echo "1. HARDWARE BASIC INFO"
echo
echo "======================================================================================="
echo "Date: $CURRENT_TIMESTAMP"
echo "Hostname: $HOST_NAME"
echo "VM MGMT IP: $IP_VM"
echo "HP Mgmt IP: $IP_HW"
echo "---------------------------------------------------------------------------------------"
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
echo "======================================================================================="
echo

}

hardware_plat_details()

{
echo >> "$LOG_FILE"

echo "2.HARDWARE-PLATFORM-INFORMATION" >> $LOG_FILE
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE

echo "***CPU-INFO***" >> $LOG_FILE
lscpu >> $LOG_FILE

echo "=======================================================================================" >> $LOG_FILE
echo "***MEMORY-PRINTOUT***" >> $LOG_FILE
#echo | tee -a "$LOG_FILE"
#dmidecode -t memory | grep -i 'Size:' | grep -v 'No Module Installed' | grep -i 'MB'  | awk '{sum += $2} END {print sum, "MB"}' >> $LOG_FILE
#echo | tee -a "$LOG_FILE"
#dmidecode -t memory | grep -i 'Size:' | grep -v 'No Module Installed' | grep -i 'GB'  | awk '{sum += $2} END {print sum, "GB"}' >> $LOG_FILE
#echo | tee -a "$LOG_FILE"
#$echo | tee -a "$LOG_FILE"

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
}' >> "$LOG_FILE"
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE
free -h >> $LOG_FILE
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE
free -k >> $LOG_FILE
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE
echo "=======================================================================================" >> $LOG_FILE
echo "=======================================================================================" >> $LOG_FILE

}


hardware_os()

{
echo >> "$LOG_FILE"
echo "3.SOFTWARE OS KERNEL DETAILS" >> $LOG_FILE
cd /opt/bnet
ls -ltrh >> $LOG_FILE
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE

echo "***OS-RELEASE***" >> $LOG_FILE
echo "/etc/redhat-release" >> $LOG_FILE
cat /etc/redhat-release >> $LOG_FILE
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE
echo "/etc/os-release" >> $LOG_FILE
cat /etc/os-release >> $LOG_FILE
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE
echo "/etc/centos-release" >> $LOG_FILE
cat /etc/centos-release >> $LOG_FILE
echo "=======================================================================================" >> $LOG_FILE

echo "***KERNEL-VERSION ACTIVE***" >> $LOG_FILE
uname -r >> $LOG_FILE
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE
echo "***LIST-ALL-KERNEL-VERSIONS***" >> $LOG_FILE
ls -l /boot/vmlinuz* >> $LOG_FILE
echo "=======================================================================================" >> $LOG_FILE


echo "***JAVA-VERSION***" >> $LOG_FILE
java -version >> "$LOG_FILE" 2>&1
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE
echo "=======================================================================================" >> $LOG_FILE

echo "***KEXEC-VERSION***" >> $LOG_FILE
rpm -qa | grep kexec >> $LOG_FILE
echo "---------------------------------------------------------------------------------------" >> $LOG_FILE
echo "=======================================================================================" >> $LOG_FILE
}

# ============================================================
# DETECT EC2 INSTANCE AND REGION
# ============================================================

detect_ec2()
{

TOKEN=$(curl -fsS --connect-timeout 2 --max-time 5 \
    -X PUT "http://169.254.169.254/latest/api/token" \
    -H "X-aws-ec2-metadata-token-ttl-seconds: 60") || return 1

INSTANCE_ID=$(curl -fsS --connect-timeout 2 --max-time 5 \
    -H "X-aws-ec2-metadata-token: $TOKEN" \
    http://169.254.169.254/latest/meta-data/instance-id) || return 1

REGION=$(curl -fsS --connect-timeout 2 --max-time 5 \
    -H "X-aws-ec2-metadata-token: $TOKEN" \
    http://169.254.169.254/latest/meta-data/placement/region) || return 1

if [ -z "$INSTANCE_ID" ] || [ -z "$REGION" ]; then
    return 1
fi

return 0

}

# ============================================================
# EC2 INSTANCE INFORMATION
# ============================================================

ec2_instance()
{

echo "2. AWS EC2 INSTANCE INFORMATION"
echo
echo "======================================================================================="
echo "AWS Region: $REGION"
echo "Instance ID: $INSTANCE_ID"
echo "---------------------------------------------------------------------------------------"

aws ec2 describe-instances \
    --region "$REGION" \
    --instance-ids "$INSTANCE_ID" \
    --query 'Reservations[].Instances[].{
        Name:Tags[?Key==`Name`].Value | [0],
        Instance_ID:InstanceId,
        Instance_Type:InstanceType,
        AMI_ID:ImageId,
        AZ:Placement.AvailabilityZone,
        Private_IP:PrivateIpAddress,
        Public_IP:PublicIpAddress,
        VPC_ID:VpcId,
        Subnet_ID:SubnetId,
        Key_Name:KeyName,
        State:State.Name
    }' \
    --output table

echo "======================================================================================="
echo

}

# ============================================================
# ATTACHED NETWORK INTERFACES
# ============================================================

network_interfaces()
{

echo "3. ATTACHED NETWORK INTERFACES"
echo
echo "======================================================================================="

aws ec2 describe-network-interfaces \
    --region "$REGION" \
    --filters "Name=attachment.instance-id,Values=$INSTANCE_ID" \
    --query 'NetworkInterfaces[].{
        Name:Tags[?Key==`Name`].Value | [0],
        ENI_ID:NetworkInterfaceId,
        Description:Description,
        Device_Index:Attachment.DeviceIndex,
        Private_IP:PrivateIpAddress,
        Public_IP:Association.PublicIp,
        MAC_Address:MacAddress,
        Subnet_ID:SubnetId,
        VPC_ID:VpcId,
        AZ:AvailabilityZone,
        Status:Status
    }' \
    --output table

echo
echo "SECONDARY AND PRIMARY PRIVATE IP ADDRESSES"
echo "---------------------------------------------------------------------------------------"

aws ec2 describe-network-interfaces \
    --region "$REGION" \
    --filters "Name=attachment.instance-id,Values=$INSTANCE_ID" \
    --query 'NetworkInterfaces[].{
        ENI_ID:NetworkInterfaceId,
        Name:Tags[?Key==`Name`].Value | [0],
        Private_IPs:PrivateIpAddresses[].{
            IP:PrivateIpAddress,
            Primary:Primary,
            Public_IP:Association.PublicIp
        }
    }' \
    --output json

echo "======================================================================================="
echo

}

# ============================================================
# ASSOCIATED SUBNETS
# ============================================================

subnets()
{

echo "4. ASSOCIATED SUBNETS"
echo
echo "======================================================================================="

SUBNET_IDS=$(aws ec2 describe-network-interfaces \
    --region "$REGION" \
    --filters "Name=attachment.instance-id,Values=$INSTANCE_ID" \
    --query 'NetworkInterfaces[].SubnetId' \
    --output text) || return 1

if [ -n "$SUBNET_IDS" ]; then

    aws ec2 describe-subnets \
        --region "$REGION" \
        --subnet-ids $(echo "$SUBNET_IDS" | tr '\t' '\n' | sort -u) \
        --query 'Subnets[].{
            Name:Tags[?Key==`Name`].Value | [0],
            Subnet_ID:SubnetId,
            AZ:AvailabilityZone,
            VPC_ID:VpcId,
            CIDR:CidrBlock
        }' \
        --output table

fi

echo "======================================================================================="
echo

}

# ============================================================
# ASSOCIATED SECURITY GROUPS
# ============================================================

security_groups()
{

echo "5. ASSOCIATED SECURITY GROUPS"
echo
echo "======================================================================================="

SG_IDS=$(aws ec2 describe-network-interfaces \
    --region "$REGION" \
    --filters "Name=attachment.instance-id,Values=$INSTANCE_ID" \
    --query 'NetworkInterfaces[].Groups[].GroupId' \
    --output text) || return 1

if [ -n "$SG_IDS" ]; then

    aws ec2 describe-security-groups \
        --region "$REGION" \
        --group-ids $(echo "$SG_IDS" | tr '\t' '\n' | sort -u) \
        --query 'SecurityGroups[].{
            Name:Tags[?Key==`Name`].Value | [0],
            Group_Name:GroupName,
            Group_ID:GroupId,
            Description:Description,
            VPC_ID:VpcId
        }' \
        --output table

fi

echo
echo "SECURITY GROUPS ASSIGNED TO EACH INTERFACE"
echo "---------------------------------------------------------------------------------------"

aws ec2 describe-network-interfaces \
    --region "$REGION" \
    --filters "Name=attachment.instance-id,Values=$INSTANCE_ID" \
    --query 'NetworkInterfaces[].{
        ENI_ID:NetworkInterfaceId,
        Name:Tags[?Key==`Name`].Value | [0],
        Security_Groups:Groups[].{
            Group_ID:GroupId,
            Group_Name:GroupName
        }
    }' \
    --output json

echo "======================================================================================="
echo

}

# ============================================================
# ASSOCIATED KEY PAIR
# ============================================================

key_pair()
{

echo "6. ASSOCIATED KEY PAIR"
echo
echo "======================================================================================="

KEY_NAME=$(aws ec2 describe-instances \
    --region "$REGION" \
    --instance-ids "$INSTANCE_ID" \
    --query 'Reservations[0].Instances[0].KeyName' \
    --output text) || return 1

if [ -n "$KEY_NAME" ] && [ "$KEY_NAME" != "None" ]; then

    aws ec2 describe-key-pairs \
        --region "$REGION" \
        --key-names "$KEY_NAME" \
        --query 'KeyPairs[].{
            Name:KeyName,
            Key_ID:KeyPairId,
            Type:KeyType
        }' \
        --output table

else

    echo "No key pair configured."

fi

echo "======================================================================================="
echo

}

# ============================================================
# ASSOCIATED VPCs
# ============================================================

vpc_info()
{

echo "7. ASSOCIATED VPCs"
echo
echo "======================================================================================="

VPC_IDS=$(aws ec2 describe-network-interfaces \
    --region "$REGION" \
    --filters "Name=attachment.instance-id,Values=$INSTANCE_ID" \
    --query 'NetworkInterfaces[].VpcId' \
    --output text) || return 1

if [ -n "$VPC_IDS" ]; then

    aws ec2 describe-vpcs \
        --region "$REGION" \
        --vpc-ids $(echo "$VPC_IDS" | tr '\t' '\n' | sort -u) \
        --query 'Vpcs[].{
            Name:Tags[?Key==`Name`].Value | [0],
            VPC_ID:VpcId,
            CIDR:CidrBlock
        }' \
        --output table

fi

echo "======================================================================================="
echo

}

# ============================================================
# EXECUTE FUNCTIONS
# ============================================================

echo "Collecting hardware and software information..."

hardware_platform > "$LOG_FILE" 2>&1

hardware_plat_details >> "$LOG_FILE" 2>&1

hardware_os >> "$LOG_FILE" 2>&1

if ! command -v aws >/dev/null 2>&1; then

    echo "ERROR: AWS CLI is not installed." >> "$LOG_FILE"
    echo "ERROR: AWS CLI is not installed."
    echo "Log file: $LOG_FILE"
    exit 1

fi

echo "Detecting EC2 instance and AWS region..."

if ! detect_ec2 >> "$LOG_FILE" 2>&1; then

    echo "ERROR: Unable to retrieve EC2 metadata." >> "$LOG_FILE"
    echo "ERROR: Unable to retrieve EC2 metadata."
    echo "Log file: $LOG_FILE"
    exit 1

fi

echo "Instance ID: $INSTANCE_ID"
echo "AWS Region: $REGION"

echo "Collecting EC2 instance information..."
ec2_instance >> "$LOG_FILE" 2>&1

echo "Collecting attached network interfaces..."
network_interfaces >> "$LOG_FILE" 2>&1

echo "Collecting associated subnets..."
subnets >> "$LOG_FILE" 2>&1

echo "Collecting associated security groups..."
security_groups >> "$LOG_FILE" 2>&1

echo "Collecting associated key pair..."
key_pair >> "$LOG_FILE" 2>&1

echo "Collecting associated VPC information..."
vpc_info >> "$LOG_FILE" 2>&1

echo "=======================================================================================" >> "$LOG_FILE"
echo "RESOURCE DISCOVERY FINISHED" >> "$LOG_FILE"
echo "Completion Time: $(date)" >> "$LOG_FILE"
echo "=======================================================================================" >> "$LOG_FILE"

echo
chmod 755 $LOG_FILE
echo "Resource discovery finished."
echo "Log file: $LOG_FILE"
echo
