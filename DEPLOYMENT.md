# AWS Deployment Guide - Free Tier Optimized

This guide provides step-by-step instructions for deploying the fullstack monorepo to AWS using Free Tier services, optimized for 5k daily users (50k monthly users).

## Architecture Overview - Free Tier Optimized

```
┌─────────────────┐    ┌─────────────────┐
│   CloudFront    │    │      ALB        │
│   (Free Tier)   │    │   (Free Tier)   │
└─────────────────┘    └─────────────────┘
         │                       │
         └───────────────────────┘
                                 │
    ┌────────────────────────────┼────────────────────────────┐
    │                            │                            │
┌───▼───┐                ┌─────▼─────┐                ┌───▼───┐
│  ECS  │                │    ECS    │                │  ECS  │
│ Task  │                │ Cluster   │                │ Task  │
│ (1-2) │                │(Single AZ)│                │ (1)   │
└───────┘                └───────────┘                └───────┘
                                 │
    ┌───────────────┬────────────┼────────────┬───────────────┐
    │               │            │            │               │
┌───▼───┐    ┌─────▼─────┐ ┌────▼────┐ ┌────▼────┐    ┌────▼────┐
│  RDS  │    │   Redis   │ │   SQS   │ │   SES   │    │   S3    │
│ t3.micro│  │t3.micro   │ │Standard │ │Sandbox  │    │Standard │
│Single AZ│  │Single AZ  │ │ Queue   │ │ Mode    │    │ Bucket  │
└───────┘    └───────────┘ └─────────┘ └─────────┘    └─────────┘
```

## Prerequisites

- AWS CLI configured with appropriate permissions
- Docker installed locally
- AWS Free Tier account (12 months free)
- Domain name (optional, for custom domain)

## Free Tier Limits Overview

- **EC2**: 750 hours/month of t2.micro or t3.micro instances
- **RDS**: 750 hours/month of db.t2.micro or db.t3.micro instances
- **ElastiCache**: 750 hours/month of cache.t2.micro or cache.t3.micro
- **S3**: 5GB storage, 20,000 GET requests, 2,000 PUT requests
- **CloudFront**: 50GB data transfer out, 2,000,000 HTTP requests
- **SES**: 62,000 emails/month when sending from EC2
- **SQS**: 1 million requests/month
- **ALB**: 750 hours/month

## Step 1: Set Up Environment Variables

Before starting the deployment, let's set up all the variables we'll use throughout this guide:

```bash
# Set AWS region
export AWS_REGION=us-east-1

# Get AWS Account ID
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

# Get default VPC ID
export VPC_ID=$(aws ec2 describe-vpcs --filters "Name=isDefault,Values=true" --query 'Vpcs[0].VpcId' --output text)

# Get default subnets
export SUBNET_IDS=$(aws ec2 describe-subnets --filters "Name=default-for-az,Values=true" --query 'Subnets[*].SubnetId' --output text)
export SUBNET_IDS_ARRAY=($(echo $SUBNET_IDS))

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
```

## Step 2: AWS Services Setup (Free Tier)

### 2.1 Use Default VPC (Free Tier Approach)

For learning and small-scale deployment, we'll use the default VPC to avoid additional networking costs:

```bash
# Verify default VPC and subnets (already set in variables)
echo "Using Default VPC: $VPC_ID"
aws ec2 describe-subnets --filters "Name=default-for-az,Values=true" --query 'Subnets[*].[SubnetId,AvailabilityZone]' --output table
```

### 2.2 Create Minimal Security Groups

