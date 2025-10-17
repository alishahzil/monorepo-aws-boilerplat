#!/bin/bash

# AWS Deployment Script - Free Tier Optimized
# Extracted from DEPLOYMENT.md for direct execution

set -e  # Exit on any error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to print colored output
print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

echo "=========================================="
echo "AWS Fullstack Deployment - Free Tier"
echo "=========================================="

# Check prerequisites
echo "Checking prerequisites..."

if ! command -v aws &> /dev/null; then
    echo "Error: AWS CLI is not installed"
    exit 1
fi

if ! command -v docker &> /dev/null; then
    echo "Error: Docker is not installed"
    exit 1
fi

# Check AWS credentials
if ! aws sts get-caller-identity &> /dev/null; then
    echo "Error: AWS credentials not configured"
    exit 1
fi

echo "Prerequisites check passed!"
echo ""

# Step 1: Set Up Environment Variables
echo "Step 1: Setting up environment variables..."

# Set AWS region
export AWS_REGION=us-east-1

# Get AWS Account ID
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

# Get default VPC ID
export VPC_ID=$(aws ec2 describe-vpcs --filters "Name=isDefault,Values=true" --query 'Vpcs[0].VpcId' --output text)

# Get default subnets
export SUBNET_IDS=$(aws ec2 describe-subnets --filters "Name=default-for-az,Values=true" --query 'Subnets[*].SubnetId' --output text)
export SUBNET_IDS_ARRAY=($SUBNET_IDS)

# Initialize security group variables (will be set after creation)
export ALB_SG=""
export ECS_SG=""
export RDS_SG=""
export REDIS_SG=""

# Initialize service endpoint variables (will be set after creation)
export RDS_ENDPOINT=""
export REDIS_ENDPOINT=""
export EMAIL_QUEUE_URL=""
export DLQ_URL=""
export BUCKET_NAME=""
export ALB_DNS=""
export ALB_ARN=""
export FRONTEND_TG_ARN=""
export BACKEND_TG_ARN=""
export CF_DISTRIBUTION=""

echo "Environment variables initialized"
echo "Account ID: $ACCOUNT_ID"
echo "VPC ID: $VPC_ID"
echo "Subnets: $SUBNET_IDS"
echo ""

# Step 2: Verify Default VPC
echo "Step 2: Verifying default VPC and subnets..."
echo "Using Default VPC: $VPC_ID"
aws ec2 describe-subnets --filters "Name=default-for-az,Values=true" --query 'Subnets[*].[SubnetId,AvailabilityZone]' --output table
echo ""

# Step 3: Create Security Groups
echo "Step 3: Creating security groups..."

# Function to create security group or get existing one
create_or_get_security_group() {
    local group_name=$1
    local description=$2
    local vpc_id=$3
    
    # Check if security group already exists
    local existing_sg=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=$group_name" --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
    
    if [ "$existing_sg" != "None" ] && [ "$existing_sg" != "" ]; then
        print_status "Security group '$group_name' already exists: $existing_sg"
        echo $existing_sg
    else
        print_status "Creating security group '$group_name'..."
        aws ec2 create-security-group \
          --group-name $group_name \
          --description "$description" \
          --vpc-id $vpc_id > /dev/null
        
        local new_sg=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=$group_name" --query 'SecurityGroups[0].GroupId' --output text)
        print_status "Created security group '$group_name': $new_sg"
        echo $new_sg
    fi
}

# Function to add ingress rule if it doesn't exist
add_ingress_rule() {
    local group_id=$1
    local protocol=$2
    local port=$3
    local source=$4
    local source_type=$5  # "cidr" or "source-group"
    
    # Try to add the rule, ignore if it already exists
    if [ "$source_type" = "cidr" ]; then
        aws ec2 authorize-security-group-ingress \
          --group-id $group_id \
          --protocol $protocol \
          --port $port \
          --cidr $source 2>/dev/null || echo "Ingress rule already exists for $group_id:$port"
    else
        aws ec2 authorize-security-group-ingress \
          --group-id $group_id \
          --protocol $protocol \
          --port $port \
          --source-group $source 2>/dev/null || echo "Ingress rule already exists for $group_id:$port"
    fi
}

