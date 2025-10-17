# Fullstack Monorepo

A complete monorepo project with Next.js frontend, Express.js backend, PostgreSQL database, Redis caching, and AWS services integration.

## Features

- 🚀 **Next.js Frontend** - Modern React framework with TypeScript
- ⚡ **Express.js Backend** - RESTful API with TypeScript
- 🗄️ **PostgreSQL Database** - Relational database with migrations
- 🔄 **Redis Cache** - Fast in-memory data store
- 📧 **Email Service** - Pug templates with AWS SES
- 📬 **AWS SQS** - Message queue for email processing (AWS SDK v3)
- 🔐 **Complete Authentication** - Login, register, email verification, password reset
- 🐳 **Docker Support** - Containerized deployment
- 📦 **Monorepo Structure** - Shared types and utilities
- 🎨 **Tailwind CSS** - Modern styling framework

> **Note**: This project uses AWS SDK v3, which is the current recommended version and provides better performance, smaller bundle sizes, and improved TypeScript support compared to v2.

## Project Structure

```
├── apps/
│   ├── frontend/          # Next.js application
│   ├── backend/           # Express.js API server
│   └── email-service/     # Email processing service
├── packages/
│   └── shared/            # Shared types and utilities
├── docker-compose.yml     # Docker services configuration
└── package.json          # Root package.json with workspaces
```

## Quick Start

### Prerequisites

- Node.js 18+
- npm or yarn
- PostgreSQL (local or Docker)
- Redis (local or Docker)
- AWS Account (for SQS and SES)

### 1. Clone and Install

```bash
git clone <repository-url>
cd fullstack-monorepo
npm install
```

### 2. Environment Setup

Copy environment files and configure:

```bash
# Backend
cp apps/backend/.env.example apps/backend/.env

# Email Service
cp apps/email-service/.env.example apps/email-service/.env
```

### 3. Database Setup

Start PostgreSQL and Redis (using Docker):

```bash
docker-compose up postgres redis -d
```

### 4. Run Development

```bash
# Run all services
npm run dev

# Or run individually
npm run dev:frontend   # http://localhost:3000
npm run dev:backend    # http://localhost:3001
npm run dev:email      # http://localhost:3002
```

> **Development Mode**: The project runs in development mode without requiring AWS services. Email functionality will be simulated and logged to the console. To use actual AWS services, configure the AWS environment variables in the `.env` files.

## Environment Variables

### Backend (.env)

```env
NODE_ENV=development
PORT=3001
DATABASE_URL=postgresql://postgres:password@localhost:5432/fullstack_db
REDIS_URL=redis://localhost:6379
JWT_SECRET=your-super-secret-jwt-key
JWT_REFRESH_SECRET=your-super-secret-refresh-key
AWS_REGION=us-east-1
AWS_ACCESS_KEY_ID=your-access-key
AWS_SECRET_ACCESS_KEY=your-secret-key
AWS_SQS_QUEUE_URL=https://sqs.us-east-1.amazonaws.com/123456789/email-queue
AWS_SES_FROM_EMAIL=noreply@yourdomain.com
FRONTEND_URL=http://localhost:3000
```

### Email Service (.env)

```env
NODE_ENV=development
PORT=3002
REDIS_URL=redis://localhost:6379
AWS_REGION=us-east-1
AWS_ACCESS_KEY_ID=your-access-key
AWS_SECRET_ACCESS_KEY=your-secret-key
AWS_SQS_QUEUE_URL=https://sqs.us-east-1.amazonaws.com/123456789/email-queue
AWS_SES_FROM_EMAIL=noreply@yourdomain.com
FRONTEND_URL=http://localhost:3000
```

## Docker Deployment

### Build and Run with Docker

```bash
# Build all services
npm run docker:build

# Start all services
npm run docker:up

# Stop all services
npm run docker:down
```

### Individual Service Build

```bash
# Build specific service
docker build -f apps/backend/Dockerfile -t backend .
docker build -f apps/frontend/Dockerfile -t frontend .
docker build -f apps/email-service/Dockerfile -t email-service .
```

## AWS Services Setup

### 1. SQS Queue Setup

```bash
# Create SQS queue
aws sqs create-queue --queue-name email-queue --region us-east-1

# Get queue URL
aws sqs get-queue-url --queue-name email-queue --region us-east-1
```

