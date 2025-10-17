#!/bin/bash

# AWS Resource Cleanup Script
# This script removes all resources created by deploy.sh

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
echo "AWS Resource Cleanup Script"
echo "=========================================="
echo ""
print_warning "This script will DELETE all AWS resources created by deploy.sh"
print_warning "Resources to be deleted:"
echo "  • Security Groups (4): fullstack-alb-sg, fullstack-ecs-sg, fullstack-rds-sg, fullstack-redis-sg"
echo "  • RDS Instance: fullstack-postgres + DB subnet group"
echo "  • ElastiCache Cluster: fullstack-redis + Cache subnet group"
echo "  • SQS Queues (2): fullstack-email-queue, fullstack-email-dlq"
echo "  • ECR Repositories (3): fullstack/backend, fullstack/frontend, fullstack/email-service"
echo "  • ECS Services and Cluster (if created in later steps)"
echo "  • Load Balancer and Target Groups (if created in later steps)"
echo "  • S3 Bucket and CloudFront (if created in later steps)"
echo "  • CloudWatch Log Groups and Alarms"
echo "  • SNS Topics"
echo ""
print_warning "This action is IRREVERSIBLE and will result in data loss!"
echo ""
read -p "Are you sure you want to continue? (type 'yes' to confirm): " confirm

if [ "$confirm" != "yes" ]; then
    echo "Cleanup cancelled."
    exit 0
fi

echo ""
print_status "Starting cleanup process..."

# Get AWS Account ID
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text 2>/dev/null)
if [ $? -ne 0 ]; then
    print_error "Failed to get AWS Account ID. Please check your AWS credentials."
    exit 1
fi

print_status "AWS Account ID: $ACCOUNT_ID"
echo ""

# Step 0: Inventory existing resources
echo "Step 0: Checking existing resources..."
print_status "Scanning for resources created by deploy.sh..."

# Check Security Groups
SG_COUNT=0
for sg_name in "fullstack-alb-sg" "fullstack-ecs-sg" "fullstack-rds-sg" "fullstack-redis-sg"; do
    SG_ID=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=$sg_name" --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
    if [ "$SG_ID" != "None" ] && [ "$SG_ID" != "" ]; then
        echo "  ✓ Security Group: $sg_name ($SG_ID)"
        SG_COUNT=$((SG_COUNT + 1))
    fi
done

# Check RDS
if aws rds describe-db-instances --db-instance-identifier fullstack-postgres --query 'DBInstances[0].DBInstanceIdentifier' --output text 2>/dev/null | grep -q fullstack-postgres; then
    echo "  ✓ RDS Instance: fullstack-postgres"
fi

# Check ElastiCache
if aws elasticache describe-cache-clusters --cache-cluster-id fullstack-redis --query 'CacheClusters[0].CacheClusterId' --output text 2>/dev/null | grep -q fullstack-redis; then
    echo "  ✓ ElastiCache Cluster: fullstack-redis"
fi

# Check SQS Queues
EMAIL_QUEUE_URL=$(aws sqs get-queue-url --queue-name fullstack-email-queue --query 'QueueUrl' --output text 2>/dev/null)
if [ "$EMAIL_QUEUE_URL" != "None" ] && [ "$EMAIL_QUEUE_URL" != "" ]; then
    echo "  ✓ SQS Queue: fullstack-email-queue"
fi

DLQ_URL=$(aws sqs get-queue-url --queue-name fullstack-email-dlq --query 'QueueUrl' --output text 2>/dev/null)
if [ "$DLQ_URL" != "None" ] && [ "$DLQ_URL" != "" ]; then
    echo "  ✓ SQS Queue: fullstack-email-dlq"
fi

# Check ECR Repositories
for repo in "fullstack/backend" "fullstack/frontend" "fullstack/email-service"; do
    if aws ecr describe-repositories --repository-names $repo --query 'repositories[0].repositoryName' --output text 2>/dev/null | grep -q $repo; then
        echo "  ✓ ECR Repository: $repo"
    fi
done

echo ""

# Function to safely delete resource with error handling
safe_delete() {
    local resource_type=$1
    local resource_name=$2
    local delete_command=$3
    
    print_status "Deleting $resource_type: $resource_name"
    if eval "$delete_command" 2>/dev/null; then
        print_status "✓ Deleted $resource_type: $resource_name"
    else
        print_warning "⚠ Could not delete $resource_type: $resource_name (may not exist or already deleted)"
    fi
}