```bash
# ALB Security Group (Free Tier)
aws ec2 create-security-group \
  --group-name fullstack-alb-sg \
  --description "Security group for ALB - Free Tier" \
  --vpc-id $VPC_ID

export ALB_SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-alb-sg" --query 'SecurityGroups[0].GroupId' --output text)

aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG \
  --protocol tcp \
  --port 80 \
  --cidr 0.0.0.0/0

aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG \
  --protocol tcp \
  --port 443 \
  --cidr 0.0.0.0/0

# ECS Security Group (Free Tier)
aws ec2 create-security-group \
  --group-name fullstack-ecs-sg \
  --description "Security group for ECS tasks - Free Tier" \
  --vpc-id $VPC_ID

export ECS_SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-ecs-sg" --query 'SecurityGroups[0].GroupId' --output text)

aws ec2 authorize-security-group-ingress \
  --group-id $ECS_SG \
  --protocol tcp \
  --port 3000-3002 \
  --source-group $ALB_SG

# RDS Security Group (Free Tier)
aws ec2 create-security-group \
  --group-name fullstack-rds-sg \
  --description "Security group for RDS - Free Tier" \
  --vpc-id $VPC_ID

export RDS_SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-rds-sg" --query 'SecurityGroups[0].GroupId' --output text)

aws ec2 authorize-security-group-ingress \
  --group-id $RDS_SG \
  --protocol tcp \
  --port 5432 \
  --source-group $ECS_SG

# Redis Security Group (Free Tier)
aws ec2 create-security-group \
  --group-name fullstack-redis-sg \
  --description "Security group for Redis - Free Tier" \
  --vpc-id $VPC_ID

export REDIS_SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-redis-sg" --query 'SecurityGroups[0].GroupId' --output text)

aws ec2 authorize-security-group-ingress \
  --group-id $REDIS_SG \
  --protocol tcp \
  --port 6379 \
  --source-group $ECS_SG

echo "Security groups created:"
echo "ALB SG: $ALB_SG"
echo "ECS SG: $ECS_SG" 
echo "RDS SG: $RDS_SG"
echo "Redis SG: $REDIS_SG"
```

### 1.2 Create Security Groups (Using Variables)

```bash
# ALB Security Group
aws ec2 create-security-group \
  --group-name fullstack-alb-sg \
  --description "Security group for ALB" \
  --vpc-id $VPC_ID

ALB_SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-alb-sg" --query 'SecurityGroups[0].GroupId' --output text)

aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG \
  --protocol tcp \
  --port 80 \
  --cidr 0.0.0.0/0

aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG \
  --protocol tcp \
  --port 443 \
  --cidr 0.0.0.0/0

# ECS Security Group
aws ec2 create-security-group \
  --group-name fullstack-ecs-sg \
  --description "Security group for ECS tasks" \
  --vpc-id $VPC_ID

ECS_SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-ecs-sg" --query 'SecurityGroups[0].GroupId' --output text)

aws ec2 authorize-security-group-ingress \
  --group-id $ECS_SG \
  --protocol tcp \
  --port 3000-3002 \
  --source-group $ALB_SG

# RDS Security Group
aws ec2 create-security-group \
  --group-name fullstack-rds-sg \
  --description "Security group for RDS" \
  --vpc-id $VPC_ID

RDS_SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-rds-sg" --query 'SecurityGroups[0].GroupId' --output text)

aws ec2 authorize-security-group-ingress \
  --group-id $RDS_SG \
  --protocol tcp \
  --port 5432 \
  --source-group $ECS_SG

# Redis Security Group
aws ec2 create-security-group \
  --group-name fullstack-redis-sg \
  --description "Security group for Redis" \
  --vpc-id $VPC_ID

REDIS_SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=fullstack-redis-sg" --query 'SecurityGroups[0].GroupId' --output text)

aws ec2 authorize-security-group-ingress \
  --group-id $REDIS_SG \
  --protocol tcp \
  --port 6379 \
  --source-group $ECS_SG
```

## Step 3: Database and Cache Setup (Free Tier)

### 2.1 RDS PostgreSQL (Free Tier - db.t3.micro)

```bash
# Use the subnet IDs from our environment variables

# Create DB subnet group using default subnets
aws rds create-db-subnet-group \
  --db-subnet-group-name fullstack-db-subnet-group \
  --db-subnet-group-description "Subnet group for fullstack DB - Free Tier" \
  --subnet-ids $SUBNET_IDS

# Create RDS instance (Free Tier - 750 hours/month)
aws rds create-db-instance \
  --db-instance-identifier fullstack-postgres \
  --db-instance-class db.t3.micro \
  --engine postgres \
  --engine-version 15.4 \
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

# Wait for RDS instance to be available
echo "Waiting for RDS instance to be available..."
aws rds wait db-instance-available --db-instance-identifier fullstack-postgres

# Get RDS endpoint and export it
export RDS_ENDPOINT=$(aws rds describe-db-instances --db-instance-identifier fullstack-postgres --query 'DBInstances[0].Endpoint.Address' --output text)
echo "RDS Endpoint: $RDS_ENDPOINT"
```

### 2.2 ElastiCache Redis (Free Tier - cache.t3.micro)

