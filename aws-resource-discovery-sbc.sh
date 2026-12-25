
#!/bin/bash

export AWS_PAGER=""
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

LOG_FILE="/tmp/aws-resource-discovery-$HOST_NAME-$IP_VM-$IP_HW-${bn_software}-${bn_osversion}$(date +"%Y_%m_%d_%I_%M_%p").txt"

# ============================================================
# HARDWARE AND SOFTWARE INFORMATION
# ============================================================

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

echo "1. HARDWARE BASIC INFO"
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
        Description:Description,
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
        Description:Description,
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

system_information > "$LOG_FILE" 2>&1

hardware_platform >> "$LOG_FILE" 2>&1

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

echo "Collecting associated VPC information..."
vpc_info >> "$LOG_FILE" 2>&1

echo "Collecting associated subnets..."
subnets >> "$LOG_FILE" 2>&1

echo "Collecting attached network interfaces..."
network_interfaces >> "$LOG_FILE" 2>&1


echo "Collecting associated security groups..."
security_groups >> "$LOG_FILE" 2>&1

echo "Collecting associated key pair..."
key_pair >> "$LOG_FILE" 2>&1

echo "=======================================================================================" >> "$LOG_FILE"
echo "RESOURCE DISCOVERY FINISHED" >> "$LOG_FILE"
echo "Completion Time: $(date)" >> "$LOG_FILE"
echo "=======================================================================================" >> "$LOG_FILE"

echo
chmod 755 $LOG_FILE
echo "Resource discovery finished."
echo "Log file: $LOG_FILE"
echo