# ALB Security Group (Free Tier)
ALB_SG_OUTPUT=$(create_or_get_security_group "fullstack-alb-sg" "Security group for ALB - Free Tier" $VPC_ID)
export ALB_SG=$(echo "$ALB_SG_OUTPUT" | tail -n 1)

add_ingress_rule $ALB_SG tcp 80 "0.0.0.0/0" "cidr"
add_ingress_rule $ALB_SG tcp 443 "0.0.0.0/0" "cidr"

# ECS Security Group (Free Tier)
ECS_SG_OUTPUT=$(create_or_get_security_group "fullstack-ecs-sg" "Security group for ECS tasks - Free Tier" $VPC_ID)
export ECS_SG=$(echo "$ECS_SG_OUTPUT" | tail -n 1)

add_ingress_rule $ECS_SG tcp "3000-3002" $ALB_SG "source-group"

# RDS Security Group (Free Tier)
RDS_SG_OUTPUT=$(create_or_get_security_group "fullstack-rds-sg" "Security group for RDS - Free Tier" $VPC_ID)
export RDS_SG=$(echo "$RDS_SG_OUTPUT" | tail -n 1)

add_ingress_rule $RDS_SG tcp 5432 $ECS_SG "source-group"

# Redis Security Group (Free Tier)
REDIS_SG_OUTPUT=$(create_or_get_security_group "fullstack-redis-sg" "Security group for Redis - Free Tier" $VPC_ID)
export REDIS_SG=$(echo "$REDIS_SG_OUTPUT" | tail -n 1)

add_ingress_rule $REDIS_SG tcp 6379 $ECS_SG "source-group"

# Validate security group IDs
validate_sg_id() {
    local sg_id=$1
    local sg_name=$2
    
    if [[ ! $sg_id =~ ^sg-[0-9a-f]{8,17}$ ]]; then
        print_error "Invalid security group ID for $sg_name: '$sg_id'"
        exit 1
    fi
}

validate_sg_id "$ALB_SG" "ALB"
validate_sg_id "$ECS_SG" "ECS"
validate_sg_id "$RDS_SG" "RDS"
validate_sg_id "$REDIS_SG" "Redis"

print_status "Security groups validated successfully:"
echo "ALB SG: $ALB_SG"
echo "ECS SG: $ECS_SG" 
echo "RDS SG: $RDS_SG"
echo "Redis SG: $REDIS_SG"
echo ""

# Function to wait for RDS with progress updates
wait_for_rds_with_progress() {
    local instance_id=$1
    local max_wait_time=1800  # 30 minutes
    local wait_interval=30    # Check every 30 seconds
    local elapsed_time=0
    
    while [ $elapsed_time -lt $max_wait_time ]; do
        local status=$(aws rds describe-db-instances --db-instance-identifier $instance_id --query 'DBInstances[0].DBInstanceStatus' --output text 2>/dev/null)
        
        if [ "$status" = "available" ]; then
            print_status "RDS instance is now available!"
            return 0
        fi
        
        local minutes=$((elapsed_time / 60))
        local seconds=$((elapsed_time % 60))
        printf "\r[%02d:%02d] RDS Status: %-15s (waiting...)" $minutes $seconds "$status"
        
        sleep $wait_interval
        elapsed_time=$((elapsed_time + wait_interval))
    done
    
    echo ""
    print_error "RDS instance did not become available within $((max_wait_time / 60)) minutes"
    print_warning "You can continue monitoring in AWS Console and run the script again later"
    exit 1
}