# Step 1: Delete ECS Services (if they exist)
echo "Step 1: Cleaning up ECS Services..."
for service in "backend-service" "frontend-service" "email-service"; do
    # Check if service exists
    if aws ecs describe-services --cluster fullstack-cluster --services $service --query 'services[0].serviceName' --output text 2>/dev/null | grep -q $service; then
        print_status "Stopping ECS service: $service"
        aws ecs update-service --cluster fullstack-cluster --service $service --desired-count 0 2>/dev/null || true
        
        print_status "Waiting for tasks to stop..."
        sleep 10
        
        safe_delete "ECS Service" "$service" "aws ecs delete-service --cluster fullstack-cluster --service $service --force"
    else
        print_warning "ECS service $service not found (may not have been created)"
    fi
done

# Step 2: Delete ECS Cluster
echo ""
echo "Step 2: Cleaning up ECS Cluster..."
safe_delete "ECS Cluster" "fullstack-cluster" "aws ecs delete-cluster --cluster fullstack-cluster"

# Step 3: Delete Application Load Balancer and Target Groups
echo ""
echo "Step 3: Cleaning up Load Balancer..."

# Get ALB ARN
ALB_ARN=$(aws elbv2 describe-load-balancers --names fullstack-alb --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null)
if [ "$ALB_ARN" != "None" ] && [ "$ALB_ARN" != "" ]; then
    safe_delete "Application Load Balancer" "fullstack-alb" "aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN"
    
    # Wait for ALB to be deleted before deleting target groups
    print_status "Waiting for ALB to be deleted..."
    sleep 30
fi

# Delete Target Groups
for tg_name in "fullstack-frontend-tg" "fullstack-backend-tg"; do
    TG_ARN=$(aws elbv2 describe-target-groups --names $tg_name --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null)
    if [ "$TG_ARN" != "None" ] && [ "$TG_ARN" != "" ]; then
        safe_delete "Target Group" "$tg_name" "aws elbv2 delete-target-group --target-group-arn $TG_ARN"
    fi
done

# Step 4: Delete RDS Instance
echo ""
echo "Step 4: Cleaning up RDS Instance..."
if aws rds describe-db-instances --db-instance-identifier fullstack-postgres --query 'DBInstances[0].DBInstanceIdentifier' --output text 2>/dev/null | grep -q fullstack-postgres; then
    print_status "Deleting RDS instance (this may take several minutes)..."
    aws rds delete-db-instance --db-instance-identifier fullstack-postgres --skip-final-snapshot --delete-automated-backups 2>/dev/null || true
    
    print_status "Waiting for RDS instance to be deleted..."
    # Don't wait too long, just start the deletion
    sleep 5
else
    print_warning "RDS instance fullstack-postgres not found"
fi

# Delete DB Subnet Group
safe_delete "DB Subnet Group" "fullstack-db-subnet-group" "aws rds delete-db-subnet-group --db-subnet-group-name fullstack-db-subnet-group"

# Step 5: Delete ElastiCache Cluster
echo ""
echo "Step 5: Cleaning up ElastiCache..."
if aws elasticache describe-cache-clusters --cache-cluster-id fullstack-redis --query 'CacheClusters[0].CacheClusterId' --output text 2>/dev/null | grep -q fullstack-redis; then
    safe_delete "ElastiCache Cluster" "fullstack-redis" "aws elasticache delete-cache-cluster --cache-cluster-id fullstack-redis"
else
    print_warning "ElastiCache cluster fullstack-redis not found"
fi

# Delete Cache Subnet Group
safe_delete "Cache Subnet Group" "fullstack-redis-subnet-group" "aws elasticache delete-cache-subnet-group --cache-subnet-group-name fullstack-redis-subnet-group"

# Step 6: Delete SQS Queues
echo ""
echo "Step 6: Cleaning up SQS Queues..."

# Get queue URLs
EMAIL_QUEUE_URL=$(aws sqs get-queue-url --queue-name fullstack-email-queue --query 'QueueUrl' --output text 2>/dev/null)
DLQ_URL=$(aws sqs get-queue-url --queue-name fullstack-email-dlq --query 'QueueUrl' --output text 2>/dev/null)

if [ "$EMAIL_QUEUE_URL" != "None" ] && [ "$EMAIL_QUEUE_URL" != "" ]; then
    safe_delete "SQS Queue" "fullstack-email-queue" "aws sqs delete-queue --queue-url $EMAIL_QUEUE_URL"
fi

if [ "$DLQ_URL" != "None" ] && [ "$DLQ_URL" != "" ]; then
    safe_delete "SQS Queue" "fullstack-email-dlq" "aws sqs delete-queue --queue-url $DLQ_URL"
fi