```bash
# Create cache subnet group using default subnets
aws elasticache create-cache-subnet-group \
  --cache-subnet-group-name fullstack-redis-subnet-group \
  --cache-subnet-group-description "Subnet group for Redis - Free Tier" \
  --subnet-ids $SUBNET_IDS

# Create simple Redis instance (Free Tier - 750 hours/month)
aws elasticache create-cache-cluster \
  --cache-cluster-id fullstack-redis \
  --cache-node-type cache.t3.micro \
  --engine redis \
  --engine-version 7.0 \
  --port 6379 \
  --cache-subnet-group-name fullstack-redis-subnet-group \
  --security-group-ids $REDIS_SG \
  --num-cache-nodes 1

# Wait for Redis to be available
echo "Waiting for Redis cluster to be available..."
aws elasticache wait cache-cluster-available --cache-cluster-id fullstack-redis

# Get Redis endpoint and export it
export REDIS_ENDPOINT=$(aws elasticache describe-cache-clusters --cache-cluster-id fullstack-redis --show-cache-node-info --query 'CacheClusters[0].CacheNodes[0].Endpoint.Address' --output text)
echo "Redis Endpoint: $REDIS_ENDPOINT"
```

## Step 4: SQS and SES Setup (Free Tier)

### 3.1 SQS Queue (Free Tier - 1M requests/month)

```bash
# Create simple SQS queue for email processing
aws sqs create-queue \
  --queue-name fullstack-email-queue \
  --attributes '{
    "VisibilityTimeoutSeconds": "30",
    "MessageRetentionPeriod": "1209600",
    "ReceiveMessageWaitTimeSeconds": "20",
    "DelaySeconds": "0"
  }'

# Create Dead Letter Queue for failed messages
aws sqs create-queue \
  --queue-name fullstack-email-dlq \
  --attributes '{
    "MessageRetentionPeriod": "1209600"
  }'

# Get queue URLs and export them
export EMAIL_QUEUE_URL=$(aws sqs get-queue-url --queue-name fullstack-email-queue --query 'QueueUrl' --output text)
export DLQ_URL=$(aws sqs get-queue-url --queue-name fullstack-email-dlq --query 'QueueUrl' --output text)

# Set up redrive policy
DLQ_ARN=$(aws sqs get-queue-attributes --queue-url $DLQ_URL --attribute-names QueueArn --query 'Attributes.QueueArn' --output text)

aws sqs set-queue-attributes \
  --queue-url $EMAIL_QUEUE_URL \
  --attributes "{
    \"RedrivePolicy\": \"{\\\"deadLetterTargetArn\\\":\\\"$DLQ_ARN\\\",\\\"maxReceiveCount\\\":3}\"
  }"

echo "Email Queue URL: $EMAIL_QUEUE_URL"
echo "DLQ URL: $DLQ_URL"
```

### 3.2 SES Email Service (Free Tier - 62k emails/month from EC2)

```bash
# Verify email address for testing (sandbox mode)
aws ses verify-email-identity --email-address your-email@example.com

# For production, verify your domain (optional)
# aws ses verify-domain-identity --domain yourdomain.com

# Check verification status
aws ses get-identity-verification-attributes --identities your-email@example.com

# Create configuration set for basic tracking
aws ses create-configuration-set --configuration-set Name=fullstack-config-set

# Note: In sandbox mode, you can only send emails to verified addresses
# To send to any email address, request production access via AWS Support Console
# This increases your limit from 200 emails/day to higher limits

echo "SES is configured in sandbox mode. Verify recipient email addresses or request production access."
echo "Free tier includes 62,000 emails per month when sending from EC2."
```

## Step 5: ECR Repositories (Free Tier - 500MB storage/month)

```bash
# Create ECR repositories (Free Tier includes 500MB storage)
aws ecr create-repository --repository-name fullstack/backend
aws ecr create-repository --repository-name fullstack/frontend  
aws ecr create-repository --repository-name fullstack/email-service

# Account ID already set in environment variables

# Get login token
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin $ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com

echo "ECR repositories created. Account ID: $ACCOUNT_ID"
```

## Step 6: Build and Push Docker Images

```bash
# Account ID already available from environment variables

# Build images (optimize for smaller size to stay within Free Tier limits)
docker build -f apps/backend/Dockerfile -t fullstack/backend .
docker build -f apps/frontend/Dockerfile -t fullstack/frontend .
docker build -f apps/email-service/Dockerfile -t fullstack/email-service .

# Tag images
docker tag fullstack/backend:latest $ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/backend:latest
docker tag fullstack/frontend:latest $ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/frontend:latest
docker tag fullstack/email-service:latest $ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/email-service:latest

# Push images (monitor size to stay within 500MB Free Tier limit)
docker push $ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/backend:latest
docker push $ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/frontend:latest
docker push $ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/email-service:latest

echo "Images pushed to ECR. Monitor storage usage to stay within Free Tier limits."
```