# Function to wait for ElastiCache with progress updates
wait_for_elasticache_with_progress() {
    local cluster_id=$1
    local max_wait_time=900   # 15 minutes
    local wait_interval=30    # Check every 30 seconds
    local elapsed_time=0
    
    while [ $elapsed_time -lt $max_wait_time ]; do
        local status=$(aws elasticache describe-cache-clusters --cache-cluster-id $cluster_id --query 'CacheClusters[0].CacheClusterStatus' --output text 2>/dev/null)
        
        if [ "$status" = "available" ]; then
            print_status "ElastiCache cluster is now available!"
            return 0
        fi
        
        local minutes=$((elapsed_time / 60))
        local seconds=$((elapsed_time % 60))
        printf "\r[%02d:%02d] ElastiCache Status: %-15s (waiting...)" $minutes $seconds "$status"
        
        sleep $wait_interval
        elapsed_time=$((elapsed_time + wait_interval))
    done
    
    echo ""
    print_error "ElastiCache cluster did not become available within $((max_wait_time / 60)) minutes"
    print_warning "You can continue monitoring in AWS Console and run the script again later"
    exit 1
}

# Step 4: Database and Cache Setup
echo "Step 4: Setting up database and cache..."

# Function to create DB subnet group or get existing one
create_or_get_db_subnet_group() {
    local group_name=$1
    local description=$2
    local subnet_ids=$3
    
    # Check if DB subnet group already exists
    local existing_group=$(aws rds describe-db-subnet-groups --db-subnet-group-name $group_name --query 'DBSubnetGroups[0].DBSubnetGroupName' --output text 2>/dev/null)
    
    if [ "$existing_group" != "None" ] && [ "$existing_group" != "" ]; then
        echo "DB subnet group '$group_name' already exists"
    else
        echo "Creating DB subnet group '$group_name'..."
        aws rds create-db-subnet-group \
          --db-subnet-group-name $group_name \
          --db-subnet-group-description "$description" \
          --subnet-ids $subnet_ids
        echo "Created DB subnet group '$group_name'"
    fi
}

# Function to create RDS instance or get existing one
create_or_get_rds_instance() {
    local instance_id=$1
    
    # Check if RDS instance already exists
    local existing_instance=$(aws rds describe-db-instances --db-instance-identifier $instance_id --query 'DBInstances[0].DBInstanceIdentifier' --output text 2>/dev/null)
    
    if [ "$existing_instance" != "None" ] && [ "$existing_instance" != "" ]; then
        echo "RDS instance '$instance_id' already exists"
        local instance_status=$(aws rds describe-db-instances --db-instance-identifier $instance_id --query 'DBInstances[0].DBInstanceStatus' --output text)
        echo "Instance status: $instance_status"
        
        if [ "$instance_status" != "available" ]; then
            echo "Waiting for RDS instance to be available (current status: $instance_status)..."
            wait_for_rds_with_progress $instance_id
        fi
    else
        # Get available PostgreSQL versions and select a suitable one
        echo "Getting available PostgreSQL versions..."
        
        # Try to find a suitable PostgreSQL version (prefer 15.x, then 14.x, then 13.x)
        POSTGRES_VERSION=""
        for version in "15.7" "15.6" "15.5" "15.3" "14.12" "14.11" "14.10" "14.9" "13.15" "13.14"; do
            if aws rds describe-db-engine-versions --engine postgres --engine-version $version --query 'DBEngineVersions[0].EngineVersion' --output text 2>/dev/null | grep -q $version; then
                POSTGRES_VERSION=$version
                echo "Found available PostgreSQL version: $POSTGRES_VERSION"
                break
            fi
        done
        
        # If no specific version found, get the latest available
        if [ "$POSTGRES_VERSION" == "" ]; then
            POSTGRES_VERSION=$(aws rds describe-db-engine-versions --engine postgres --query 'DBEngineVersions[0].EngineVersion' --output text)
            echo "Using latest available PostgreSQL version: $POSTGRES_VERSION"
        fi
        echo "Creating RDS PostgreSQL instance (this may take several minutes)..."
        
        aws rds create-db-instance \
          --db-instance-identifier $instance_id \
          --db-instance-class db.t3.micro \
          --engine postgres \
          --engine-version $POSTGRES_VERSION \
          --master-username postgres \
          --master-user-password "YourSecurePassword123!" \
          --allocated-storage 20 \
          --max-allocated-storage 100 \
          --storage-type gp2 \
          --vpc-security-group-ids $RDS_SG \
          --db-subnet-group-name fullstack-db-subnet-group \
          --backup-retention-period 7 \
          --storage-encrypted \
          --no-multi-az \
          --no-deletion-protection \
          --publicly-accessible
        
        echo "Waiting for RDS instance to be available (this can take 10-20 minutes)..."
        echo "You can check progress in AWS Console: RDS > Databases > fullstack-postgres"
        
        # Wait with progress updates
        wait_for_rds_with_progress $instance_id
    fi
}