### 2. SES Email Setup

```bash
# Verify email address
aws ses verify-email-identity --email-address noreply@yourdomain.com --region us-east-1

# Check verification status
aws ses get-identity-verification-attributes --identities noreply@yourdomain.com --region us-east-1
```

### 3. IAM Permissions

Create an IAM user with the following policies:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "sqs:SendMessage",
        "sqs:ReceiveMessage",
        "sqs:DeleteMessage",
        "sqs:GetQueueAttributes"
      ],
      "Resource": "arn:aws:sqs:us-east-1:*:email-queue"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ses:SendEmail",
        "ses:SendRawEmail"
      ],
      "Resource": "*"
    }
  ]
}
```

## AWS Deployment Guide

### 1. RDS PostgreSQL Setup

```bash
# Create RDS instance
aws rds create-db-instance \
  --db-instance-identifier fullstack-db \
  --db-instance-class db.t3.micro \
  --engine postgres \
  --master-username postgres \
  --master-user-password your-password \
  --allocated-storage 20 \
  --vpc-security-group-ids sg-xxxxxxxxx \
  --db-subnet-group-name default
```

### 2. ElastiCache Redis Setup

```bash
# Create Redis cluster
aws elasticache create-cache-cluster \
  --cache-cluster-id fullstack-redis \
  --cache-node-type cache.t3.micro \
  --engine redis \
  --num-cache-nodes 1
```

### 3. ECS Deployment

Create ECS cluster and services:

```bash
# Create ECS cluster
aws ecs create-cluster --cluster-name fullstack-cluster

# Register task definitions
aws ecs register-task-definition --cli-input-json file://ecs-backend-task.json
aws ecs register-task-definition --cli-input-json file://ecs-frontend-task.json
aws ecs register-task-definition --cli-input-json file://ecs-email-task.json

# Create services
aws ecs create-service \
  --cluster fullstack-cluster \
  --service-name backend-service \
  --task-definition backend:1 \
  --desired-count 1

aws ecs create-service \
  --cluster fullstack-cluster \
  --service-name frontend-service \
  --task-definition frontend:1 \
  --desired-count 1

aws ecs create-service \
  --cluster fullstack-cluster \
  --service-name email-service \
  --task-definition email:1 \
  --desired-count 1
```

### 4. Application Load Balancer

```bash
# Create ALB
aws elbv2 create-load-balancer \
  --name fullstack-alb \
  --subnets subnet-xxxxxxxxx subnet-yyyyyyyyy \
  --security-groups sg-xxxxxxxxx

# Create target groups
aws elbv2 create-target-group \
  --name frontend-targets \
  --protocol HTTP \
  --port 3000 \
  --vpc-id vpc-xxxxxxxxx

aws elbv2 create-target-group \
  --name backend-targets \
  --protocol HTTP \
  --port 3001 \
  --vpc-id vpc-xxxxxxxxx
```

## API Endpoints

### Authentication

- `POST /api/auth/register` - User registration
- `POST /api/auth/login` - User login
- `POST /api/auth/verify-email` - Email verification
- `POST /api/auth/forgot-password` - Request password reset
- `POST /api/auth/reset-password` - Reset password
- `POST /api/auth/refresh` - Refresh access token

### User

- `GET /api/user/profile` - Get user profile (authenticated)

## Development Scripts

```bash
# Install dependencies
npm install

# Development mode
npm run dev

# Build all packages
npm run build

# Build individual packages
npm run build:shared
npm run build:frontend
npm run build:backend
npm run build:email

# Database operations
npm run setup:db
```

## Development vs Production

### Development Mode (Default)
- Runs without AWS services (SQS, SES)
- Email functionality is simulated and logged to console
- Uses local PostgreSQL and Redis
- Perfect for local development and testing

### Production Mode
- Requires AWS services configuration
- Actual email delivery via AWS SES
- Message queuing via AWS SQS
- Full production-ready setup

To switch to production mode, configure the AWS environment variables in your `.env` files.

## Testing

```bash
# Run tests (when implemented)
npm test

# Run linting
npm run lint
```

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests if applicable
5. Submit a pull request

## License

MIT License - see LICENSE file for details