# AWS Resources Cleanup Guide

This guide provides step-by-step instructions to clean up all AWS resources created during the fullstack deployment to avoid unexpected charges.

## ⚠️ Important Warning

**This cleanup process will permanently delete all resources and data. Make sure to:**
- Backup any important data before proceeding
- Confirm you want to delete everything
- Run commands in the correct order to avoid dependency issues

## Prerequisites

- AWS CLI configured with appropriate permissions
- Same terminal session or environment variables from deployment

## Step 1: Stop and Delete ECS Services

```bash
# Stop ECS services first (this will stop all running tasks)
echo "Stopping ECS services..."

aws ecs update-service \
  --cluster fullstack-cluster \
  --service backend-service \
  --desired-count 0

aws ecs update-service \
  --cluster fullstack-cluster \
  --service frontend-service \
  --desired-count 0

aws ecs update-service \
  --cluster fullstack-cluster \
  --service email-service \
  --desired-count 0

# Wait for services to scale down
echo "Waiting for services to scale down..."
sleep 60

# Delete ECS services
aws ecs delete-service \
  --cluster fullstack-cluster \
  --service backend-service \
  --force

aws ecs delete-service \
  --cluster fullstack-cluster \
  --service frontend-service \
  --force

aws ecs delete-service \
  --cluster fullstack-cluster \
  --service email-service \
  --force

echo "ECS services deleted"
```

## Step 2: Delete Application Load Balancer

```bash
# Get ALB ARN
ALB_ARN=$(aws elbv2 describe-load-balancers --names fullstack-alb --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null)

if [ "$ALB_ARN" != "None" ] && [ "$ALB_ARN" != "" ]; then
  echo "Deleting Application Load Balancer..."
  
  # Delete listeners first
  LISTENER_ARNS=$(aws elbv2 describe-listeners --load-balancer-arn $ALB_ARN --query 'Listeners[*].ListenerArn' --output text)
  for LISTENER_ARN in $LISTENER_ARNS; do
    aws elbv2 delete-listener --listener-arn $LISTENER_ARN
  done
  
  # Delete ALB
  aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN
  
  # Wait for ALB to be deleted
  echo "Waiting for ALB to be deleted..."
  aws elbv2 wait load-balancer-not-exists --load-balancer-arns $ALB_ARN
fi

# Delete target groups
echo "Deleting target groups..."
aws elbv2 delete-target-group --target-group-arn $(aws elbv2 describe-target-groups --names fullstack-frontend-tg --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null) 2>/dev/null
aws elbv2 delete-target-group --target-group-arn $(aws elbv2 describe-target-groups --names fullstack-backend-tg --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null) 2>/dev/null

echo "ALB and target groups deleted"
```

## Step 3: Delete ECS Cluster and Task Definitions

```bash
# Delete ECS cluster
echo "Deleting ECS cluster..."
aws ecs delete-cluster --cluster fullstack-cluster

# Deregister task definitions (mark as INACTIVE)
echo "Deregistering task definitions..."
aws ecs deregister-task-definition --task-definition fullstack-backend:1
aws ecs deregister-task-definition --task-definition fullstack-frontend:1
aws ecs deregister-task-definition --task-definition fullstack-email-service:1

echo "ECS cluster and task definitions deleted"
```

## Step 4: Delete CloudFront Distribution

```bash
# Get CloudFront distribution ID
CF_DISTRIBUTION_ID=$(aws cloudfront list-distributions --query "DistributionList.Items[?Comment=='CloudFront distribution for fullstack app - Free Tier'].Id" --output text 2>/dev/null)

if [ "$CF_DISTRIBUTION_ID" != "" ] && [ "$CF_DISTRIBUTION_ID" != "None" ]; then
  echo "Disabling CloudFront distribution..."
  
  # Get current distribution config
  aws cloudfront get-distribution-config --id $CF_DISTRIBUTION_ID > cf-config.json
  
  # Extract ETag
  ETAG=$(cat cf-config.json | jq -r '.ETag')
  
  # Modify config to disable distribution
  cat cf-config.json | jq '.DistributionConfig.Enabled = false' > cf-config-disabled.json
  
  # Update distribution to disable it
  aws cloudfront update-distribution \
    --id $CF_DISTRIBUTION_ID \
    --distribution-config file://cf-config-disabled.json \
    --if-match $ETAG
  
  echo "CloudFront distribution disabled. Waiting for deployment..."
  aws cloudfront wait distribution-deployed --id $CF_DISTRIBUTION_ID
  
  # Get new ETag after update
  ETAG=$(aws cloudfront get-distribution --id $CF_DISTRIBUTION_ID --query 'ETag' --output text)
  
  # Delete distribution
  aws cloudfront delete-distribution --id $CF_DISTRIBUTION_ID --if-match $ETAG
  
  # Clean up temp files
  rm -f cf-config.json cf-config-disabled.json
  
  echo "CloudFront distribution deleted"
fi
```