# Function to create cache subnet group or get existing one
create_or_get_cache_subnet_group() {
    local group_name=$1
    local description=$2
    local subnet_ids=$3
    
    # Check if cache subnet group already exists
    local existing_group=$(aws elasticache describe-cache-subnet-groups --cache-subnet-group-name $group_name --query 'CacheSubnetGroups[0].CacheSubnetGroupName' --output text 2>/dev/null)
    
    if [ "$existing_group" != "None" ] && [ "$existing_group" != "" ]; then
        echo "Cache subnet group '$group_name' already exists"
    else
        echo "Creating cache subnet group '$group_name'..."
        aws elasticache create-cache-subnet-group \
          --cache-subnet-group-name $group_name \
          --cache-subnet-group-description "$description" \
          --subnet-ids $subnet_ids
        echo "Created cache subnet group '$group_name'"
    fi
}

# Function to create Redis cluster or get existing one
create_or_get_redis_cluster() {
    local cluster_id=$1
    
    # Check if Redis cluster already exists
    local existing_cluster=$(aws elasticache describe-cache-clusters --cache-cluster-id $cluster_id --query 'CacheClusters[0].CacheClusterId' --output text 2>/dev/null)
    
    if [ "$existing_cluster" != "None" ] && [ "$existing_cluster" != "" ]; then
        echo "Redis cluster '$cluster_id' already exists"
        local cluster_status=$(aws elasticache describe-cache-clusters --cache-cluster-id $cluster_id --query 'CacheClusters[0].CacheClusterStatus' --output text)
        echo "Cluster status: $cluster_status"
        
        if [ "$cluster_status" != "available" ]; then
            echo "Waiting for Redis cluster to be available (current status: $cluster_status)..."
            wait_for_elasticache_with_progress $cluster_id
        fi
    else
        # Get available Redis version
        echo "Getting available Redis versions..."
        REDIS_VERSION=""
        for version in "7.0" "6.2" "6.0"; do
            if aws elasticache describe-cache-engine-versions --engine redis --engine-version $version --query 'CacheEngineVersions[0].EngineVersion' --output text 2>/dev/null | grep -q $version; then
                REDIS_VERSION=$version
                echo "Found available Redis version: $REDIS_VERSION"
                break
            fi
        done
        
        # If no specific version found, get the latest available
        if [ "$REDIS_VERSION" == "" ]; then
            REDIS_VERSION=$(aws elasticache describe-cache-engine-versions --engine redis --query 'CacheEngineVersions[0].EngineVersion' --output text)
            echo "Using latest available Redis version: $REDIS_VERSION"
        fi
        
        echo "Creating Redis instance..."
        aws elasticache create-cache-cluster \
          --cache-cluster-id $cluster_id \
          --cache-node-type cache.t3.micro \
          --engine redis \
          --engine-version $REDIS_VERSION \
          --port 6379 \
          --cache-subnet-group-name fullstack-redis-subnet-group \
          --security-group-ids $REDIS_SG \
          --num-cache-nodes 1
        
        echo "Waiting for Redis cluster to be available (this can take 5-15 minutes)..."
        echo "You can check progress in AWS Console: ElastiCache > Redis clusters > fullstack-redis"
        wait_for_elasticache_with_progress $cluster_id
    fi
}