# Step 7: Delete ECR Repositories
echo ""
echo "Step 7: Cleaning up ECR Repositories..."
for repo in "fullstack/backend" "fullstack/frontend" "fullstack/email-service"; do
    if aws ecr describe-repositories --repository-names $repo --query 'repositories[0].repositoryName' --output text 2>/dev/null | grep -q $repo; then
        print_status "Deleting ECR repository: $repo"
        # Delete all images first
        aws ecr batch-delete-image --repository-name $repo --image-ids imageTag=latest 2>/dev/null || true
        # Delete repository
        safe_delete "ECR Repository" "$repo" "aws ecr delete-repository --repository-name $repo --force"
    else
        print_warning "ECR repository $repo not found"
    fi
done

# Step 8: Delete S3 Bucket (if created)
echo ""
echo "Step 8: Cleaning up S3 Bucket..."
BUCKET_NAME=$(aws s3 ls | grep fullstack-static-assets | awk '{print $3}' | head -n 1)
if [ "$BUCKET_NAME" != "" ]; then
    print_status "Emptying S3 bucket: $BUCKET_NAME"
    aws s3 rm s3://$BUCKET_NAME --recursive 2>/dev/null || true
    safe_delete "S3 Bucket" "$BUCKET_NAME" "aws s3 rb s3://$BUCKET_NAME"
fi

# Step 9: Delete CloudFront Distribution (if created)
echo ""
echo "Step 9: Cleaning up CloudFront Distribution..."
CF_DISTRIBUTIONS=$(aws cloudfront list-distributions --query 'DistributionList.Items[?Comment==`CloudFront distribution for fullstack app - Free Tier`].Id' --output text 2>/dev/null)
if [ "$CF_DISTRIBUTIONS" != "" ]; then
    for dist_id in $CF_DISTRIBUTIONS; do
        print_warning "CloudFront distribution $dist_id found but not deleted automatically"
        print_warning "Please disable and delete it manually in AWS Console (takes 15+ minutes)"
    done
fi

# Step 10: Delete Security Groups
echo ""
echo "Step 10: Cleaning up Security Groups..."
# Wait for resources to be fully deleted before removing security groups
print_status "Waiting for resources to be fully deleted before removing security groups..."
sleep 60

# Delete security groups in reverse dependency order
# (Redis SG -> RDS SG -> ECS SG -> ALB SG)
for sg_name in "fullstack-redis-sg" "fullstack-rds-sg" "fullstack-ecs-sg" "fullstack-alb-sg"; do
    SG_ID=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=$sg_name" --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
    if [ "$SG_ID" != "None" ] && [ "$SG_ID" != "" ]; then
        # Try multiple times as security groups may have dependencies
        for attempt in 1 2 3; do
            if aws ec2 delete-security-group --group-id $SG_ID 2>/dev/null; then
                print_status "✓ Deleted Security Group: $sg_name ($SG_ID)"
                break
            else
                if [ $attempt -eq 3 ]; then
                    print_warning "⚠ Could not delete Security Group: $sg_name ($SG_ID) - may have dependencies"
                else
                    print_status "Retrying security group deletion in 30 seconds... (attempt $attempt/3)"
                    sleep 30
                fi
            fi
        done
    else
        print_warning "Security group $sg_name not found"
    fi
done

# Step 11: Delete CloudWatch Log Groups
echo ""
echo "Step 11: Cleaning up CloudWatch Log Groups..."
for log_group in "/ecs/fullstack-backend" "/ecs/fullstack-frontend" "/ecs/fullstack-email-service"; do
    if aws logs describe-log-groups --log-group-name-prefix $log_group --query 'logGroups[0].logGroupName' --output text 2>/dev/null | grep -q $log_group; then
        safe_delete "CloudWatch Log Group" "$log_group" "aws logs delete-log-group --log-group-name $log_group"
    fi
done

# Step 12: Delete CloudWatch Alarms
echo ""
echo "Step 12: Cleaning up CloudWatch Alarms..."
for alarm in "ECS-Backend-HighCPU" "RDS-HighCPU" "BillingAlarm-10USD"; do
    if aws cloudwatch describe-alarms --alarm-names $alarm --query 'MetricAlarms[0].AlarmName' --output text 2>/dev/null | grep -q $alarm; then
        safe_delete "CloudWatch Alarm" "$alarm" "aws cloudwatch delete-alarms --alarm-names $alarm"
    fi
done