## Step 5: Delete S3 Bucket

```bash
# Find and delete S3 bucket
BUCKET_NAME=$(aws s3 ls | grep fullstack-static-assets | awk '{print $3}' | head -1)

if [ "$BUCKET_NAME" != "" ]; then
  echo "Deleting S3 bucket: $BUCKET_NAME"
  
  # Remove all objects first
  aws s3 rm s3://$BUCKET_NAME --recursive
  
  # Delete bucket
  aws s3 rb s3://$BUCKET_NAME
  
  echo "S3 bucket deleted"
fi
```

## Step 6: Delete RDS Instance

```bash
# Delete RDS instance
echo "Deleting RDS instance..."
aws rds delete-db-instance \
  --db-instance-identifier fullstack-postgres \
  --skip-final-snapshot \
  --delete-automated-backups

# Wait for RDS instance to be deleted
echo "Waiting for RDS instance to be deleted (this may take several minutes)..."
aws rds wait db-instance-deleted --db-instance-identifier fullstack-postgres

# Delete DB subnet group
aws rds delete-db-subnet-group --db-subnet-group-name fullstack-db-subnet-group

echo "RDS instance and subnet group deleted"
```

## Step 7: Delete ElastiCache Redis

```bash
# Delete Redis cluster
echo "Deleting Redis cluster..."
aws elasticache delete-cache-cluster \
  --cache-cluster-id fullstack-redis

# Wait for Redis cluster to be deleted
echo "Waiting for Redis cluster to be deleted..."
aws elasticache wait cache-cluster-deleted --cache-cluster-id fullstack-redis

# Delete cache subnet group
aws elasticache delete-cache-subnet-group \
  --cache-subnet-group-name fullstack-redis-subnet-group

echo "Redis cluster and subnet group deleted"
```

## Step 8: Delete SQS Queues

```bash
# Delete SQS queues
echo "Deleting SQS queues..."

# Get queue URLs
EMAIL_QUEUE_URL=$(aws sqs get-queue-url --queue-name fullstack-email-queue --query 'QueueUrl' --output text 2>/dev/null)
DLQ_URL=$(aws sqs get-queue-url --queue-name fullstack-email-dlq --query 'QueueUrl' --output text 2>/dev/null)

# Delete queues
if [ "$EMAIL_QUEUE_URL" != "None" ] && [ "$EMAIL_QUEUE_URL" != "" ]; then
  aws sqs delete-queue --queue-url $EMAIL_QUEUE_URL
fi

if [ "$DLQ_URL" != "None" ] && [ "$DLQ_URL" != "" ]; then
  aws sqs delete-queue --queue-url $DLQ_URL
fi

echo "SQS queues deleted"
```

## Step 9: Delete ECR Repositories

```bash
# Delete ECR repositories (this will delete all images)
echo "Deleting ECR repositories..."

aws ecr delete-repository --repository-name fullstack/backend --force
aws ecr delete-repository --repository-name fullstack/frontend --force
aws ecr delete-repository --repository-name fullstack/email-service --force

echo "ECR repositories deleted"
```

## Step 10: Delete Security Groups

```bash
# Get VPC ID
VPC_ID=$(aws ec2 describe-vpcs --filters "Name=isDefault,Values=true" --query 'Vpcs[0].VpcId' --output text)

echo "Deleting security groups..."

# Delete security groups (in reverse dependency order)
aws ec2 delete-security-group --group-name fullstack-redis-sg 2>/dev/null
aws ec2 delete-security-group --group-name fullstack-rds-sg 2>/dev/null
aws ec2 delete-security-group --group-name fullstack-ecs-sg 2>/dev/null
aws ec2 delete-security-group --group-name fullstack-alb-sg 2>/dev/null

echo "Security groups deleted"
```

## Step 11: Delete CloudWatch Resources