# Create or get DB subnet group
create_or_get_db_subnet_group "fullstack-db-subnet-group" "Subnet group for fullstack DB - Free Tier" "$SUBNET_IDS"

# Create or get RDS instance
create_or_get_rds_instance "fullstack-postgres"

# Get RDS endpoint and export it
export RDS_ENDPOINT=$(aws rds describe-db-instances --db-instance-identifier fullstack-postgres --query 'DBInstances[0].Endpoint.Address' --output text)
echo "RDS Endpoint: $RDS_ENDPOINT"

# Create or get cache subnet group
create_or_get_cache_subnet_group "fullstack-redis-subnet-group" "Subnet group for Redis - Free Tier" "$SUBNET_IDS"

# Create or get Redis cluster
create_or_get_redis_cluster "fullstack-redis"

# Get Redis endpoint and export it
export REDIS_ENDPOINT=$(aws elasticache describe-cache-clusters --cache-cluster-id fullstack-redis --show-cache-node-info --query 'CacheClusters[0].CacheNodes[0].Endpoint.Address' --output text)
echo "Redis Endpoint: $REDIS_ENDPOINT"
echo ""

# Step 5: SQS and SES Setup
echo "Step 5: Setting up SQS and SES..."

# Create or get SQS queues
echo "Setting up SQS queues..."

# Create email queue
print_status "Checking/creating email queue..."
echo "Debug: Checking if queue exists..."

# Try to get existing queue URL with timeout
EMAIL_QUEUE_URL=""
if timeout 30 aws sqs get-queue-url --queue-name fullstack-email-queue --query 'QueueUrl' --output text 2>/dev/null; then
    EMAIL_QUEUE_URL=$(aws sqs get-queue-url --queue-name fullstack-email-queue --query 'QueueUrl' --output text 2>/dev/null)
    echo "Debug: Found existing queue: $EMAIL_QUEUE_URL"
fi

if [ "$EMAIL_QUEUE_URL" == "None" ] || [ "$EMAIL_QUEUE_URL" == "" ]; then
    print_status "Creating SQS queue 'fullstack-email-queue'..."
    echo "Debug: Creating new queue..."
    
    if aws sqs create-queue --queue-name fullstack-email-queue; then
        echo "Debug: Queue creation command completed"
        sleep 2  # Give AWS a moment to propagate
        EMAIL_QUEUE_URL=$(aws sqs get-queue-url --queue-name fullstack-email-queue --query 'QueueUrl' --output text)
        print_status "Created SQS queue 'fullstack-email-queue'"
        echo "Debug: New queue URL: $EMAIL_QUEUE_URL"
    else
        print_error "Failed to create SQS queue"
        exit 1
    fi
else
    print_status "SQS queue 'fullstack-email-queue' already exists"
fi

export EMAIL_QUEUE_URL

# Create dead letter queue
print_status "Checking/creating dead letter queue..."
echo "Debug: Checking if DLQ exists..."

# Try to get existing DLQ URL with timeout
DLQ_URL=""
if timeout 30 aws sqs get-queue-url --queue-name fullstack-email-dlq --query 'QueueUrl' --output text 2>/dev/null; then
    DLQ_URL=$(aws sqs get-queue-url --queue-name fullstack-email-dlq --query 'QueueUrl' --output text 2>/dev/null)
    echo "Debug: Found existing DLQ: $DLQ_URL"
fi