## Step 7: ECS Setup (Free Tier)

### 7.1 Create ECS Cluster

```bash
# Create ECS cluster (Free Tier - no additional charges for cluster management)
aws ecs create-cluster --cluster-name fullstack-cluster --capacity-providers FARGATE --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1

echo "ECS cluster created: fullstack-cluster"
```

### 7.2 Create Task Definitions (Free Tier Optimized)

Create `ecs-backend-task.json`:

```json
{
  "family": "fullstack-backend",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "executionRoleArn": "arn:aws:iam::ACCOUNT_ID:role/ecsTaskExecutionRole",
  "taskRoleArn": "arn:aws:iam::ACCOUNT_ID:role/ecsTaskRole",
  "containerDefinitions": [
    {
      "name": "backend",
      "image": "ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/backend:latest",
      "portMappings": [
        {
          "containerPort": 3001,
          "protocol": "tcp"
        }
      ],
      "environment": [
        {
          "name": "NODE_ENV",
          "value": "production"
        },
        {
          "name": "PORT",
          "value": "3001"
        },
        {
          "name": "DATABASE_URL",
          "value": "postgresql://postgres:YourSecurePassword123!@RDS_ENDPOINT:5432/postgres"
        },
        {
          "name": "REDIS_URL",
          "value": "redis://REDIS_ENDPOINT:6379"
        },
        {
          "name": "JWT_SECRET",
          "value": "your-production-jwt-secret"
        },
        {
          "name": "JWT_REFRESH_SECRET",
          "value": "your-production-refresh-secret"
        },
        {
          "name": "AWS_REGION",
          "value": "us-east-1"
        },
        {
          "name": "AWS_SQS_QUEUE_URL",
          "value": "EMAIL_QUEUE_URL"
        },
        {
          "name": "AWS_SES_FROM_EMAIL",
          "value": "your-email@example.com"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/fullstack-backend",
          "awslogs-region": "us-east-1",
          "awslogs-stream-prefix": "ecs"
        }
      }
    }
  ]
}
```

Create `ecs-frontend-task.json`:

```json
{
  "family": "fullstack-frontend",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "executionRoleArn": "arn:aws:iam::ACCOUNT_ID:role/ecsTaskExecutionRole",
  "containerDefinitions": [
    {
      "name": "frontend",
      "image": "ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/frontend:latest",
      "portMappings": [
        {
          "containerPort": 3000,
          "protocol": "tcp"
        }
      ],
      "environment": [
        {
          "name": "NODE_ENV",
          "value": "production"
        },
        {
          "name": "PORT",
          "value": "3000"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/fullstack-frontend",
          "awslogs-region": "us-east-1",
          "awslogs-stream-prefix": "ecs"
        }
      }
    }
  ]
}
```

Create `ecs-email-task.json`:

```json
{
  "family": "fullstack-email-service",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "executionRoleArn": "arn:aws:iam::ACCOUNT_ID:role/ecsTaskExecutionRole",
  "taskRoleArn": "arn:aws:iam::ACCOUNT_ID:role/ecsTaskRole",
  "containerDefinitions": [
    {
      "name": "email-service",
      "image": "ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/fullstack/email-service:latest",
      "environment": [
        {
          "name": "NODE_ENV",
          "value": "production"
        },
        {
          "name": "AWS_REGION",
          "value": "us-east-1"
        },
        {
          "name": "AWS_SQS_QUEUE_URL",
          "value": "EMAIL_QUEUE_URL"
        },
        {
          "name": "AWS_SES_FROM_EMAIL",
          "value": "your-email@example.com"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/fullstack-email-service",
          "awslogs-region": "us-east-1",
          "awslogs-stream-prefix": "ecs"
        }
      }
    }
  ]
}
```

### 7.3 Create and Register Task Definitions

```bash
# Create CloudWatch log groups first
aws logs create-log-group --log-group-name /ecs/fullstack-backend
aws logs create-log-group --log-group-name /ecs/fullstack-frontend  
aws logs create-log-group --log-group-name /ecs/fullstack-email-service

# Replace placeholders in task definitions
sed -i "s/ACCOUNT_ID/$ACCOUNT_ID/g" ecs-backend-task.json
sed -i "s/RDS_ENDPOINT/$RDS_ENDPOINT/g" ecs-backend-task.json
sed -i "s/REDIS_ENDPOINT/$REDIS_ENDPOINT/g" ecs-backend-task.json
sed -i "s|EMAIL_QUEUE_URL|$EMAIL_QUEUE_URL|g" ecs-backend-task.json

sed -i "s/ACCOUNT_ID/$ACCOUNT_ID/g" ecs-frontend-task.json

sed -i "s/ACCOUNT_ID/$ACCOUNT_ID/g" ecs-email-task.json
sed -i "s|EMAIL_QUEUE_URL|$EMAIL_QUEUE_URL|g" ecs-email-task.json

# Register task definitions
aws ecs register-task-definition --cli-input-json file://ecs-backend-task.json
aws ecs register-task-definition --cli-input-json file://ecs-frontend-task.json
aws ecs register-task-definition --cli-input-json file://ecs-email-task.json

echo "Task definitions registered successfully"
```