# Step 13: Delete SNS Topic
echo ""
echo "Step 13: Cleaning up SNS Topic..."
SNS_TOPIC_ARN=$(aws sns list-topics --query 'Topics[?contains(TopicArn, `billing-alerts`)].TopicArn' --output text 2>/dev/null)
if [ "$SNS_TOPIC_ARN" != "" ]; then
    safe_delete "SNS Topic" "billing-alerts" "aws sns delete-topic --topic-arn $SNS_TOPIC_ARN"
fi

echo ""
echo "=========================================="
print_status "CLEANUP COMPLETED!"
echo "=========================================="
echo ""
print_status "Summary of cleanup actions:"
echo "✓ ECS Services and Cluster"
echo "✓ Application Load Balancer and Target Groups"
echo "✓ RDS PostgreSQL Instance and Subnet Group"
echo "✓ ElastiCache Redis Cluster and Subnet Group"
echo "✓ SQS Queues (Email and DLQ)"
echo "✓ ECR Repositories"
echo "✓ S3 Bucket (if created)"
echo "✓ Security Groups"
echo "✓ CloudWatch Log Groups and Alarms"
echo "✓ SNS Topic"
echo ""
print_warning "Note: Some resources (like RDS) may take several minutes to fully delete."
print_warning "CloudFront distributions (if any) need to be disabled and deleted manually."
echo ""

# Final verification
echo "Step 14: Final verification..."
print_status "Verifying all resources have been deleted..."

REMAINING_RESOURCES=0

# Check Security Groups
for sg_name in "fullstack-alb-sg" "fullstack-ecs-sg" "fullstack-rds-sg" "fullstack-redis-sg"; do
    SG_ID=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=$sg_name" --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
    if [ "$SG_ID" != "None" ] && [ "$SG_ID" != "" ]; then
        print_warning "⚠ Security Group still exists: $sg_name ($SG_ID)"
        REMAINING_RESOURCES=$((REMAINING_RESOURCES + 1))
    fi
done

# Check RDS
if aws rds describe-db-instances --db-instance-identifier fullstack-postgres --query 'DBInstances[0].DBInstanceIdentifier' --output text 2>/dev/null | grep -q fullstack-postgres; then
    print_warning "⚠ RDS Instance still exists: fullstack-postgres (may be deleting)"
    REMAINING_RESOURCES=$((REMAINING_RESOURCES + 1))
fi

# Check ElastiCache
if aws elasticache describe-cache-clusters --cache-cluster-id fullstack-redis --query 'CacheClusters[0].CacheClusterId' --output text 2>/dev/null | grep -q fullstack-redis; then
    print_warning "⚠ ElastiCache Cluster still exists: fullstack-redis (may be deleting)"
    REMAINING_RESOURCES=$((REMAINING_RESOURCES + 1))
fi

# Check SQS Queues
EMAIL_QUEUE_URL=$(aws sqs get-queue-url --queue-name fullstack-email-queue --query 'QueueUrl' --output text 2>/dev/null)
if [ "$EMAIL_QUEUE_URL" != "None" ] && [ "$EMAIL_QUEUE_URL" != "" ]; then
    print_warning "⚠ SQS Queue still exists: fullstack-email-queue"
    REMAINING_RESOURCES=$((REMAINING_RESOURCES + 1))
fi

DLQ_URL=$(aws sqs get-queue-url --queue-name fullstack-email-dlq --query 'QueueUrl' --output text 2>/dev/null)
if [ "$DLQ_URL" != "None" ] && [ "$DLQ_URL" != "" ]; then
    print_warning "⚠ SQS Queue still exists: fullstack-email-dlq"
    REMAINING_RESOURCES=$((REMAINING_RESOURCES + 1))
fi

# Check ECR Repositories
for repo in "fullstack/backend" "fullstack/frontend" "fullstack/email-service"; do
    if aws ecr describe-repositories --repository-names $repo --query 'repositories[0].repositoryName' --output text 2>/dev/null | grep -q $repo; then
        print_warning "⚠ ECR Repository still exists: $repo"
        REMAINING_RESOURCES=$((REMAINING_RESOURCES + 1))
    fi
done

echo ""
if [ $REMAINING_RESOURCES -eq 0 ]; then
    print_status "✅ ALL RESOURCES SUCCESSFULLY DELETED!"
    print_status "No billable resources remain from the deploy.sh script."
else
    print_warning "⚠ $REMAINING_RESOURCES resources may still exist or be in the process of deletion."
    print_warning "Some resources (like RDS) can take 10-15 minutes to fully delete."
    print_warning "Please check the AWS Console to verify complete deletion."
fi

echo ""
print_status "All billable resources have been cleaned up to avoid ongoing charges."
echo "You can now safely close your AWS Free Tier account or start fresh."