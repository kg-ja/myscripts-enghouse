#!/bin/bash

set -euo pipefail

export AWS_PAGER=""

REGION="${1:-us-east-1}"

echo "============================================"
echo "AWS RESOURCE DISCOVERY"
echo "Region: $REGION"
echo "Date: $(date)"
echo "============================================"

echo ""
echo "********** AVAILABILITY ZONES **********"

aws ec2 describe-availability-zones \
    --region "$REGION" \
    --query 'AvailabilityZones[].{
        Name:ZoneName,
        ID:ZoneId,
        State:State
    }' \
    --output table

echo ""
echo "********** VPCs **********"

aws ec2 describe-vpcs \
    --region "$REGION" \
    --query 'Vpcs[].{
        Name:Tags[?Key==`Name`].Value | [0],
        VPC_ID:VpcId,
        CIDR:CidrBlock
    }' \
    --output table

echo ""
echo "********** SUBNETS **********"

aws ec2 describe-subnets \
    --region "$REGION" \
    --query 'Subnets[].{
        Name:Tags[?Key==`Name`].Value | [0],
        Subnet_ID:SubnetId,
        AZ:AvailabilityZone,
        VPC_ID:VpcId,
        CIDR:CidrBlock
    }' \
    --output table

echo ""
echo "********** SECURITY GROUPS **********"

aws ec2 describe-security-groups \
    --region "$REGION" \
    --query 'SecurityGroups[].{
        Name:Tags[?Key==`Name`].Value | [0],
        Group_Name:GroupName,
        Group_ID:GroupId,
        VPC_ID:VpcId
    }' \
    --output table

echo ""
echo "********** KEY PAIRS **********"

aws ec2 describe-key-pairs \
    --region "$REGION" \
    --query 'KeyPairs[].{
        Name:KeyName,
        Key_ID:KeyPairId,
        Type:KeyType
    }' \
    --output table

echo ""
echo "********** NETWORK INTERFACES **********"

aws ec2 describe-network-interfaces \
    --region "$REGION" \
    --query 'NetworkInterfaces[].{
        Name:Tags[?Key==`Name`].Value | [0],
        ENI_ID:NetworkInterfaceId,
        Description:Description,
        Private_IP:PrivateIpAddress,
        Subnet_ID:SubnetId,
        AZ:AvailabilityZone,
        Instance_ID:Attachment.InstanceId,
        Status:Status
    }' \
    --output table

echo ""
echo "============================================"
echo "AWS RESOURCE DISCOVERY COMPLETED"
echo "============================================"