## Step 8: Application Load Balancer (Free Tier - 750 hours/month)

### 8.1 Create ALB

```bash
# Use subnet IDs from environment variables

# Create ALB (Free Tier - 750 hours/month)
export ALB_ARN=$(aws elbv2 create-load-balancer \
  --name fullstack-alb \
  --subnets ${SUBNET_IDS_ARRAY[0]} ${SUBNET_IDS_ARRAY[1]} \
  --security-groups $ALB_SG \
  --scheme internet-facing \
  --type application \
  --ip-address-type ipv4 \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)

# Create target groups
export FRONTEND_TG_ARN=$(aws elbv2 create-target-group \
  --name fullstack-frontend-tg \
  --protocol HTTP \
  --port 3000 \
  --vpc-id $VPC_ID \
  --target-type ip \
  --health-check-path / \
  --health-check-interval-seconds 30 \
  --health-check-timeout-seconds 5 \
  --healthy-threshold-count 2 \
  --unhealthy-threshold-count 3 \
  --query 'TargetGroups[0].TargetGroupArn' --output text)

export BACKEND_TG_ARN=$(aws elbv2 create-target-group \
  --name fullstack-backend-tg \
  --protocol HTTP \
  --port 3001 \
  --vpc-id $VPC_ID \
  --target-type ip \
  --health-check-path /health \
  --health-check-interval-seconds 30 \
  --health-check-timeout-seconds 5 \
  --healthy-threshold-count 2 \
  --unhealthy-threshold-count 3 \
  --query 'TargetGroups[0].TargetGroupArn' --output text)

# Create listener (default to frontend)
LISTENER_ARN=$(aws elbv2 create-listener \
  --load-balancer-arn $ALB_ARN \
  --protocol HTTP \
  --port 80 \
  --default-actions Type=forward,TargetGroupArn=$FRONTEND_TG_ARN \
  --query 'Listeners[0].ListenerArn' --output text)

# Create rule for API traffic
aws elbv2 create-rule \
  --listener-arn $LISTENER_ARN \
  --priority 100 \
  --conditions Field=path-pattern,Values=/api/* \
  --actions Type=forward,TargetGroupArn=$BACKEND_TG_ARN

# Get ALB DNS name and export it
export ALB_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns $ALB_ARN --query 'LoadBalancers[0].DNSName' --output text)

echo "ALB created successfully"
echo "ALB DNS: $ALB_DNS"
echo "Frontend Target Group: $FRONTEND_TG_ARN"
echo "Backend Target Group: $BACKEND_TG_ARN"
```

## Step 9: Create ECS Services (Free Tier Optimized)

### 9.1 Create ECS Services (Minimal Configuration for 5k Daily Users)

```bash
# Backend service (1 task for Free Tier)
aws ecs create-service \
  --cluster fullstack-cluster \
  --service-name backend-service \
  --task-definition fullstack-backend:1 \
  --desired-count 1 \
  --launch-type FARGATE \
  --platform-version LATEST \
  --network-configuration "awsvpcConfiguration={subnets=[${SUBNET_IDS_ARRAY[0]}],securityGroups=[$ECS_SG],assignPublicIp=ENABLED}" \
  --load-balancers targetGroupArn=$BACKEND_TG_ARN,containerName=backend,containerPort=3001 \
  --deployment-configuration "maximumPercent=200,minimumHealthyPercent=50" \
  --service-tags key=Environment,value=learning key=Service,value=backend

# Frontend service (1 task for Free Tier)
aws ecs create-service \
  --cluster fullstack-cluster \
  --service-name frontend-service \
  --task-definition fullstack-frontend:1 \
  --desired-count 1 \
  --launch-type FARGATE \
  --platform-version LATEST \
  --network-configuration "awsvpcConfiguration={subnets=[${SUBNET_IDS_ARRAY[0]}],securityGroups=[$ECS_SG],assignPublicIp=ENABLED}" \
  --load-balancers targetGroupArn=$FRONTEND_TG_ARN,containerName=frontend,containerPort=3000 \
  --deployment-configuration "maximumPercent=200,minimumHealthyPercent=50" \
  --service-tags key=Environment,value=learning key=Service,value=frontend

# Email service (1 task for Free Tier)
aws ecs create-service \
  --cluster fullstack-cluster \
  --service-name email-service \
  --task-definition fullstack-email-service:1 \
  --desired-count 1 \
  --launch-type FARGATE \
  --platform-version LATEST \
  --network-configuration "awsvpcConfiguration={subnets=[${SUBNET_IDS_ARRAY[0]}],securityGroups=[$ECS_SG],assignPublicIp=ENABLED}" \
  --deployment-configuration "maximumPercent=200,minimumHealthyPercent=50" \
  --service-tags key=Environment,value=learning key=Service,value=email

echo "ECS services created successfully"
echo "Total Fargate vCPU: 0.75 (within Free Tier limits)"
echo "Total Fargate Memory: 1.5GB (within Free Tier limits)"
```