if [ "$DLQ_URL" == "None" ] || [ "$DLQ_URL" == "" ]; then
    print_status "Creating SQS queue 'fullstack-email-dlq'..."
    echo "Debug: Creating new DLQ..."
    
    if aws sqs create-queue --queue-name fullstack-email-dlq; then
        echo "Debug: DLQ creation command completed"
        sleep 2  # Give AWS a moment to propagate
        DLQ_URL=$(aws sqs get-queue-url --queue-name fullstack-email-dlq --query 'QueueUrl' --output text)
        print_status "Created SQS queue 'fullstack-email-dlq'"
        echo "Debug: New DLQ URL: $DLQ_URL"
    else
        print_error "Failed to create DLQ"
        exit 1
    fi
else
    print_status "SQS queue 'fullstack-email-dlq' already exists"
fi

export DLQ_URL

# Set up redrive policy
print_status "Setting up redrive policy..."
DLQ_ARN=$(aws sqs get-queue-attributes --queue-url "$DLQ_URL" --attribute-names QueueArn --query 'Attributes.QueueArn' --output text)

if [ "$DLQ_ARN" != "None" ] && [ "$DLQ_ARN" != "" ]; then
    aws sqs set-queue-attributes \
      --queue-url "$EMAIL_QUEUE_URL" \
      --attributes "RedrivePolicy={\"deadLetterTargetArn\":\"$DLQ_ARN\",\"maxReceiveCount\":3}" \
      2>/dev/null || print_warning "Redrive policy may already be set"
    print_status "Redrive policy configured"
else
    print_warning "Could not get DLQ ARN, skipping redrive policy setup"
fi

# Validate queue URLs
if [[ $EMAIL_QUEUE_URL =~ ^https://.*\.amazonaws\.com/.* ]]; then
    print_status "Email Queue URL: $EMAIL_QUEUE_URL"
else
    print_error "Invalid Email Queue URL: '$EMAIL_QUEUE_URL'"
    exit 1
fi

if [[ $DLQ_URL =~ ^https://.*\.amazonaws\.com/.* ]]; then
    print_status "DLQ URL: $DLQ_URL"
else
    print_error "Invalid DLQ URL: '$DLQ_URL'"
    exit 1
fi

# SES setup (requires manual email verification)
echo "Setting up SES (you'll need to verify your email manually)..."
echo "Please verify your email address in the AWS SES console after this script completes."
echo ""

# Step 6: ECR Repositories
echo "Step 6: Creating ECR repositories..."

# Create ECR repositories (Free Tier includes 500MB storage)
aws ecr create-repository --repository-name fullstack/backend || echo "Repository may already exist"
aws ecr create-repository --repository-name fullstack/frontend || echo "Repository may already exist"
aws ecr create-repository --repository-name fullstack/email-service || echo "Repository may already exist"

# Get login token
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin $ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com

echo "ECR repositories created. Account ID: $ACCOUNT_ID"
echo ""

echo "=========================================="
echo "DEPLOYMENT SCRIPT COMPLETED SUCCESSFULLY!"
echo "=========================================="
echo ""
echo "Next steps:"
echo "1. Build and push your Docker images using the commands in DEPLOYMENT.md Step 6"
echo "2. Create ECS task definitions and services using the commands in DEPLOYMENT.md Steps 7-9"
echo "3. Set up the Application Load Balancer using DEPLOYMENT.md Step 8"
echo "4. Configure CloudFront distribution using DEPLOYMENT.md Step 10"
echo ""
echo "Important endpoints created:"
echo "RDS Endpoint: $RDS_ENDPOINT"
echo "Redis Endpoint: $REDIS_ENDPOINT"
echo "Email Queue URL: $EMAIL_QUEUE_URL"
echo ""
echo "Security Groups:"
echo "ALB SG: $ALB_SG"
echo "ECS SG: $ECS_SG"
echo "RDS SG: $RDS_SG"
echo "Redis SG: $REDIS_SG"
echo ""
echo "Save these values for the next steps!"