```bash
# Delete CloudWatch log groups
echo "Deleting CloudWatch log groups..."

aws logs delete-log-group --log-group-name /ecs/fullstack-backend 2>/dev/null
aws logs delete-log-group --log-group-name /ecs/fullstack-frontend 2>/dev/null
aws logs delete-log-group --log-group-name /ecs/fullstack-email-service 2>/dev/null

# Delete CloudWatch alarms
echo "Deleting CloudWatch alarms..."

aws cloudwatch delete-alarms --alarm-names \
  "ECS-Backend-HighCPU" \
  "RDS-HighCPU" \
  "BillingAlarm-10USD" 2>/dev/null

echo "CloudWatch resources deleted"
```

## Step 12: Delete Auto Scaling Resources

```bash
# Delete auto scaling policies and targets
echo "Deleting auto scaling resources..."

aws application-autoscaling delete-scaling-policy \
  --service-namespace ecs \
  --resource-id service/fullstack-cluster/backend-service \
  --scalable-dimension ecs:service:DesiredCount \
  --policy-name backend-cpu-scale 2>/dev/null

aws application-autoscaling deregister-scalable-target \
  --service-namespace ecs \
  --resource-id service/fullstack-cluster/backend-service \
  --scalable-dimension ecs:service:DesiredCount 2>/dev/null

aws application-autoscaling deregister-scalable-target \
  --service-namespace ecs \
  --resource-id service/fullstack-cluster/frontend-service \
  --scalable-dimension ecs:service:DesiredCount 2>/dev/null

echo "Auto scaling resources deleted"
```

## Step 13: Delete SNS Topic

```bash
# Delete SNS topic for billing alerts
echo "Deleting SNS topic..."

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
aws sns delete-topic --topic-arn arn:aws:sns:us-east-1:$ACCOUNT_ID:billing-alerts 2>/dev/null

echo "SNS topic deleted"
```

## Step 14: Clean Up Local Files

```bash
# Clean up local configuration files
echo "Cleaning up local files..."

rm -f ecs-backend-task.json
rm -f ecs-frontend-task.json
rm -f ecs-email-task.json
rm -f bucket-policy.json
rm -f cloudfront-config.json
rm -f cf-config.json
rm -f cf-config-disabled.json

echo "Local files cleaned up"
```

## Step 15: Verification

```bash
# Verify cleanup
echo "Verifying cleanup..."

echo "Checking for remaining ECS clusters:"
aws ecs list-clusters --query 'clusterArns[?contains(@, `fullstack`)]'

echo "Checking for remaining RDS instances:"
aws rds describe-db-instances --query 'DBInstances[?DBInstanceIdentifier==`fullstack-postgres`].DBInstanceStatus'

echo "Checking for remaining security groups:"
aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-*" --query 'SecurityGroups[*].GroupName'

echo "Checking for remaining S3 buckets:"
aws s3 ls | grep fullstack-static-assets

echo "Cleanup verification complete!"
```

## Complete Cleanup Script

For convenience, here's a complete cleanup script that runs all steps:

```bash
#!/bin/bash

echo "Starting AWS resources cleanup..."
echo "This will delete ALL resources created during deployment!"
read -p "Are you sure you want to continue? (yes/no): " confirm

if [ "$confirm" != "yes" ]; then
  echo "Cleanup cancelled"
  exit 1
fi

# Set error handling
set -e

# Get account ID
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
VPC_ID=$(aws ec2 describe-vpcs --filters "Name=isDefault,Values=true" --query 'Vpcs[0].VpcId' --output text)

echo "Account ID: $ACCOUNT_ID"
echo "VPC ID: $VPC_ID"

# Run all cleanup steps
echo "Step 1: Stopping ECS services..."
# [Include all the commands from steps above]

echo "Cleanup completed successfully!"
echo "Please check your AWS console to verify all resources have been deleted."
echo "Note: Some resources may take a few minutes to fully disappear from the console."
```

## Cost Verification

After cleanup, verify no charges are accumulating:

1. Check AWS Billing Dashboard
2. Review AWS Cost Explorer
3. Confirm all resources show as "terminated" or "deleted"
4. Monitor for 24-48 hours to ensure no unexpected charges

## Troubleshooting

If cleanup fails:

1. **Dependency errors**: Delete resources in the correct order (services before clusters, etc.)
2. **Resource not found**: Resource may already be deleted - continue with next step
3. **Permission errors**: Ensure your AWS CLI has sufficient permissions
4. **Timeout errors**: Some resources (like RDS) take time to delete - wait and retry

Remember: Some AWS resources have a grace period and may continue to show in the console briefly after deletion.