### 9.2 Optional: Basic Auto Scaling (For Learning)

```bash
# Note: For Free Tier and 5k daily users, manual scaling is sufficient
# This section is optional and for learning purposes only

# Register scalable targets (limited for Free Tier)
aws application-autoscaling register-scalable-target \
  --service-namespace ecs \
  --resource-id service/fullstack-cluster/backend-service \
  --scalable-dimension ecs:service:DesiredCount \
  --min-capacity 1 \
  --max-capacity 2 \
  --role-arn arn:aws:iam::$ACCOUNT_ID:role/application-autoscaling-ecs-service

aws application-autoscaling register-scalable-target \
  --service-namespace ecs \
  --resource-id service/fullstack-cluster/frontend-service \
  --scalable-dimension ecs:service:DesiredCount \
  --min-capacity 1 \
  --max-capacity 2 \
  --role-arn arn:aws:iam::$ACCOUNT_ID:role/application-autoscaling-ecs-service

# Basic CPU-based scaling policy
aws application-autoscaling put-scaling-policy \
  --service-namespace ecs \
  --resource-id service/fullstack-cluster/backend-service \
  --scalable-dimension ecs:service:DesiredCount \
  --policy-name backend-cpu-scale \
  --policy-type TargetTrackingScaling \
  --target-tracking-scaling-policy-configuration '{
    "TargetValue": 70.0,
    "PredefinedMetricSpecification": {
      "PredefinedMetricType": "ECSServiceAverageCPUUtilization"
    },
    "ScaleOutCooldown": 300,
    "ScaleInCooldown": 300
  }'

echo "Basic auto scaling configured (max 2 tasks per service to stay within Free Tier)"
```

## Step 10: CloudFront Distribution (Free Tier - 50GB/month)

### 10.1 Create S3 Bucket for Static Assets (Free Tier - 5GB storage)

```bash
# Create S3 bucket for static assets
aws s3 mb s3://fullstack-static-assets-$(date +%s) --region us-east-1

# Get bucket name and export it
export BUCKET_NAME=$(aws s3 ls | grep fullstack-static-assets | awk '{print $3}')

# Configure bucket for web hosting
aws s3 website s3://$BUCKET_NAME --index-document index.html --error-document error.html

# Set bucket policy for CloudFront access
cat > bucket-policy.json << EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "PublicReadGetObject",
      "Effect": "Allow",
      "Principal": "*",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::$BUCKET_NAME/*"
    }
  ]
}
EOF

aws s3api put-bucket-policy --bucket $BUCKET_NAME --policy file://bucket-policy.json

echo "S3 bucket created: $BUCKET_NAME"
```

### 10.2 Create CloudFront Distribution (Free Tier)

```bash
# Create CloudFront distribution
cat > cloudfront-config.json << EOF
{
  "CallerReference": "fullstack-cf-$(date +%s)",
  "Comment": "CloudFront distribution for fullstack app - Free Tier",
  "DefaultRootObject": "index.html",
  "Origins": {
    "Quantity": 2,
    "Items": [
      {
        "Id": "ALB-Origin",
        "DomainName": "$ALB_DNS",
        "CustomOriginConfig": {
          "HTTPPort": 80,
          "HTTPSPort": 443,
          "OriginProtocolPolicy": "http-only"
        }
      },
      {
        "Id": "S3-Static-Origin",
        "DomainName": "$BUCKET_NAME.s3.amazonaws.com",
        "S3OriginConfig": {
          "OriginAccessIdentity": ""
        }
      }
    ]
  },
  "DefaultCacheBehavior": {
    "TargetOriginId": "ALB-Origin",
    "ViewerProtocolPolicy": "redirect-to-https",
    "MinTTL": 0,
    "DefaultTTL": 86400,
    "MaxTTL": 31536000,
    "ForwardedValues": {
      "QueryString": true,
      "Cookies": {
        "Forward": "all"
      }
    },
    "TrustedSigners": {
      "Enabled": false,
      "Quantity": 0
    },
    "Compress": true
  },
  "CacheBehaviors": {
    "Quantity": 1,
    "Items": [
      {
        "PathPattern": "/static/*",
        "TargetOriginId": "S3-Static-Origin",
        "ViewerProtocolPolicy": "https-only",
        "MinTTL": 86400,
        "DefaultTTL": 31536000,
        "MaxTTL": 31536000,
        "ForwardedValues": {
          "QueryString": false,
          "Cookies": {
            "Forward": "none"
          }
        },
        "Compress": true
      }
    ]
  },
  "Enabled": true,
  "PriceClass": "PriceClass_100",
  "ViewerCertificate": {
    "CloudFrontDefaultCertificate": true
  }
}
EOF

# Create CloudFront distribution
export CF_DISTRIBUTION=$(aws cloudfront create-distribution --distribution-config file://cloudfront-config.json --query 'Distribution.Id' --output text)

echo "CloudFront distribution created: $CF_DISTRIBUTION"
echo "Note: Free Tier includes 50GB data transfer out and 2M HTTP requests per month"
```

## Step 11: Basic Monitoring and Logging (Free Tier)

### 11.1 CloudWatch Logs and Basic Monitoring

```bash
# CloudWatch logs are already configured in task definitions
# Free Tier includes 5GB of log ingestion and storage

# Create basic CloudWatch alarms
aws cloudwatch put-metric-alarm \
  --alarm-name "ECS-Backend-HighCPU" \
  --alarm-description "Backend CPU exceeds 80%" \
  --metric-name CPUUtilization \
  --namespace AWS/ECS \
  --statistic Average \
  --period 300 \
  --threshold 80 \
  --comparison-operator GreaterThanThreshold \
  --evaluation-periods 2 \
  --dimensions Name=ServiceName,Value=backend-service Name=ClusterName,Value=fullstack-cluster

aws cloudwatch put-metric-alarm \
  --alarm-name "RDS-HighCPU" \
  --alarm-description "RDS CPU exceeds 80%" \
  --metric-name CPUUtilization \
  --namespace AWS/RDS \
  --statistic Average \
  --period 300 \
  --threshold 80 \
  --comparison-operator GreaterThanThreshold \
  --evaluation-periods 2 \
  --dimensions Name=DBInstanceIdentifier,Value=fullstack-postgres

echo "Basic monitoring configured. Free Tier includes 10 custom metrics and 10 alarms."
```

## Step 12: Cost Monitoring and Optimization

### 12.1 Set Up Billing Alerts (Free Tier Protection)

```bash
# Create SNS topic for billing alerts
aws sns create-topic --name billing-alerts --region us-east-1

# Subscribe to billing alerts (replace with your email)
aws sns subscribe \
  --topic-arn arn:aws:sns:us-east-1:$ACCOUNT_ID:billing-alerts \
  --protocol email \
  --notification-endpoint your-email@example.com \
  --region us-east-1

# Create billing alarm for $10 threshold
aws cloudwatch put-metric-alarm \
  --alarm-name "BillingAlarm-10USD" \
  --alarm-description "Billing alarm when charges exceed $10" \
  --metric-name EstimatedCharges \
  --namespace AWS/Billing \
  --statistic Maximum \
  --period 86400 \
  --threshold 10 \
  --comparison-operator GreaterThanThreshold \
  --evaluation-periods 1 \
  --alarm-actions arn:aws:sns:us-east-1:$ACCOUNT_ID:billing-alerts \
  --dimensions Name=Currency,Value=USD \
  --region us-east-1

echo "Billing alert configured for $10 threshold to protect against unexpected charges"
```

## Step 13: Cleanup and Resource Management

### 13.1 Cleanup Script (To Avoid Charges)

```bash
# Create cleanup script to delete resources when not needed
cat > cleanup.sh << 'EOF'
#!/bin/bash

echo "Cleaning up AWS resources to avoid charges..."

# Stop ECS services
aws ecs update-service --cluster fullstack-cluster --service backend-service --desired-count 0
aws ecs update-service --cluster fullstack-cluster --service frontend-service --desired-count 0
aws ecs update-service --cluster fullstack-cluster --service email-service --desired-count 0

# Delete ECS services
aws ecs delete-service --cluster fullstack-cluster --service backend-service --force
aws ecs delete-service --cluster fullstack-cluster --service frontend-service --force
aws ecs delete-service --cluster fullstack-cluster --service email-service --force

# Delete ECS cluster
aws ecs delete-cluster --cluster fullstack-cluster

# Delete ALB
aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN

# Delete target groups
aws elbv2 delete-target-group --target-group-arn $FRONTEND_TG_ARN
aws elbv2 delete-target-group --target-group-arn $BACKEND_TG_ARN

# Delete RDS instance
aws rds delete-db-instance --db-instance-identifier fullstack-postgres --skip-final-snapshot

# Delete ElastiCache cluster
aws elasticache delete-cache-cluster --cache-cluster-id fullstack-redis

# Delete SQS queues
aws sqs delete-queue --queue-url $EMAIL_QUEUE_URL
aws sqs delete-queue --queue-url $DLQ_URL

# Delete S3 bucket (empty first)
aws s3 rm s3://$BUCKET_NAME --recursive
aws s3 rb s3://$BUCKET_NAME

# Delete CloudFront distribution (disable first, then delete)
aws cloudfront update-distribution --id $CF_DISTRIBUTION --distribution-config file://disable-cf-config.json
# Wait for deployment, then delete

echo "Cleanup completed. This helps avoid unexpected charges."
EOF

chmod +x cleanup.sh
echo "Cleanup script created. Run ./cleanup.sh when you want to delete all resources."
```

## Step 14: Optional Enhancements

### 14.1 Custom Domain (Optional)

```bash
# If you have a domain, you can configure Route 53 (charges apply)
# Create hosted zone
aws route53 create-hosted-zone --name yourdomain.com --caller-reference $(date +%s)

# Request SSL certificate (Free with ACM)
aws acm request-certificate \
  --domain-name yourdomain.com \
  --subject-alternative-names www.yourdomain.com \
  --validation-method DNS \
  --region us-east-1

echo "Domain setup is optional and incurs additional charges"
```

## Summary

This Free Tier optimized deployment guide provides a cost-effective way to deploy your fullstack monorepo on AWS for learning and small-scale applications (5k daily users, 50k monthly users).

### What's Included (Free Tier):
- **ECS Fargate**: 3 tasks (0.75 vCPU, 1.5GB memory total)
- **RDS PostgreSQL**: db.t3.micro (20GB storage)
- **ElastiCache Redis**: cache.t3.micro (single node)
- **Application Load Balancer**: 750 hours/month
- **CloudFront**: 50GB data transfer, 2M requests/month
- **S3**: 5GB storage, 20k GET requests, 2k PUT requests
- **SQS**: 1M requests/month
- **SES**: 62k emails/month (from EC2)
- **CloudWatch**: 5GB logs, 10 custom metrics, 10 alarms

### Estimated Monthly Cost:
- **Within Free Tier**: $0 for first 12 months
- **After Free Tier**: ~$15-25/month for this configuration

### Key Differences from High-Traffic Version:
- Single AZ deployment (instead of multi-AZ)
- Minimal task counts (1 per service vs 5-20)
- Basic monitoring (vs comprehensive dashboards)
- No read replicas or advanced caching
- Simplified auto-scaling (max 2 tasks vs 50)

### Security Best Practices:
1. Use IAM roles with least privilege
2. Store secrets in environment variables or AWS Secrets Manager
3. Enable RDS encryption
4. Use security groups to restrict access
5. Set up billing alerts to avoid unexpected charges

### Troubleshooting Commands:

```bash
# Check ECS service status
aws ecs describe-services --cluster fullstack-cluster --services backend-service

# View logs
aws logs tail /ecs/fullstack-backend --follow

# Check ALB target health
aws elbv2 describe-target-health --target-group-arn $BACKEND_TG_ARN

# Monitor costs
aws ce get-cost-and-usage --time-period Start=2024-01-01,End=2024-01-31 --granularity MONTHLY --metrics BlendedCost
```

### Next Steps for Production:
1. Move to multi-AZ deployment
2. Add read replicas for database scaling
3. Implement comprehensive monitoring
4. Set up CI/CD pipelines
5. Add WAF for security
6. Configure custom domain with SSL

This configuration is perfect for learning AWS services and can handle 5k daily users efficiently while staying within Free Tier limits.
